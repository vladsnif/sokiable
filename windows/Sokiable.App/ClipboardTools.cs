using System.Windows;
using System.Windows.Media.Imaging;
using Clipboard = System.Windows.Clipboard;
using DataObject = System.Windows.DataObject;

namespace Sokiable.App;

/// Reading the selection with a synthetic Ctrl+C, and a screen region with the system's
/// Win+Shift+S, putting the user's clipboard back afterwards in both cases.
internal static class ClipboardTools
{
    /// The hotkey's own Ctrl/Alt must be up first, or Ctrl+C arrives as Ctrl+Alt+C.
    private static async Task WaitForModifiersReleasedAsync()
    {
        for (var i = 0; i < 16 && Native.AnyModifierDown(); i++) await Task.Delay(25);
    }

    public static async Task<string?> ReadSelectionAsync()
    {
        await WaitForModifiersReleasedAsync();
        var saved = Snapshot();
        var before = Native.GetClipboardSequenceNumber();
        Native.SendKeys(Native.VK_CONTROL, Native.VK_C);
        string? text = null;
        for (var i = 0; i < 20; i++)
        {
            await Task.Delay(25);
            if (Native.GetClipboardSequenceNumber() == before) continue;
            await Task.Delay(30);
            text = Retry(() => Clipboard.ContainsText() ? Clipboard.GetText() : null);
            break;
        }
        if (Native.GetClipboardSequenceNumber() != before) Restore(saved);
        return text;
    }

    /// Opens the system snipping overlay; null when the user cancels (nothing within a minute).
    public static async Task<BitmapSource?> CaptureRegionAsync()
    {
        await WaitForModifiersReleasedAsync();
        var saved = Snapshot();
        var before = Native.GetClipboardSequenceNumber();
        Native.SendKeys(Native.VK_LWIN, Native.VK_SHIFT, Native.VK_S);
        var deadline = DateTime.UtcNow.AddSeconds(60);
        while (DateTime.UtcNow < deadline)
        {
            await Task.Delay(150);
            if (Native.GetClipboardSequenceNumber() == before) continue;
            var img = Retry(() => Clipboard.ContainsImage() ? Clipboard.GetImage() : null);
            if (img is null) continue;
            img.Freeze();
            Restore(saved);
            return img;
        }
        return null;
    }

    private static DataObject? Snapshot() => Retry(() =>
    {
        var src = Clipboard.GetDataObject();
        if (src is null) return null;
        var copy = new DataObject();
        foreach (var f in src.GetFormats(false))
        {
            try { if (src.GetData(f, false) is { } d) copy.SetData(f, d, false); }
            catch { /* formats that can't be read back are skipped */ }
        }
        return copy;
    });

    private static void Restore(DataObject? saved) => Retry(() =>
    {
        if (saved is null) Clipboard.Clear();
        else Clipboard.SetDataObject(saved, copy: true);
        return true;
    });

    /// The clipboard is briefly locked by whoever wrote to it last.
    private static T? Retry<T>(Func<T?> f)
    {
        for (var i = 0; i < 5; i++)
        {
            try { return f(); }
            catch (System.Runtime.InteropServices.COMException) { Thread.Sleep(20); }
            catch (System.Runtime.InteropServices.ExternalException) { Thread.Sleep(20); }
        }
        return default;
    }
}
