using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Input;
using Sokiable.Core;
using Button = System.Windows.Controls.Button;
using HorizontalAlignment = System.Windows.HorizontalAlignment;
using KeyEventArgs = System.Windows.Input.KeyEventArgs;
using Orientation = System.Windows.Controls.Orientation;

namespace Sokiable.App;

/// Flashcards for saved words: the word in its sentence on the front; translation and senses
/// on the back; Space shows the answer, 1–4 grade it, Esc closes.
internal sealed class ReviewWindow : Window
{
    private const double PanelWidth = 460;
    private readonly AppHost _host;
    private readonly List<ReviewCard> _queue;
    private bool _revealed;
    private int _reviewed;
    private WordCard? _dictCard;

    public ReviewWindow(AppHost host)
    {
        _host = host;
        _queue = host.Words.DueCards(DateTimeOffset.UtcNow);
        Ui.StyleFloating(this, PanelWidth);
        PreviewKeyDown += OnKey;
        ContentRendered += (_, _) => Ui.PlaceCentered(this);
        SizeChanged += (_, _) => Ui.KeepOnScreen(this);
        Closed += (_, _) => _host.RefreshMenu();
        Prepare();
    }

    private ReviewCard? Current => _queue.Count > 0 ? _queue[0] : null;

    private void Render()
    {
        var root = new StackPanel { MinHeight = 420 };
        if (Current is not { } card)
        {
            root.Children.Add(Done());
        }
        else
        {
            var top = new DockPanel();
            if (card.State.Reps == 0 && card.State.Lapses == 0)
            {
                var badge = Ui.Text("NEW", 10.5, Ui.Accent, FontWeights.Bold);
                DockPanel.SetDock(badge, Dock.Right);
                top.Children.Add(badge);
            }
            top.Children.Add(Ui.Text($"{_queue.Count} left", 11.5, Ui.Secondary));
            root.Children.Add(top);

            var word = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 18, 0, 8)
            };
            word.Children.Add(Ui.Text(card.Word, 30, weight: FontWeights.Bold, wrap: false));
            word.Children.Add(Ui.IconButton(Ui.IconSpeak, "Speak", () => Speaker.Speak(card.Word, slow: true), 18));
            root.Children.Add(word);
            if (card.Context is { } ctx) root.Children.Add(Context(ctx, card.Surface ?? card.Word));

