namespace Sokiable.Core.Tests;

public class SrsTests
{
    private static readonly DateTimeOffset Now = new(2026, 12, 16, 12, 0, 0, TimeSpan.Zero);

    [Fact]
    public void Good_answers_grow_the_interval_like_the_mac_app()
    {
        var s = Srs.State.New;
        var intervals = new List<double>();
        for (var i = 0; i < 4; i++)
        {
            (s, _) = Srs.Next(s, Srs.Grade.Good, Now);
            intervals.Add(s.Interval);
        }
        Assert.Equal(new double[] { 1, 3, 8, 20 }, intervals);
    }

    [Fact]
    public void Again_resets_and_returns_in_a_minute()
    {
        var (s, _) = Srs.Next(Srs.State.New, Srs.Grade.Good, Now);
        var (again, due) = Srs.Next(s, Srs.Grade.Again, Now);
        Assert.Equal(0, again.Reps);
        Assert.Equal(1, again.Lapses);
        Assert.Equal(Now.AddMinutes(1), due);
        Assert.True(again.Ease < s.Ease);
    }

    [Fact]
    public void Easy_is_always_longer_than_good()
    {
        var s = Srs.State.New;
        for (var i = 0; i < 5; i++)
        {
            Assert.True(Srs.Next(s, Srs.Grade.Easy, Now).Next.Interval > Srs.Next(s, Srs.Grade.Good,
                Now).Next.Interval);
            (s, _) = Srs.Next(s, Srs.Grade.Good, Now);
        }
    }

    [Fact]
    public void Labels()
    {
        Assert.Equal(new[] { "1m", "1d", "1d", "4d" }, Enum.GetValues<Srs.Grade>().Select(g => Srs.Label(Srs.State.New,
            g)));
    }
}
