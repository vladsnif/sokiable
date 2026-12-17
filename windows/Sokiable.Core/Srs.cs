namespace Sokiable.Core;

/// Review schedule: the same simplified SM-2 as app/Sources/Sokiable/Review.swift.
public static class Srs
{
    public readonly record struct State(double Interval, double Ease, int Reps, int Lapses)
    {
        public static State New => new(0, 2.5, 0, 0);
    }

    public enum Grade { Again = 1, Hard, Good, Easy }

    public static (State Next, DateTimeOffset Due) Next(State s, Grade g, DateTimeOffset now)
    {
        var n = s;
        switch (g)
        {
            case Grade.Again:
                n = n with { Reps = 0, Lapses = s.Lapses + 1, Interval = 0, Ease = Math.Max(1.3, s.Ease - 0.2) };
                return (n, now.AddMinutes(1));   // again in this session
            case Grade.Hard:
                n = n with
                {
                    Interval = s.Reps == 0 ? 1 : Math.Max(1, s.Interval * 1.2),
                    Ease = Math.Max(1.3,
                    s.Ease - 0.15)
                };
                break;
            case Grade.Good:
                n = n with { Interval = GoodInterval(s) };
                break;
            case Grade.Easy:
                n = n with
                {
                    Interval = s.Reps == 0 ? 4 : Math.Max(GoodInterval(s) + 1, Round(s.Interval * s.Ease * 1.3)),
                    Ease = s.Ease + 0.15,
                };
                break;
        }
        n = n with { Reps = n.Reps + 1 };
        return (n, now.AddDays(n.Interval));
    }

    private static double GoodInterval(State s) => s.Reps switch
    {
        0 => 1,
        1 => 3,
        _ => Round(s.Interval * s.Ease),
    };

    /// Halves round up, like Swift's rounded(), so both apps schedule the same days.
    private static double Round(double d) => Math.Round(d, MidpointRounding.AwayFromZero);

    /// "1m", "1d", "3d", "2mo" — shown under the grade buttons.
    public static string Label(State s, Grade g)
    {
        if (g == Grade.Again) return "1m";
        var d = Next(s, g, DateTimeOffset.UnixEpoch).Next.Interval;
        if (d < 30) return $"{(int)d}d";
        if (d < 365) return $"{(int)Round(d / 30)}mo";
        return $"{d / 365:0.0}y";
    }
}

public sealed record ReviewCard(string Word, string? Surface, string? Translation, string? Context, Srs.State State);
