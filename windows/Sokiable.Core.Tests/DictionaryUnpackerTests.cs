using System.IO.Compression;

namespace Sokiable.Core.Tests;

public sealed class DictionaryUnpackerTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "sokiable-bundled-" + Guid.NewGuid().ToString("N"));
    private static readonly byte[] Content = "SQLite format 3\0 fake"u8.ToArray();

    private static MemoryStream Gzip(byte[] data)
    {
        var ms = new MemoryStream();
        using (var gz = new GZipStream(ms, CompressionLevel.Fastest, leaveOpen: true)) gz.Write(data);
        ms.Position = 0;
        return ms;
    }

    [Fact]
    public void Unpacks_once()
    {
        var calls = 0;
        Stream Open() { calls++; return Gzip(Content); }

        var path = DictionaryUnpacker.Unpack(Open, _dir, "a");
        Assert.Equal(Content, File.ReadAllBytes(path));
        Assert.Equal(path, DictionaryUnpacker.Unpack(Open, _dir, "a"));
        Assert.Equal(1, calls);
        Assert.False(File.Exists(path + ".part"));
    }

    [Fact]
    public void A_new_build_replaces_the_old_copy()
    {
        var old = DictionaryUnpacker.Unpack(() => Gzip(Content), _dir, "old");
        var next = DictionaryUnpacker.Unpack(() => Gzip(Content), _dir, "new");
        Assert.False(File.Exists(old));
        Assert.True(File.Exists(next));
    }

    [Fact]
    public void A_broken_stream_leaves_no_file()
    {
        Assert.ThrowsAny<Exception>(() =>
            DictionaryUnpacker.Unpack(() => new MemoryStream("not gzip"u8.ToArray()), _dir, "x"));
        Assert.Empty(Directory.EnumerateFiles(_dir));
    }

    public void Dispose()
    {
        if (Directory.Exists(_dir)) Directory.Delete(_dir, recursive: true);
    }
}
