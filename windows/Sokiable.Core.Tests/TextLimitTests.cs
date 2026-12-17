namespace Sokiable.Core.Tests;

public class TextLimitTests
{
    [Fact]
    public void Short_text_is_unchanged()
    {
        Assert.Equal("hello", TextLimit.Truncate("hello"));
        Assert.Equal("", TextLimit.Truncate(""));
    }

    [Fact]
    public void Text_of_exactly_the_limit_is_unchanged()
    {
        var text = new string('a', TextLimit.MaxText);
        Assert.Equal(text, TextLimit.Truncate(text));
    }

    [Fact]
    public void Long_text_is_cut_to_the_limit()
    {
        var cut = TextLimit.Truncate(new string('a', TextLimit.MaxText + 500));
        Assert.Equal(TextLimit.MaxText, cut.Length);
    }

    [Fact]
    public void Surrogate_pair_on_the_boundary_is_not_split()
    {
        const string emoji = "\U0001F600"; // two UTF-16 units
        var text = new string('a', TextLimit.MaxText - 1) + emoji + "tail";
        var cut = TextLimit.Truncate(text);
        Assert.Equal(TextLimit.MaxText - 1, cut.Length);
        Assert.False(char.IsHighSurrogate(cut[^1]));
    }

    [Fact]
    public void Surrogate_pair_that_fits_is_kept()
    {
        const string emoji = "\U0001F600";
        var text = new string('a', TextLimit.MaxText - 2) + emoji + "tail";
        Assert.EndsWith(emoji, TextLimit.Truncate(text), StringComparison.Ordinal);
        Assert.Equal(TextLimit.MaxText, TextLimit.Truncate(text).Length);
    }
}
