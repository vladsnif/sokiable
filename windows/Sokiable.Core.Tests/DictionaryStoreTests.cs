namespace Sokiable.Core.Tests;

public class DictionaryStoreTests : IDisposable
{
    private readonly DictionaryStore _store = new(Fixture.BuildDictionary());

    public void Dispose() => _store.Dispose();

    [Fact]
    public void Tokenize_lowercases_and_keeps_apostrophes()
    {
        Assert.Equal(new[] { "she", "didn't", "give", "up" }, DictionaryStore.Tokenize("She didn’t give up!"));
    }

    [Fact]
    public void Reads_languages_from_meta()
    {
        Assert.Equal(new[] { "de", "uk" }, _store.AvailableLanguages);
    }

    [Fact]
    public void Inflected_word_opens_the_lemma_card()
    {
        var r = Assert.IsType<LookupResult.Word>(_store.Analyze("postponed"));
        Assert.Equal("postpone", r.Card.Headword);
        Assert.Equal("відклада́ти", r.Card.MainTranslation);
        Assert.Equal("/poʊstˈpoʊn/", r.Card.Ipa);
    }

    [Fact]
    public void Inflected_phrasal_verb_selection_opens_its_card()
    {
        var r = Assert.IsType<LookupResult.Word>(_store.Analyze("gave up"));
        Assert.Equal("give up", r.Card.Headword);
    }

    [Fact]
    public void Sentence_is_split_into_lexemes_with_phrases()
    {
        var r = Assert.IsType<LookupResult.Sentence>(_store.Analyze("She gave up smoking."));
        Assert.Equal(new[] { "she", "gave up", "smoking" }, r.Items.Select(i => i.Surface));
        var phrase = r.Items[1];
        Assert.True(phrase.IsPhrase);
        Assert.Equal("give up", phrase.Base);
        Assert.Equal(new[] { "кида́ти" }, phrase.Tr);
    }

    [Fact]
    public void Spelling_variants_are_not_treated_as_inflections()
    {
        var r = Assert.IsType<LookupResult.Word>(_store.Analyze("the"));
        Assert.Equal("the", r.Card.Headword);
    }

    [Fact]
    public void Target_language_changes_translations()
    {
        _store.TargetLanguage = "de";
        var r = Assert.IsType<LookupResult.Word>(_store.Analyze("give up"));
        Assert.Equal("aufgeben", r.Card.MainTranslation);
    }

    [Theory]
    [InlineData("Доброго ранку, як справи?")]
    [InlineData("Wir haben das Treffen leider verschoben")]
    public void Non_english_text_is_foreign(string text)
    {
        Assert.IsType<LookupResult.Foreign>(_store.Analyze(text));
    }

    [Fact]
    public void Punctuation_only_is_empty()
    {
        Assert.IsType<LookupResult.Empty>(_store.Analyze(" ... "));
    }

    [Fact]
    public void Placeholders_are_numbered_outside_strings()
    {
        Assert.Equal("a=$1 AND b LIKE 'x?%' AND c=$2", Db.NumberPlaceholders("a=? AND b LIKE 'x?%' AND c=?"));
    }
}
