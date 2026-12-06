<#
.SYNOPSIS
    Makes an Access 97 file of text values for each of code pages 1252 and 1251, and records which rows Jet 4.0 and
    ACE 12 find for text that is not the same as a value but may be equal to it: through the index, and by a scan.

.DESCRIPTION
    Each file has a table T of Id, Keyed (Text(255), with an index) and Plain (Text(255), without one), the same value
    in both columns of a row. DAO 3.6 (Jet 4.0) makes it in Access 97's format (dbVersion30) and General order, in a
    32-bit .NET Framework program whose code page is the one named in its manifest (as
    tools/access97-code-page-fixture.ps1 does): Legacy, the machine's own, for 1252, and ru-RU for 1251. Nothing of
    this library takes part.

      access97-cp1252-equality.mdb   punctuation that Access 97's codes key alike (hyphens and dashes, quotes,
                                     spaces and tabs, line breaks), letters keyed as two (ß, Æ, Œ), a superscript
                                     digit, accents, trailing spaces, and values of 151 to 255 characters.
      access97-cp1251-equality.mdb   Cyrillic and Ukrainian letters of both cases, and №.

    Each file's .tsv has a line for each value asked, for each engine, led by the engine's ProgID:
      seek     <asked> <Id or ->   DAO's Seek "=" on Keyed's index, the table opened as dbOpenTable;
      indexed  <asked> <Ids or ->  SELECT Id FROM T WHERE Keyed = p, p a Text(255) parameter;
      scan     <asked> <Ids or ->  SELECT Id FROM T WHERE Plain = p, which no index answers.
    and the rows as the first engine reads them (row <Id> <value>), a line break written \r or \n. Ids are in order,
    comma-separated. A value asked is the C# literal of it in the program below, \uXXXX for a character outside ASCII.

    Measured with it, on Windows 11 with Jet 4.0's DAO 3.6 and ACE 12's DAO, 32-bit, the two engines alike: Seek and
    the = on Keyed find a row when the value's key in Access 97's General order - the bytes of the text in the code
    page, with the codes those bytes have in 1252 - is the row's. ABC is abc, straße strasse, Ærial AErial, x² x2,
    a–b, a—b and a soft hyphen a-b, it’s it's, a tab and a no-break space a space, \n\n \r\n, and pad 'pad   ';
    café is not cafe. With 1251, ЧАЙ is Чай but чай is not (Ч and ч have the bytes of × and ÷), ёлки is not Ёлки,
    КИЇВ not Київ, and №5 is 15 (№ has the byte of ¹). The = on Plain, which no index answers, compares otherwise:
    there a dash, a quote, a tab, a no-break space or a line break is only itself, №5 is not 15, and with 1251 a
    letter is one with its other case, чай with Чай. Seek for a value longer than 255 characters fails in Jet 4.0
    ("A value being searched or sorted on is too long"), so the values asked are no longer than the column.

.EXAMPLE
    pwsh tools/access97-text-equality.ps1
#>
[CmdletBinding()]
param(
    # Where to write the files (tests/JackcessDotNet.Tests/Assets when not given).
    [string]$OutDir
)

$ErrorActionPreference = 'Stop'
if (-not $OutDir) { $OutDir = Join-Path $PSScriptRoot '..\tests\JackcessDotNet.Tests\Assets' }
$OutDir = [IO.Path]::GetFullPath($OutDir)

$program = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;

// Equality make <fixture> <path>               makes the file with DAO 3.6
// Equality read <fixture> <path> <engine> <tsv> appends what the engine finds to the .tsv
static class Equality
{
    const string General = ";LANGID=0x0409;CP=1252;COUNTRY=0";
    const int DbVersion30 = 32, DbOpenTable = 1;

    static string A(int n, char c) => new string(c, n);

    // The values stored, Id 1 on, and the values asked: every value stored, and these.
    static string[] Stored(string fixture) => fixture == "cp1252"
        ? new[]
        {
            "abc", "a-b", "it's", "x2", "a b", "a\r\nb", "strasse", "AErial", "OEuvre", "cafe", "café", "pad   ",
            "\"q\"", A(150, 'A') + "x", A(200, 'A') + "x", A(254, 'A') + "x", A(130, 'ß'),
        }
        : new[]
        {
            "Москва",          // Москва
            "Чай",                            // Чай
            "Яблоко",          // Яблоко
            "Ёлки",                      // Ёлки
            "Київ",                      // Київ
            "15",
        };

