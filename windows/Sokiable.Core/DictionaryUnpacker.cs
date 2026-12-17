using System.IO.Compression;

namespace Sokiable.Core;

/// The release exe carries dict.sqlite gzipped inside itself, so one downloaded file is enough.
/// SQLite needs a real file, so the first run unpacks it into a folder of its own.
public static class DictionaryUnpacker
{
    /// Returns folder/dict-{id}.sqlite, unpacking it from <paramref name="openGzip"/> only if it is not there
    /// yet. <paramref name="id"/> changes with every build, so an update unpacks its own copy once; copies
    /// left by older builds are deleted.
    public static string Unpack(Func<Stream> openGzip, string folder, string id)
    {
        Directory.CreateDirectory(folder);
        var target = Path.Combine(folder, $"dict-{id}.sqlite");
        if (!File.Exists(target))
        {
            // Unpack next to the target and rename, so a crash or a full disk never leaves a cut-off database.
            var part = target + ".part";
            try
            {
                using (var gz = new GZipStream(openGzip(), CompressionMode.Decompress))
                using (var file = File.Create(part))
                    gz.CopyTo(file);
                File.Move(part, target, overwrite: true);
            }
            catch
            {
                File.Delete(part);
                throw;
            }
        }
        foreach (var old in Directory.EnumerateFiles(folder, "dict-*"))
            if (!string.Equals(old, target, StringComparison.OrdinalIgnoreCase))
                try { File.Delete(old); } catch (IOException) { } // still open in a running older copy
        return target;
    }
}
