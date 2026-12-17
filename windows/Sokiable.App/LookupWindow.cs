using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using Sokiable.Core;
using Cursors = System.Windows.Input.Cursors;
using KeyEventArgs = System.Windows.Input.KeyEventArgs;
using Orientation = System.Windows.Controls.Orientation;

namespace Sokiable.App;

/// The floating panel: word card, sentence breakdown, or a note. Esc closes, Ctrl+R speaks,
/// Ctrl+D saves the word, Ctrl+E explains through the chosen agent; clicking away closes it.
internal sealed class LookupWindow : Window
{
    private const double PanelWidth = 440;
    private readonly AppHost _host;
    private readonly LookupResult _result;
    private readonly string? _note, _sourceApp;
    private readonly StackPanel _explanation = new();
    private Button? _explainButton;
    private bool _explaining;

    public LookupWindow(AppHost host, LookupResult result, string? note, string? sourceApp)
    {
        _host = host;
        _result = result;
        _note = note;
        _sourceApp = sourceApp;
        Ui.StyleFloating(this, PanelWidth);
        Content = Ui.Chrome(Build(), PanelWidth);
        PreviewKeyDown += OnKey;
        Deactivated += (_, _) => { if (!_explaining) Close(); };
        SizeChanged += (_, _) => Ui.KeepOnScreen(this);
        ContentRendered += (_, _) => Ui.PlaceNearCursor(this);
    }

    private StackPanel Build()
    {
        // The explanation survives a rebuild (Ctrl+D), so take it out of the old tree first.
        (_explanation.Parent as Panel)?.Children.Remove(_explanation);
        var root = new StackPanel();
        if (_note is not null) root.Children.Add(Ui.Text(_note, 11.5, Ui.Secondary));

        var body = new StackPanel();
        switch (_result)
        {
            case LookupResult.Word w:
                root.Children.Add(WordHeader(w.Card));
                BuildCard(body, w.Card);
                break;
            case LookupResult.Sentence s:
                BuildSentence(body, s);
                break;
            case LookupResult.Foreign f:
                body.Children.Add(Ui.Text(f.Text, 13, Ui.Secondary));
                body.Children.Add(Spaced(Ui.Text("This doesn’t look like English. The word breakdown and dictionary work for "
                    + "English text; Explain (Ctrl+E) can still translate it.", 12, Ui.Tertiary), 8));
                break;
            case LookupResult.Empty e:
                body.Children.Add(Ui.Text(
                    e.Text.Length == 0 ? "Nothing is selected." : $"No English words found in “{Trim(e.Text, 80)}”.",
                    13, Ui.Secondary));
                break;
        }
        root.Children.Add(new ScrollViewer
        {
            Content = body,
            MaxHeight = 460,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            Padding = new Thickness(0, 0, 6, 0),
        });
        root.Children.Add(_explanation);
        root.Children.Add(Ui.Divider());
        root.Children.Add(Footer());
        return root;
    }

    // MARK: Word

    private StackPanel WordHeader(WordCard card)
    {
        var col = new StackPanel { Margin = new Thickness(0, 0, 0, 8) };
        var row = new DockPanel { LastChildFill = false };
        var save = SaveButton(card.Headword, card.Surface, card.MainTranslation, context: null, size: 18);
        DockPanel.SetDock(save, Dock.Right);
        row.Children.Add(save);
        var left = new StackPanel { Orientation = Orientation.Horizontal };
        left.Children.Add(Ui.Text(card.Headword, 22, weight: FontWeights.Bold, wrap: false));
        if (card.Ipa is { } ipa) left.Children.Add(Spaced(Ui.Text(ipa, 14, Ui.Secondary, wrap: false), 0, 10));
        left.Children.Add(Ui.IconButton(Ui.IconSpeak, "Speak (Ctrl+R)", () => Speaker.Speak(card.Headword,
            slow: true)));
        row.Children.Add(left);
        col.Children.Add(row);
        if (card.Surface != card.Headword) col.Children.Add(Ui.Text($"in the text: {card.Surface}", 11.5,
            Ui.Secondary));
        return col;
    }

