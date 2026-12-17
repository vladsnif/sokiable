using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Effects;
using Button = System.Windows.Controls.Button;
using Cursors = System.Windows.Input.Cursors;
using HorizontalAlignment = System.Windows.HorizontalAlignment;
using WinForms = System.Windows.Forms;

namespace Sokiable.App;

/// Shared look: a borderless rounded floating window, text styles, icon buttons.
internal static class Ui
{
    public static readonly Brush Background = Rgb(0xF3, 0xF3, 0xF3);
    public static readonly Brush Primary = Rgb(0x1D, 0x1D, 0x1F);
    public static readonly Brush Secondary = Rgb(0x6E, 0x6E, 0x73);
    public static readonly Brush Tertiary = Rgb(0xA1, 0xA1, 0xA6);
    public static readonly Brush Accent = Rgb(0x00, 0x67, 0xC0);
    public static readonly Brush Star = Rgb(0xF5, 0x8A, 0x07);
    public static readonly Brush Fill = Rgb(0xE4, 0xE4, 0xE7);
    public static readonly FontFamily Icons = new("Segoe Fluent Icons, Segoe MDL2 Assets");

    public const string IconSpeak = "", IconAdd = "", IconSaved = "", IconSparkle = "";

    private static SolidColorBrush Rgb(byte r, byte g, byte b)
    {
        var br = new SolidColorBrush(Color.FromRgb(r, g, b));
        br.Freeze();
        return br;
    }

    /// Borderless, rounded, shadowed, always on top, not in the taskbar.
    public static void StyleFloating(Window w, double width)
    {
        w.WindowStyle = WindowStyle.None;
        w.AllowsTransparency = true;
        w.Background = Brushes.Transparent;
        w.ResizeMode = ResizeMode.NoResize;
        w.ShowInTaskbar = false;
        w.Topmost = true;
        w.SizeToContent = SizeToContent.WidthAndHeight;
        w.WindowStartupLocation = WindowStartupLocation.Manual;
        w.Left = -32000;   // placed in pixels once its real size is known (PlaceNear / PlaceCentered)
        w.Top = -32000;
        w.FontFamily = new FontFamily("Segoe UI Variable Text, Segoe UI");
        w.FontSize = 14;
        w.Foreground = Primary;
        w.Tag = width;
    }

    public static Border Chrome(UIElement content, double width) => new()
    {
        Width = width,
        Margin = new Thickness(18),
        Padding = new Thickness(16, 14, 16, 12),
        CornerRadius = new CornerRadius(12),
        Background = Background,
        BorderBrush = Rgb(0xD0, 0xD0, 0xD4),
        BorderThickness = new Thickness(1),
        Effect = new DropShadowEffect { BlurRadius = 18, ShadowDepth = 3, Opacity = 0.25, Direction = 270 },
        Child = content,
    };

    public static TextBlock Text(string s, double size = 14, Brush? color = null, FontWeight? weight = null,
                                 bool italic = false, bool wrap = true) => new()
                                 {
                                     Text = s,
                                     FontSize = size,
                                     Foreground = color ?? Primary,
                                     FontWeight = weight ?? FontWeights.Normal,
                                     FontStyle = italic ? FontStyles.Italic : FontStyles.Normal,
                                     TextWrapping = wrap ? TextWrapping.Wrap : TextWrapping.NoWrap,
                                 };

    public static Button IconButton(string glyph, string tooltip, Action onClick, double size = 16, Brush? color = null)
    {
        var b = new Button
        {
            Content = new TextBlock
            {
                Text = glyph,
                FontFamily = Icons,
                FontSize = size,
                Foreground = color ?? Secondary
            },
            ToolTip = tooltip,
            Background = Brushes.Transparent,
            BorderThickness = new Thickness(0),
            Padding = new Thickness(4),
            Cursor = Cursors.Hand,
            Focusable = false,
            VerticalAlignment = VerticalAlignment.Center,
        };
        b.Click += (_, _) => onClick();
        return b;
    }

