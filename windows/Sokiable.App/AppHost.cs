using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Threading;
using Sokiable.Core;
using WinForms = System.Windows.Forms;

namespace Sokiable.App;

/// The tray app: icon and menu, hotkeys, and the lookup / review entry points.
internal sealed class AppHost : IDisposable
{
    public Settings Settings { get; } = Settings.Load();
    public DictionaryStore? Store { get; }
    public UserWords Words { get; }

    private readonly WinForms.NotifyIcon _tray;
    private readonly HotKeys _hotKeys = new();
    private readonly Dispatcher _ui = Dispatcher.CurrentDispatcher;
    private LookupWindow? _panel;
    private ReviewWindow? _review;
    private WinForms.ToolStripMenuItem _reviewItem = null!, _countItem = null!, _loginItem = null!;
    private WinForms.ToolStripMenuItem _langMenu = null!, _agentMenu = null!;

    public AppHost()
    {
        Directory.CreateDirectory(Paths.Folder);
        Words = new UserWords(Paths.UserWords);
        if (File.Exists(Paths.Dictionary))
        {
            Store = new DictionaryStore(Paths.Dictionary);
            Store.TargetLanguage = Settings.TargetLanguage is { } t && Store.AvailableLanguages.Contains(t)
                ? t : Languages.DefaultFor(Store.AvailableLanguages);
        }

        _tray = new WinForms.NotifyIcon { Icon = MakeIcon(), Text = "Sokiable", Visible = true, ContextMenuStrip = BuildMenu() };
        _tray.MouseClick += (_, e) => { if (e.Button == WinForms.MouseButtons.Left) OpenReview(); };

        var failed = new List<string>();
        const uint ctrlAlt = Native.MOD_CONTROL | Native.MOD_ALT;
        if (!_hotKeys.Register(ctrlAlt, 'T', LookupSelection)) failed.Add("Ctrl+Alt+T");
        if (!_hotKeys.Register(ctrlAlt, 'O', LookupRegion)) failed.Add("Ctrl+Alt+O");
        if (!_hotKeys.Register(ctrlAlt, 'R', OpenReview)) failed.Add("Ctrl+Alt+R");
        if (failed.Count > 0)
            _tray.ShowBalloonTip(5000, "Sokiable", $"{string.Join(", ", failed)} is used by another app. Use the tray menu instead.", WinForms.ToolTipIcon.Warning);

        if (Store is null) ShowMissingDictionary();
        RefreshMenu();
    }

    // MARK: Entry points

    private async void LookupSelection()
    {
        if (Store is null) { ShowMissingDictionary(); return; }
        var app = ForegroundAppName();
        var text = await ClipboardTools.ReadSelectionAsync();
        if (string.IsNullOrWhiteSpace(text)) { Show(new LookupResult.Empty(""), null, app); return; }
        await Lookup(text, app, null);
    }

    private async void LookupRegion()
    {
        if (Store is null) { ShowMissingDictionary(); return; }
        var app = ForegroundAppName();
        var image = await ClipboardTools.CaptureRegionAsync();
        if (image is null) return;   // cancelled
        try
        {
            var text = await Ocr.RecognizeAsync(image);
            if (string.IsNullOrWhiteSpace(text)) { Show(new LookupResult.Empty(""), "No text found in the image.", app); return; }
            await Lookup(text, app, "Recognized from the screen");
        }
        catch (Exception ex)
        {
            _tray.ShowBalloonTip(5000, "Sokiable", ex.Message, WinForms.ToolTipIcon.Error);
        }
    }

    private async Task Lookup(string text, string? app, string? note) =>
        Show(await Store!.LookupAsync(text), note, app);

    private void Show(LookupResult r, string? note, string? app)
    {
        _panel?.Close();
        _panel = new LookupWindow(this, r, note, app);
        _panel.Closed += (_, _) => _panel = null;
        _panel.Show();
        _panel.Activate();
    }

    public void OpenReview()
    {
        _ui.Invoke(() =>
        {
            if (_review is not null) { _review.Activate(); return; }
            _review = new ReviewWindow(this);
            _review.Closed += (_, _) => _review = null;
            _review.Show();
            _review.Activate();
        });
    }

    private static string? ForegroundAppName()
    {
        try
        {
            Native.GetWindowThreadProcessId(Native.GetForegroundWindow(), out var pid);
            using var p = Process.GetProcessById((int)pid);
            return p.MainModule?.FileVersionInfo.FileDescription is { Length: > 0 } d ? d : p.ProcessName;
        }
        catch { return null; }
    }

    // MARK: Tray menu