    private void BuildCard(StackPanel body, WordCard card)
    {
        if (card.MainTranslation.Length == 0)
            body.Children.Add(Spaced(Ui.Text(
                $"No {Languages.EnglishName(_host.Store!.TargetLanguage)} translation in the dictionary — "
                + "Explain (Ctrl+E) can help.", 12, Ui.Tertiary), 0, 0, 8));
        foreach (var block in card.Blocks)
        {
            body.Children.Add(Spaced(Ui.Text(block.Pos.ToUpperInvariant(), 11, Ui.Secondary, FontWeights.SemiBold), 0,
                0, 4, 4));
            var n = 0;
            foreach (var s in block.Senses)
            {
                n++;
                var row = new Grid { Margin = new Thickness(0, 0, 0, 8) };
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(22) });
                row.ColumnDefinitions.Add(new ColumnDefinition());
                row.Children.Add(Ui.Text($"{n}.", 13, Ui.Secondary));
                var col = new StackPanel();
                Grid.SetColumn(col, 1);
                if (s.Tr.Count > 0) col.Children.Add(Ui.Text(string.Join(", ", s.Tr), 14,
                    weight: FontWeights.SemiBold));
                col.Children.Add(Ui.Text(s.Gloss, 13, s.Tr.Count > 0 ? Ui.Secondary : Ui.Primary));
                if (s.Example is { } ex) col.Children.Add(Ui.Text(ex, 12, Ui.Secondary, italic: true));
                row.Children.Add(col);
                body.Children.Add(row);
            }
            if (block.OtherTr.Count > 0)
                body.Children.Add(Spaced(Ui.Text(string.Join(", ", block.OtherTr), 14, weight: FontWeights.SemiBold),
                    0, 0, 8));
        }
    }

    // MARK: Sentence

    private void BuildSentence(StackPanel body, LookupResult.Sentence s)
    {
        var top = new DockPanel();
        var speak = Ui.IconButton(Ui.IconSpeak, "Speak (Ctrl+R)", () => Speaker.Speak(s.Text));
        DockPanel.SetDock(speak, Dock.Right);
        top.Children.Add(speak);
        top.Children.Add(Ui.Text(s.Text, 13, Ui.Secondary));
        body.Children.Add(top);
        body.Children.Add(Spaced(Ui.Text("Whole-sentence translation isn’t on Windows yet: Explain (Ctrl+E) gives one.",
            11.5, Ui.Tertiary), 4, 0, 10));

        foreach (var lx in s.Items)
        {
            var row = new Grid { Margin = new Thickness(0, 0, 0, 8) };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(18) });
            row.ColumnDefinitions.Add(new ColumnDefinition());
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row.Children.Add(Ui.Text(lx.IsPhrase ? "★" : "•", 13, lx.IsPhrase ? Ui.Star : Ui.Tertiary));

            var col = new StackPanel();
            Grid.SetColumn(col, 1);
            var head = new WrapPanel();
            var surface = Ui.Text(lx.Surface, 14, weight: lx.IsPhrase ? FontWeights.SemiBold : FontWeights.Normal,
                wrap: false);
            surface.Cursor = Cursors.Hand;
            surface.ToolTip = "Click to speak";
            surface.MouseLeftButtonUp += (_, _) => Speaker.Speak(lx.Surface, slow: true);
            head.Children.Add(surface);
            if (lx.Base is { } b && b != lx.Surface) head.Children.Add(Spaced(Ui.Text($"→ {b}", 13, Ui.Secondary,
                wrap: false), 0, 6));
            if (lx.Pos is { } pos) head.Children.Add(Spaced(Ui.Text(pos, 11, Ui.Tertiary, wrap: false), 2, 6));
            col.Children.Add(head);
            if (lx.Tr.Count > 0) col.Children.Add(Ui.Text(string.Join(", ", lx.Tr), 13.5, weight: FontWeights.Medium));
            else if (lx.Gloss is { } g) col.Children.Add(Ui.Text(Trim(g, 140), 12, Ui.Secondary));
            else if (lx.Base is null) col.Children.Add(Ui.Text("not in the dictionary", 12, Ui.Tertiary));
            row.Children.Add(col);

            if (lx.Base is { } word)
            {
                var save = SaveButton(word, lx.Surface, (lx.Tr.Count > 0 ? lx.Tr[0] : null), s.Text, 16);
                Grid.SetColumn(save, 2);
                row.Children.Add(save);
            }
            body.Children.Add(row);
        }
    }

    // MARK: Footer, save, explain

    private DockPanel Footer()
    {
        var row = new DockPanel();
        var hint = Ui.Text("Ctrl+R speak · Ctrl+E explain · Ctrl+D save", 11, Ui.Tertiary, wrap: false);
        hint.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(hint, Dock.Right);
        row.Children.Add(hint);
        _explainButton = Ui.PillButton(Ui.IconSparkle, $"Explain · {Explainer.ShortTitle(_host.Settings.Agent)}",
            Explain);
        row.Children.Add(_explainButton);
        return row;
    }

    private Button SaveButton(string word, string? surface, string? translation, string? context, double size)
    {
        Button? button = null;
        void Refresh()
        {
            var saved = _host.Words.Contains(word);
            button!.Content = new TextBlock
            {
                Text = saved ? Ui.IconSaved : Ui.IconAdd,
                FontFamily = Ui.Icons,
                FontSize = size,
                Foreground = Ui.Accent
            };
            button.ToolTip = saved ? "Remove from my words" : "Add to my words (Ctrl+D)";
        }
        button = Ui.IconButton(Ui.IconAdd, "", () =>
        {
            if (_host.Words.Contains(word)) _host.Words.Remove(word);
            else _host.Words.Save(word, surface, string.IsNullOrEmpty(translation) ? null : translation, context,
                _sourceApp);
            Refresh();
            _host.RefreshMenu();
        }, size, Ui.Accent);
        button.Tag = word;
        Refresh();
        return button;
    }

    private async void Explain()
    {
        if (_explaining) return;
        var agent = _host.Settings.Agent;
        var request = _result switch
        {
            LookupResult.Word w when w.Card.Surface == w.Card.Headword => $"Word/phrase: “{w.Card.Headword}”",
            LookupResult.Word w => $"Word/phrase: “{w.Card.Headword}” (in the text: “{w.Card.Surface}”)",
            LookupResult.Sentence s => $"Sentence: “{s.Text}”",
            LookupResult.Foreign f => $"Text (not English): “{f.Text}”",
            LookupResult.Empty e => $"Text: “{e.Text}”",
            _ => "",
        };
        _explaining = true;
        _explanation.Children.Clear();
        _explanation.Children.Add(Ui.Divider());
        _explanation.Children.Add(Ui.Text($"{Explainer.ShortTitle(agent)} is explaining…", 13, Ui.Secondary));
        try
        {
            var text = await Explainer.ExplainAsync(agent, request, _host.Store!.TargetLanguage);
            _explanation.Children.RemoveAt(1);
            _explanation.Children.Add(Ui.Markdown(text));
        }
        catch (Exception ex)
        {
            _explanation.Children.RemoveAt(1);
            _explanation.Children.Add(Ui.Text("⚠️ " + ex.Message, 12.5, Ui.Secondary));
        }
        finally { _explaining = false; }
    }

    private void OnKey(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.Escape) { Close(); e.Handled = true; return; }
        if (!Ui.Ctrl) return;
        switch (e.Key)
        {
            case Key.R:
                Speaker.Speak(_result switch
                {
                    LookupResult.Word w => w.Card.Headword,
                    LookupResult.Sentence s => s.Text,
                    LookupResult.Foreign f => f.Text,
                    _ => "",
                }, slow: _result is LookupResult.Word);
                e.Handled = true;
                break;
            case Key.E:
                Explain();
                e.Handled = true;
                break;
            case Key.D when _result is LookupResult.Word w:
                if (_host.Words.Contains(w.Card.Headword)) _host.Words.Remove(w.Card.Headword);
                else _host.Words.Save(w.Card.Headword, w.Card.Surface, w.Card.MainTranslation, null, _sourceApp);
                Content = Ui.Chrome(Build(), PanelWidth);
                _host.RefreshMenu();
                e.Handled = true;
                break;
        }
    }

    private static T Spaced<T>(T e, double top = 0, double left = 0, double bottom = 0,
        double right = 0) where T : FrameworkElement
    {
        e.Margin = new Thickness(left, top, right, bottom);
        return e;
    }

    private static string Trim(string s, int n) => s.Length <= n ? s : s[..n] + "…";
}