    static string[] Asked(string fixture) => fixture == "cp1252"
        ? new[]
        {
            "ABC", "Abc",
            "a–b", "a—b", "a­b", "ab",
            "it’s", "it‘s", "it‚s", "its",
            "x²", "X2",
            "a\tb", "a b", "a  b",
            "a\n\nb", "a\r\rb", "a\rb",
            "straße", "STRASSE",
            "Ærial", "ærial", "Œuvre", "œuvre",
            "CAFE", "CAFÉ", "cafè",
            "pad", "PAD", "pad ",
            "“q”", "«q»", "\"Q\"",
            A(150, 'a') + "X", A(150, 'A') + "y",
            A(200, 'a') + "X", A(200, 'A') + "y",
            A(254, 'a') + "X", A(254, 'A') + "y",
            A(129, 'ß') + "ss", A(129, 'ß') + "s",
        }
        : new[]
        {
            "МОСКВА", "москва",   // МОСКВА, москва
            "ЧАЙ", "чай",                                     // ЧАЙ, чай
            "ЯБЛОКО", "яблоко", // ЯБЛОКО, яблоко
            "ЁЛКИ", "ёлки",                         // ЁЛКИ, ёлки
            "КИЇВ", "київ",                         // КИЇВ, київ
            "№5",                                                                      // №5
        };

    static int Main(string[] args)
    {
        string fixture = args[1], path = args[2];
        if (args[0] == "make") Make(fixture, path);
        else Read(fixture, path, args[3], args[4]);
        return 0;
    }

    static dynamic Engine(string progId) => Activator.CreateInstance(Type.GetTypeFromProgID(progId, true));

    static void Make(string fixture, string path)
    {
        if (File.Exists(path)) File.Delete(path);
        dynamic db = Engine("DAO.DBEngine.36").CreateDatabase(path, General, DbVersion30);
        db.Execute("CREATE TABLE T (Id LONG CONSTRAINT PrimaryKey PRIMARY KEY, Keyed TEXT(255), Plain TEXT(255))");
        db.Execute("CREATE INDEX ByKeyed ON T (Keyed)");
        dynamic rs = db.OpenRecordset("T", DbOpenTable);
        string[] values = Stored(fixture);
        for (int i = 0; i < values.Length; i++)
        {
            rs.AddNew();
            rs.Fields["Id"].Value = i + 1;
            rs.Fields["Keyed"].Value = values[i];
            rs.Fields["Plain"].Value = values[i];
            rs.Update();
        }
        rs.Close();
        db.Close();
    }

    static string Literal(string s)
    {
        var text = new StringBuilder();
        foreach (char c in s)
            text.Append(c == '\r' ? "\\r" : c == '\n' ? "\\n" : c == '\t' ? "\\t" : c < 0x20 || c > 0x7E ? "\\u" + ((int)c).ToString("X4") : c.ToString());
        return text.ToString();
    }