    private WinForms.ContextMenuStrip BuildMenu()
    {
        var m = new WinForms.ContextMenuStrip();
        m.Items.Add(Item("Translate Selection\tCtrl+Alt+T", LookupSelection));
        m.Items.Add(Item("Translate Screen Region\tCtrl+Alt+O", LookupRegion));
        m.Items.Add(new WinForms.ToolStripSeparator());
        _reviewItem = Item("Review Words\tCtrl+Alt+R", OpenReview);
        m.Items.Add(_reviewItem);
        _countItem = new WinForms.ToolStripMenuItem { Enabled = false };
        m.Items.Add(_countItem);
        m.Items.Add(Item("Export My Words as CSV…", ExportCsv));
        m.Items.Add(new WinForms.ToolStripSeparator());
        _langMenu = new WinForms.ToolStripMenuItem("Translate Into");
        m.Items.Add(_langMenu);
        _agentMenu = new WinForms.ToolStripMenuItem("Explain With");
        m.Items.Add(_agentMenu);
        m.Items.Add(Item("Open Sokiable Folder", () => Process.Start("explorer.exe", Paths.Folder)));
        _loginItem = Item("Launch at Login", () => { Settings.LaunchAtLogin = !Settings.LaunchAtLogin; RefreshMenu(); });
        m.Items.Add(_loginItem);
        m.Items.Add(new WinForms.ToolStripSeparator());
        m.Items.Add(Item("Quit Sokiable", () => System.Windows.Application.Current.Shutdown()));
        m.Opening += (_, _) => RefreshMenu();
        return m;
    }

    private static WinForms.ToolStripMenuItem Item(string title, Action a)
    {
        var i = new WinForms.ToolStripMenuItem(title);
        i.Click += (_, _) => a();
        return i;
    }

    public void RefreshMenu()
    {
        var due = Words.DueCount(DateTimeOffset.UtcNow);
        _reviewItem.Text = due > 0 ? $"Review Words ({due} due)\tCtrl+Alt+R" : "Review Words\tCtrl+Alt+R";
        _countItem.Text = $"My words: {Words.Count}";
        _loginItem.Checked = Settings.LaunchAtLogin;
        _tray.Text = due > 0 ? $"Sokiable — {due} words to review" : "Sokiable";

        _langMenu.DropDownItems.Clear();
        _langMenu.Enabled = Store is not null;
        if (Store is not null)
            foreach (var code in Store.AvailableLanguages.OrderBy(Languages.EnglishName))
            {
                var c = code;
                var i = Item(Languages.EnglishName(c), () =>
                {
                    Store.TargetLanguage = c;
                    Settings.TargetLanguage = c;
                    Settings.Save();
                    _panel?.Close();
                });
                i.Checked = c == Store.TargetLanguage;
                _langMenu.DropDownItems.Add(i);
            }

        _agentMenu.DropDownItems.Clear();
        foreach (var a in Enum.GetValues<Agent>())
        {
            var agent = a;
            var available = Explainer.IsSupported(a) && Explainer.Executable(a) is not null;
            var title = !Explainer.IsSupported(a) ? $"{Explainer.Title(a)} — not supported on Windows yet"
                      : available ? Explainer.Title(a) : $"{Explainer.Title(a)} — not installed";
            var i = Item(title, () => { Settings.Agent = agent; Settings.Save(); });
            i.Enabled = available;
            i.Checked = a == Settings.Agent;
            _agentMenu.DropDownItems.Add(i);
        }
    }

    private void ExportCsv()
    {
        using var d = new WinForms.SaveFileDialog { FileName = "sokiable-words.csv", Filter = "CSV|*.csv" };
        if (d.ShowDialog() != WinForms.DialogResult.OK) return;
        try { Words.ExportCsv(d.FileName); }
        catch (Exception ex) { System.Windows.MessageBox.Show(ex.Message, "Couldn’t save the file"); }
    }

    private void ShowMissingDictionary()
    {
        var r = System.Windows.MessageBox.Show(
            $"Sokiable needs its dictionary file, dict.sqlite, in\n{Paths.Folder}\n\n" +
            "Download it from the project’s GitHub Releases page, or build it with scripts\\fetch-dict.ps1 " +
            "(needs Python), then restart Sokiable.\n\nOpen the folder now?",
            "Dictionary not found", System.Windows.MessageBoxButton.YesNo, System.Windows.MessageBoxImage.Information);
        if (r == System.Windows.MessageBoxResult.Yes) Process.Start("explorer.exe", Paths.Folder);
    }

    /// A small book-like tile, drawn so the repository needs no binary icon.
    private static Icon MakeIcon()
    {
        using var bmp = new Bitmap(32, 32);
        using (var g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
            using var path = new GraphicsPath();
            path.AddArc(2, 2, 10, 10, 180, 90);
            path.AddArc(20, 2, 10, 10, 270, 90);
            path.AddArc(20, 20, 10, 10, 0, 90);
            path.AddArc(2, 20, 10, 10, 90, 90);
            path.CloseFigure();
            using var fill = new SolidBrush(Color.FromArgb(0, 103, 192));
            g.FillPath(fill, path);
            using var font = new Font("Segoe UI", 17, System.Drawing.FontStyle.Bold, GraphicsUnit.Pixel);
            var size = g.MeasureString("S", font);
            g.DrawString("S", font, Brushes.White, (32 - size.Width) / 2, (32 - size.Height) / 2);
        }
        return Icon.FromHandle(bmp.GetHicon());
    }

    public void Dispose()
    {
        _hotKeys.Dispose();
        _tray.Visible = false;
        _tray.Dispose();
        Store?.Dispose();
        Words.Dispose();
    }
}