            if (_revealed)
            {
                root.Children.Add(Ui.Divider());
                if (_dictCard?.Ipa is { } ipa) root.Children.Add(Centered(Ui.Text(ipa, 14, Ui.Secondary)));
                var main = _dictCard?.MainTranslation is { Length: > 0 } m ? m : card.Translation ?? "—";
                root.Children.Add(Centered(Ui.Text(main, 19, weight: FontWeights.SemiBold)));
                if (_dictCard?.Blocks.FirstOrDefault() is { } block)
                {
                    var senses = new StackPanel { Margin = new Thickness(0, 10, 0, 0) };
                    senses.Children.Add(Ui.Text(block.Pos.ToUpperInvariant(), 11, Ui.Secondary, FontWeights.SemiBold));
                    var i = 0;
                    foreach (var s in block.Senses.Take(3))
                    {
                        i++;
                        if (s.Tr.Count > 0) senses.Children.Add(Ui.Text(string.Join(", ", s.Tr), 13.5,
                            weight: FontWeights.Medium));
                        senses.Children.Add(new TextBlock
                        {
                            Text = $"{i}. {s.Gloss}",
                            TextWrapping = TextWrapping.Wrap,
                            FontSize = 13,
                            Foreground = Ui.Secondary,
                            Margin = new Thickness(0, 0, 0, 6)
                        });
                    }
                    root.Children.Add(new ScrollViewer
                    {
                        Content = senses,
                        MaxHeight = 170,
                        VerticalScrollBarVisibility = ScrollBarVisibility.Auto
                    });
                }
            }
            root.Children.Add(new Border { Height = 16 });
            root.Children.Add(Controls(card));
        }
        Content = Ui.Chrome(root, PanelWidth);
    }

    private UIElement Controls(ReviewCard card)
    {
        var col = new StackPanel();
        if (!_revealed)
        {
            var show = new Button
            {
                Content = "Show Answer",
                Padding = new Thickness(0, 6, 0, 6),
                Background = Ui.Accent,
                Foreground = System.Windows.Media.Brushes.White,
                BorderThickness = new Thickness(0),
                Focusable = false
            };
            show.Click += (_, _) => Reveal();
            col.Children.Add(show);
            col.Children.Add(Centered(Ui.Text("Space to show the answer", 11, Ui.Tertiary)));
            return col;
        }
        var grid = new UniformGrid { Columns = 4 };
        foreach (var g in Enum.GetValues<Srs.Grade>())
        {
            var label = new StackPanel();
            label.Children.Add(Centered(Ui.Text(g.ToString(), 13.5, weight: FontWeights.Medium)));
            label.Children.Add(Centered(Ui.Text(Srs.Label(card.State, g), 11, Ui.Secondary)));
            var b = new Button
            {
                Content = label,
                Margin = new Thickness(3, 0, 3, 0),
                Padding = new Thickness(0, 4, 0, 4),
                Background = g == Srs.Grade.Again ? Tint(0xFB, 0xE3, 0xE1)
                           : g == Srs.Grade.Good ? Tint(0xDC, 0xEB, 0xFA)
                           : Ui.Fill,
                BorderThickness = new Thickness(0),
                Focusable = false,
            };
            b.Click += (_, _) => Grade(g);
            grid.Children.Add(b);
        }
        col.Children.Add(grid);
        col.Children.Add(Centered(Ui.Text("1 again · 2 hard · 3 good · 4 easy", 11, Ui.Tertiary)));
        return col;
    }

    private UIElement Done()
    {
        var col = new StackPanel { Margin = new Thickness(0, 90, 0, 0) };
        col.Children.Add(Centered(new TextBlock
        {
            Text = "",
            FontFamily = Ui.Icons,
            FontSize = 40,
            Foreground = System.Windows.Media.Brushes.SeaGreen
        }));
        col.Children.Add(Centered(Ui.Text(_reviewed == 0 ? "Nothing to review" : "All done for now", 20,
            weight: FontWeights.Bold)));
        col.Children.Add(Centered(Ui.Text(_reviewed == 0
            ? "Save words from the panel with Ctrl+D, and they will show up here."
            : $"Reviewed {_reviewed} cards. Come back when more are due.", 13, Ui.Secondary)));
        var close = new Button
        {
            Content = "Close",
            Padding = new Thickness(18, 4, 18, 4),
            Margin = new Thickness(0,
            24, 0, 0),
            HorizontalAlignment = HorizontalAlignment.Center,
            Focusable = false
        };
        close.Click += (_, _) => Close();
        col.Children.Add(close);
        return col;
    }

    private static System.Windows.Media.SolidColorBrush Tint(byte r, byte g, byte b) =>
        new(System.Windows.Media.Color.FromRgb(r, g, b));

    private static TextBlock Context(string text, string word)
    {
        var tb = new TextBlock
        {
            TextWrapping = TextWrapping.Wrap,
            TextAlignment = TextAlignment.Center,
            FontSize = 13.5,
            Foreground = Ui.Secondary
        };
        var i = text.IndexOf(word, StringComparison.OrdinalIgnoreCase);
        if (i < 0) { tb.Text = text; return tb; }
        tb.Inlines.Add(new Run(text[..i]));
        tb.Inlines.Add(new Run(text.Substring(i, word.Length))
        {
            FontWeight = FontWeights.SemiBold,
            Foreground = Ui.Primary
        });
        tb.Inlines.Add(new Run(text[(i + word.Length)..]));
        return tb;
    }

    private static T Centered<T>(T e) where T : FrameworkElement
    {
        e.HorizontalAlignment = HorizontalAlignment.Center;
        if (e is TextBlock tb) tb.TextAlignment = TextAlignment.Center;
        return e;
    }

    private void Reveal()
    {
        if (Current is null || _revealed) return;
        _revealed = true;
        Render();
    }

    private void Grade(Srs.Grade g)
    {
        if (!_revealed || Current is not { } card) return;
        var (state, due) = Srs.Next(card.State, g, DateTimeOffset.UtcNow);
        _host.Words.Record(card.Word, state, due);
        _queue.RemoveAt(0);
        _reviewed++;
        if (g == Srs.Grade.Again) _queue.Add(card with { State = state });   // again later in this session
        Prepare();
    }

    private async void Prepare()
    {
        _revealed = false;
        _dictCard = null;
        Render();
        if (Current is not { } c || _host.Store is null) return;
        var card = await _host.Store.CardAsync(c.Word);
        if (Current?.Word != c.Word) return;
        _dictCard = card;
        if (_revealed) Render();
    }

    private void OnKey(object sender, KeyEventArgs e)
    {
        switch (e.Key)
        {
            case Key.Escape: Close(); break;
            case Key.Space: Reveal(); break;
            case Key.D1 or Key.NumPad1: Grade(Srs.Grade.Again); break;
            case Key.D2 or Key.NumPad2: Grade(Srs.Grade.Hard); break;
            case Key.D3 or Key.NumPad3: Grade(Srs.Grade.Good); break;
            case Key.D4 or Key.NumPad4: Grade(Srs.Grade.Easy); break;
            case Key.Enter when Current is null: Close(); break;
            default: return;
        }
        e.Handled = true;
    }
}
