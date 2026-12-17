namespace Sokiable.Core;

public sealed record SenseInfo(string Gloss, string? Example, IReadOnlyList<string> Tr);

/// One part of speech of a headword. OtherTr: translations not tied to a sense.
public sealed record PosBlock(string Pos, string? Ipa, IReadOnlyList<SenseInfo> Senses, IReadOnlyList<string> OtherTr);

public sealed record WordCard(string Surface, string Headword, IReadOnlyList<PosBlock> Blocks)
{
    public string? Ipa => Blocks.Select(b => b.Ipa).FirstOrDefault(i => i is not null);

    public string MainTranslation =>
        string.Join(", ", Blocks.SelectMany(b => b.Senses.SelectMany(s => s.Tr).Concat(b.OtherTr)).Distinct().Take(3));
}

public sealed record Lexeme(string Surface, string? Base, bool IsPhrase, string? Pos, IReadOnlyList<string> Tr,
    string? Gloss);

public abstract record LookupResult
{
    public sealed record Word(WordCard Card) : LookupResult;
    public sealed record Sentence(string Text, IReadOnlyList<Lexeme> Items) : LookupResult;
    /// Not English: no breakdown.
    public sealed record Foreign(string Text) : LookupResult;
    public sealed record Empty(string Text) : LookupResult;
}
