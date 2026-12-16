using System.Globalization;

namespace Sokiable.Core;

/// Translation-language helpers. Codes are Wiktionary's ("uk", "de", "cmn"…), as stored in
/// translations.lang.
public static class Languages
{
    /// Wiktionary code → .NET culture name.
    public static string CultureName(string code) => code switch
    {
        "cmn" => "zh-Hans",
        _ => code,
    };

    public static string EnglishName(string code)
    {
        try { return CultureInfo.GetCultureInfo(CultureName(code)).EnglishName; }
        catch (CultureNotFoundException) { return code; }
    }

    /// The Windows display language if the dictionary has it, else Ukrainian, else the first one.
    public static string DefaultFor(IReadOnlyList<string> available)
    {
        var ui = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName;
        var code = ui == "zh" ? "cmn" : ui;
        if (code != "en" && available.Contains(code)) return code;
        if (available.Contains("uk") || available.Count == 0) return "uk";
        return available[0];
    }
}
