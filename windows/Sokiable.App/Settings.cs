using System.Text.Json;
using Microsoft.Win32;
using Sokiable.Core;

namespace Sokiable.App;

/// %LOCALAPPDATA%\Sokiable: user.sqlite, settings.json and optionally a dict.sqlite the user built.
internal static class Paths
{
    public static readonly string Folder = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Sokiable");
    /// The user's dict.sqlite if there is one, else one next to Sokiable.exe, else the copy built into
    /// the release exe (unpacked on first use into Folder\bundled). Worked out once per run.
    public static string Dictionary => LazyDictionary.Value;

    private const string BundledResource = "dict.sqlite.gz";
    private static readonly Lazy<string> LazyDictionary = new(FindDictionary);

    private static string FindDictionary()
    {
        var found = DictionaryLocation.Resolve(Folder, AppContext.BaseDirectory);
        if (File.Exists(found)) return found;
        try
        {
            // Loaded only here, so a normal start never decompresses the big assembly (see Sokiable.Data).
            var asm = System.Reflection.Assembly.Load("Sokiable.Data");
            if (asm.GetManifestResourceInfo(BundledResource) is null) return found;
            return DictionaryUnpacker.Unpack(
                () => asm.GetManifestResourceStream(BundledResource)!,
                Path.Combine(Folder, "bundled"),
                asm.ManifestModule.ModuleVersionId.ToString("N"));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException
                                       or BadImageFormatException)
        {
            return found; // e.g. a full disk: the "Dictionary not found" dialog explains what to do
        }
    }
    public static string UserWords => Path.Combine(Folder, "user.sqlite");
    public static string Settings => Path.Combine(Folder, "settings.json");
}

internal sealed class Settings
{
    private static readonly JsonSerializerOptions IndentedJson = new() { WriteIndented = true };

    public string? TargetLanguage { get; set; }
    public Agent Agent { get; set; } = Agent.Claude;

    public static Settings Load()
    {
        try { return JsonSerializer.Deserialize<Settings>(File.ReadAllText(Paths.Settings)) ?? new(); }
        catch { return new(); }
    }

    public void Save()
    {
        Directory.CreateDirectory(Paths.Folder);
        File.WriteAllText(Paths.Settings, JsonSerializer.Serialize(this, IndentedJson));
    }

    // Launch at login: the per-user Run key, no admin rights needed.
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

    public static bool LaunchAtLogin
    {
        get
        {
            using var k = Registry.CurrentUser.OpenSubKey(RunKey);
            return k?.GetValue("Sokiable") is string;
        }
        set
        {
            using var k = Registry.CurrentUser.CreateSubKey(RunKey);
            if (value) k.SetValue("Sokiable", $"\"{Environment.ProcessPath}\"");
            else k.DeleteValue("Sokiable", throwOnMissingValue: false);
        }
    }
}
