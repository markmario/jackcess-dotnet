// Temporary: measures what .NET gives when a FileStream is refused because another handle has the file (#133).
using System;
using System.IO;
using System.Runtime.InteropServices;

Console.WriteLine($"{RuntimeInformation.OSDescription} {RuntimeInformation.RuntimeIdentifier} {RuntimeInformation.FrameworkDescription}");
string path = Path.Combine(Path.GetTempPath(), $"probe_{Guid.NewGuid():N}.bin");
File.WriteAllBytes(path, new byte[4096]);

var holders = new (string Name, FileAccess Access, FileShare Share)[]
{
    ("ReadWrite/None", FileAccess.ReadWrite, FileShare.None),
    ("ReadWrite/Read", FileAccess.ReadWrite, FileShare.Read),
    ("ReadWrite/ReadWrite", FileAccess.ReadWrite, FileShare.ReadWrite),
    ("Read/ReadWrite", FileAccess.Read, FileShare.ReadWrite),
    ("Read/None", FileAccess.Read, FileShare.None),
};
foreach (var holder in holders)
{
    using var held = new FileStream(path, FileMode.Open, holder.Access, holder.Share);
    foreach (var second in holders)
    {
        string outcome;
        try
        {
            using var s = new FileStream(path, FileMode.Open, second.Access, second.Share);
            outcome = "opened";
        }
        catch (Exception e)
        {
            outcome = $"{e.GetType().FullName} HResult={e.HResult} (0x{e.HResult:X8}) \"{e.Message}\"";
        }
        Console.WriteLine($"held {holder.Name,-20} then {second.Name,-20}: {outcome}");
    }
}
File.Delete(path);
