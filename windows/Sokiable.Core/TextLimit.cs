namespace Sokiable.Core;

/// Caps on selected text, shared with the macOS app (`text.prefix(2000)` in main.swift).
public static class TextLimit
{
    /// A huge selection is never analysed or sent to an agent whole.
    public const int MaxText = 2000;

    /// At most <paramref name="max"/> UTF-16 units, never ending in the middle of a surrogate pair.
    public static string Truncate(string text, int max = MaxText)
    {
        if (text.Length <= max) return text;
        var end = max > 0 && char.IsHighSurrogate(text[max - 1]) && char.IsLowSurrogate(text[max]) ? max - 1 : max;
        return text[..end];
    }
}