    public static Button PillButton(string glyph, string label, Action onClick)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        row.Children.Add(new TextBlock
        {
            Text = glyph,
            FontFamily = Icons,
            FontSize = 14,
            Margin = new Thickness(0, 1,
            6, 0)
        });
        row.Children.Add(new TextBlock { Text = label });
        var b = new Button
        {
            Content = row,
            Background = Fill,
            BorderThickness = new Thickness(0),
            Padding = new Thickness(10, 4, 10, 4),
            Cursor = Cursors.Hand,
            Focusable = false,
            HorizontalAlignment = HorizontalAlignment.Left,
        };
        b.Click += (_, _) => onClick();
        return b;
    }

    public static Border Divider() => new()
    {
        Height = 1,
        Background = Rgb(0xD8, 0xD8, 0xDC),
        Margin = new Thickness(0, 10, 0, 8),
    };

    /// Markdown from the agents, shown as plain text with bold kept.
    public static TextBlock Markdown(string md)
    {
        var tb = new TextBlock { TextWrapping = TextWrapping.Wrap, FontSize = 13.5 };
        var lines = md.Replace("\r", "").Split('\n');
        for (var li = 0; li < lines.Length; li++)
        {
            var line = lines[li].TrimStart('#', ' ');
            if (line.StartsWith("- ", StringComparison.Ordinal) || line.StartsWith("* ", StringComparison.Ordinal)) line = "• " + line[2..];
            var parts = line.Split("**");
            for (var i = 0; i < parts.Length; i++)
            {
                var run = new Run(parts[i].Replace("`", ""));
                if (i % 2 == 1) run.FontWeight = FontWeights.SemiBold;
                tb.Inlines.Add(run);
            }
            if (li < lines.Length - 1) tb.Inlines.Add(new LineBreak());
        }
        return tb;
    }

    // MARK: Placement (in physical pixels, so it is right on every monitor and DPI)

    /// Below-right of the mouse, kept inside the monitor's work area.
    public static void PlaceNearCursor(Window w)
    {
        Native.GetCursorPos(out var p);
        var area = WinForms.Screen.FromPoint(new System.Drawing.Point(p.X, p.Y)).WorkingArea;
        Place(w, area, (size) => (p.X + 12, p.Y + 16 + size.h > area.Bottom ? p.Y - size.h - 8 : p.Y + 16));
    }

    public static void PlaceCentered(Window w)
    {
        Native.GetCursorPos(out var p);
        var area = WinForms.Screen.FromPoint(new System.Drawing.Point(p.X, p.Y)).WorkingArea;
        Place(w, area, (size) => (area.Left + (area.Width - size.w) / 2, area.Top + (area.Height - size.h) / 2));
    }

    /// Pull the window back inside its monitor after it grew (an explanation arrived…).
    public static void KeepOnScreen(Window w)
    {
        var hwnd = new WindowInteropHelper(w).Handle;
        if (hwnd == IntPtr.Zero || !Native.GetWindowRect(hwnd, out var r)) return;
        var area = WinForms.Screen.FromHandle(hwnd).WorkingArea;
        Place(w, area, _ => (r.Left, r.Top));
    }

    private static void Place(Window w, System.Drawing.Rectangle area, Func<(int w, int h), (int x, int y)> origin)
    {
        var hwnd = new WindowInteropHelper(w).Handle;
        if (hwnd == IntPtr.Zero || !Native.GetWindowRect(hwnd, out var r)) return;
        var size = (w: r.Right - r.Left, h: r.Bottom - r.Top);
        var (x, y) = origin(size);
        x = Math.Clamp(x, area.Left, Math.Max(area.Left, area.Right - size.w));
        y = Math.Clamp(y, area.Top, Math.Max(area.Top, area.Bottom - size.h));
        Native.SetWindowPos(hwnd, IntPtr.Zero, x, y, 0, 0,
            Native.SWP_NOSIZE | Native.SWP_NOZORDER | Native.SWP_NOACTIVATE);
    }

    public static bool Ctrl => Keyboard.Modifiers == ModifierKeys.Control;
}
