using System.Text;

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

    private string ExportedCsv(string word, string? translation, string? context)
    {
        _words.Save(word, null, translation, context, "test");
        var csv = Path.Combine(Path.GetTempPath(), $"sokiable-export-{Guid.NewGuid():N}.csv");
        try
        {
            _words.ExportCsv(csv);
            return Encoding.UTF8.GetString(File.ReadAllBytes(csv)); // keeps the BOM, unlike ReadAllText
        }
        finally { File.Delete(csv); }
    }

    [Theory]
    [InlineData("=1+1")]
    [InlineData("+1")]
    [InlineData("-1")]
    [InlineData("@SUM(A1)")]
    [InlineData("\tTabbed")]
    [InlineData("\rReturn")]
    public void Csv_cells_that_look_like_formulas_are_prefixed(string cell)
    {
        var csv = ExportedCsv("word", cell, null);
        Assert.Contains($"\"'{cell}\"", csv, StringComparison.Ordinal);
        Assert.DoesNotContain($"\"{cell}\"", csv, StringComparison.Ordinal);
    }

    [Fact]
    public void Csv_cells_that_are_plain_text_are_not_prefixed()
    {
        var csv = ExportedCsv("word", "кидати", "She gave up smoking.");
        Assert.Contains("\"кидати\"", csv, StringComparison.Ordinal);
        Assert.DoesNotContain("\"'", csv, StringComparison.Ordinal);
    }

    [Fact]
    public void Csv_quotes_are_doubled_and_empty_cells_stay_empty()
    {
        var csv = ExportedCsv("word", "say \"hi\"", null);
        Assert.Contains("\"say \"\"hi\"\"\"", csv, StringComparison.Ordinal);
        Assert.Contains(",\"\",", csv, StringComparison.Ordinal);
    }

    [Fact]
    public void Csv_starts_with_header_and_utf8_bom()
    {
        var csv = ExportedCsv("word", null, null);
        Assert.StartsWith("\uFEFFword,surface,translation,context,source_app,created_at\n", csv, StringComparison.Ordinal);
    }
}
