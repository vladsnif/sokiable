namespace Sokiable.Core;

/// Where dict.sqlite is: the user's own copy first (%LOCALAPPDATA%\Sokiable), then the one shipped
/// next to Sokiable.exe in the release zip.
public static class DictionaryLocation
{
    public const string FileName = "dict.sqlite";

    /// The first existing file; if none exists, the path in the user folder (for the error message).
    public static string Resolve(string userFolder, string? appFolder, Func<string, bool>? exists = null)
    {
        exists ??= File.Exists;
        var user = Path.Combine(userFolder, FileName);
        if (exists(user)) return user;
        if (appFolder is not null)
        {
            var bundled = Path.Combine(appFolder, FileName);
            if (exists(bundled)) return bundled;
        }
        return user;
    }
}