    static void Read(string fixture, string path, string progId, string tsv)
    {
        var lines = new List<string>();
        void Line(params object[] cells) => lines.Add(progId + "\t" + string.Join("\t", cells));

        dynamic db = Engine(progId).OpenDatabase(path, false, true);
        dynamic rows = db.OpenRecordset("SELECT Id, Keyed FROM T ORDER BY Id");
        while (!rows.EOF)
        {
            Line("row", (int)rows.Fields["Id"].Value, Literal((string)rows.Fields["Keyed"].Value));
            rows.MoveNext();
        }
        rows.Close();

        dynamic seek = db.OpenRecordset("T", DbOpenTable);
        seek.Index = "ByKeyed";
        foreach (string asked in Stored(fixture).Concat(Asked(fixture)).Distinct())
        {
            string sought;
            try { seek.Seek("=", asked); sought = (bool)seek.NoMatch ? "-" : ((int)seek.Fields["Id"].Value).ToString(); }
            catch (COMException e) { sought = "error: " + e.Message; }
            Line("seek", Literal(asked), sought);
            foreach (string column in new[] { "Keyed", "Plain" })
            {
                string result;
                try
                {
                    dynamic query = db.CreateQueryDef("", "PARAMETERS p Text(255); SELECT Id FROM T WHERE " + column + " = p ORDER BY Id");
                    query.Parameters["p"].Value = asked;
                    dynamic found = query.OpenRecordset();
                    var ids = new List<int>();
                    while (!found.EOF) { ids.Add((int)found.Fields["Id"].Value); found.MoveNext(); }
                    found.Close();
                    result = ids.Count == 0 ? "-" : string.Join(",", ids);
                }
                catch (COMException e) { result = "error: " + e.Message; }
                Line(column == "Keyed" ? "indexed" : "scan", Literal(asked), result);
            }
        }
        seek.Close();
        db.Close();
        File.AppendAllLines(tsv, lines, new UTF8Encoding(false));
    }
}
'@

$project = @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net48</TargetFramework>
    <PlatformTarget>x86</PlatformTarget>
    <LangVersion>latest</LangVersion>
    <ApplicationManifest>app.manifest</ApplicationManifest>
  </PropertyGroup>
  <ItemGroup>
    <Reference Include="Microsoft.CSharp" />
  </ItemGroup>
</Project>
'@

$manifest = @'
<?xml version="1.0" encoding="utf-8"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <assemblyIdentity version="1.0.0.0" name="Equality.app"/>
  <application xmlns="urn:schemas-microsoft-com:asm.v3">
    <windowsSettings>
      <activeCodePage xmlns="http://schemas.microsoft.com/SMI/2019/WindowsSettings">LOCALE</activeCodePage>
    </windowsSettings>
  </application>
</assembly>
'@

$work = Join-Path ([IO.Path]::GetTempPath()) ('access97-text-equality-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $work | Out-Null
try {
    foreach ($fixture in @(@('cp1252', 'Legacy'), @('cp1251', 'ru-RU'))) {
        $name, $locale = $fixture
        $dir = Join-Path $work $locale
        New-Item -ItemType Directory $dir | Out-Null
        Set-Content (Join-Path $dir 'Equality.cs') $program -Encoding utf8
        Set-Content (Join-Path $dir 'Equality.csproj') $project -Encoding utf8
        Set-Content (Join-Path $dir 'app.manifest') $manifest.Replace('LOCALE', $locale) -Encoding utf8
        dotnet build (Join-Path $dir 'Equality.csproj') -c Release -o (Join-Path $dir 'out') -nologo -v q | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "The program for $locale did not build." }
        $exe = Join-Path $dir 'out\Equality.exe'

        $mdb = Join-Path $OutDir "access97-$name-equality.mdb"
        $tsv = Join-Path $OutDir "access97-$name-equality.tsv"
        & $exe make $name $mdb
        if ($LASTEXITCODE -ne 0) { throw "$name was not made." }
        $header = "# Which rows Jet 4.0 (DAO.DBEngine.36) and ACE 12 (DAO.DBEngine.120), 32-bit, with code page $($name.Substring(2)), find in $([IO.Path]::GetFileName($mdb)), by tools/access97-text-equality.ps1."
        [IO.File]::WriteAllText($tsv, $header + "`n", (New-Object Text.UTF8Encoding $false))
        foreach ($engine in 'DAO.DBEngine.36', 'DAO.DBEngine.120') {
            $copy = Join-Path $work "$name-$engine.mdb"
            Copy-Item $mdb $copy
            & $exe read $name $copy $engine $tsv
            if ($LASTEXITCODE -ne 0) { throw "$name was not read with $engine." }
        }
        # File.AppendAllLines ends lines with CRLF; the repository's text files are LF.
        [IO.File]::WriteAllText($tsv, [IO.File]::ReadAllText($tsv).Replace("`r`n", "`n"), (New-Object Text.UTF8Encoding $false))
        "$name -> $mdb"
    }
}
finally {
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
