using System.Windows.Interop;

namespace Sokiable.App;

/// Global hotkeys through RegisterHotKey on a message-only window.
internal sealed class HotKeys : IDisposable
{
    private readonly HwndSource _source;
    private readonly Dictionary<int, Action> _actions = [];
    private int _nextId = 1;

    public HotKeys()
    {
        // ParentWindow -3 is HWND_MESSAGE: a message-only window.
        _source = new HwndSource(new HwndSourceParameters("SokiableHotKeys") { ParentWindow = new IntPtr(-3) });
        _source.AddHook(WndProc);
    }

    /// False when another app already owns the combination.
    public bool Register(uint modifiers, uint vk, Action action)
    {
        var id = _nextId++;
        if (!Native.RegisterHotKey(_source.Handle, id, modifiers | Native.MOD_NOREPEAT, vk)) return false;
        _actions[id] = action;
        return true;
    }

    private IntPtr WndProc(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (msg == Native.WM_HOTKEY && _actions.TryGetValue(wParam.ToInt32(), out var a))
        {
            handled = true;
            a();
        }
        return IntPtr.Zero;
    }

    public void Dispose()
    {
        foreach (var id in _actions.Keys) Native.UnregisterHotKey(_source.Handle, id);
        _source.Dispose();
    }
}
