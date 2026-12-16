namespace Sokiable.Core.Tests;

public class UserWordsTests : IDisposable
{
    private readonly string _path = Path.Combine(Path.GetTempPath(), $"sokiable-user-{Guid.NewGuid():N}.sqlite");
    private readonly UserWords _words;
    private static readonly DateTimeOffset Now = DateTimeOffset.UtcNow;

    public UserWordsTests() => _words = new UserWords(_path);

    public void Dispose() => _words.Dispose();

    [Fact]
    public void Saved_words_are_due_until_reviewed()
    {
        _words.Save("Give up", "gave up", "кидати", "She gave up smoking.", "test");
        _words.Save("give up", "gave up", "кидати", "He gave up.", "test");
        Assert.True(_words.Contains("give up"));
        Assert.Equal(1, _words.Count);

        var due = Assert.Single(_words.DueCards(Now));
        Assert.Equal("give up", due.Word);
        Assert.NotNull(due.Context);

        var (s, when) = Srs.Next(due.State, Srs.Grade.Good, Now);
        _words.Record(due.Word, s, when);
        Assert.Equal(0, _words.DueCount(Now));
        Assert.Equal(1, _words.DueCount(Now.AddDays(2)));
    }

    [Fact]
    public void Removing_a_word_drops_its_card()
    {
        _words.Save("postpone", null, null, null, null);
        _words.Record("postpone", Srs.State.New, Now);
        _words.Remove("postpone");
        Assert.Empty(_words.DueCards(Now.AddYears(1)));
    }
}
