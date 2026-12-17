using System.Text.Json;
using Microsoft.Win32;
using Sokiable.Core;

namespace Sokiable.App;

/// %LOCALAPPDATA%\Sokiable: user.sqlite, settings.json and optionally a dict.sqlite the user built.
internal static class Paths
{
    public static readonly string Folder = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Sokiable");
    /// The user's dict.sqlite if there is one, else the one next to Sokiable.exe (release zip).
    public static string Dictionary => DictionaryLocation.Resolve(Folder, AppContext.BaseDirectory);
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
