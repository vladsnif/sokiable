using System.IO;
using System.Windows.Media.Imaging;
using Sokiable.Core;
using Windows.Globalization;
using Windows.Media.Core;
using Windows.Media.Ocr;
using Windows.Media.Playback;
using Windows.Media.SpeechSynthesis;

namespace Sokiable.App;

/// Text recognition (Windows.Media.Ocr): built in, offline.
internal static class Ocr
{
    public static async Task<string> RecognizeAsync(BitmapSource image)
    {
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(image));
        using var ms = new MemoryStream();
        encoder.Save(ms);
        ms.Position = 0;
        using var stream = ms.AsRandomAccessStream();
        // Two BitmapDecoders exist (WPF and WinRT); OCR needs the WinRT one.
        var decoder = await global::Windows.Graphics.Imaging.BitmapDecoder.CreateAsync(stream);
        using var bitmap = await decoder.GetSoftwareBitmapAsync(
            global::Windows.Graphics.Imaging.BitmapPixelFormat.Bgra8,
                global::Windows.Graphics.Imaging.BitmapAlphaMode.Premultiplied);

        // English first (that's what gets looked up), then the user's own languages.
        var english = new Language("en-US");
        var engine = OcrEngine.IsLanguageSupported(english)
            ? OcrEngine.TryCreateFromLanguage(english)
            : OcrEngine.TryCreateFromUserProfileLanguages();
        if (engine is null)
            throw new InvalidOperationException("No text-recognition language is installed. "
                + "Add English in Settings → Time & language → Language & region.");
        var result = await engine.RecognizeAsync(bitmap);
        return string.Join("\n", result.Lines.Select(l => l.Text));
    }
}

/// Speech with the system's natural voices (Windows.Media.SpeechSynthesis).
internal static class Speaker
{
    private static readonly SpeechSynthesizer Synth = new();
    private static readonly MediaPlayer Player = new();

    /// Speaks, or stops when something is already playing.
    public static async void Speak(string text, string language = "en", bool slow = false)
    {
        try
        {
            if (Player.PlaybackSession.PlaybackState == MediaPlaybackState.Playing)
            {
                Player.Pause();
                return;
            }
            var lang = Languages.CultureName(language).Split('-')[0];
            var preferred = new[] { "en-US", "pt-PT", "de-DE", "es-ES", "fr-FR" };
            var voice = SpeechSynthesizer.AllVoices
                .Where(v => v.Language.StartsWith(lang, StringComparison.OrdinalIgnoreCase))
                .OrderByDescending(v => preferred.Contains(v.Language, StringComparer.OrdinalIgnoreCase))
                .FirstOrDefault();
            if (voice is not null) Synth.Voice = voice;
            Synth.Options.SpeakingRate = slow ? 0.7 : 0.95;
            var stream = await Synth.SynthesizeTextToStreamAsync(text);
            Player.Source = MediaSource.CreateFromStream(stream, stream.ContentType);
            Player.Play();
        }
        catch
        {
            // No voice for the language: stay silent rather than crash the panel.
        }
    }
}
