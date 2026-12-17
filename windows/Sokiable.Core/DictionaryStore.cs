using System.Globalization;
using System.Text.RegularExpressions;

namespace Sokiable.Core;

/// Offline English → <see cref="TargetLanguage"/> lookup over dict.sqlite (importer/build_dict.py).
/// A port of app/Sources/Sokiable/Dictionary.swift. macOS also asks NLTagger for lemmas; here the
/// dictionary's own inflection data (forms, "form of" senses) does that job alone.
public sealed partial class DictionaryStore : IDisposable
{
    public const int MaxPhrase = 4;
    private static readonly string[] InflectionTags =
        ["past", "plural", "participle", "present", "third-person", "comparative", "superlative", "gerund"];

    private readonly Db _db;

    /// Wiktionary code of the language to translate into ("uk", "de", "cmn"…).
    public string TargetLanguage { get; set; } = "uk";

    /// Languages present in this dictionary file.
    public IReadOnlyList<string> AvailableLanguages { get; }

    public DictionaryStore(string path)
    {
        _db = new Db(path, readOnly: true);
        AvailableLanguages = (_db.Scalar("SELECT value FROM meta WHERE key='langs'") ?? "")
            .Split(',', StringSplitOptions.RemoveEmptyEntries);
    }

    public Task<LookupResult> LookupAsync(string text) => Task.Run(() => Analyze(text));

    public Task<WordCard> CardAsync(string headword) => Task.Run(() => BuildCard(headword, headword));

    // MARK: Analysis

    [GeneratedRegex(@"[\p{L}\p{M}]+(?:'[\p{L}\p{M}]+)*")]
    private static partial Regex WordRegex();

    public static List<string> Tokenize(string text) =>
        WordRegex().Matches(text.Replace('’', '\'')).Select(m => m.Value.ToLowerInvariant()).ToList();

    public LookupResult Analyze(string raw)
    {
        var text = raw.Trim();
        var toks = Tokenize(text);
        if (toks.Count == 0) return new LookupResult.Empty(text);
        if (IsForeign(text, toks)) return new LookupResult.Foreign(text);

        if (toks.Count == 1 && PickBase(toks[0]) is { } single)
            return new LookupResult.Word(BuildCard(toks[0], single));
        // A short selection that is itself an idiom / phrasal verb → full card.
        if (toks.Count <= MaxPhrase + 1 && PhraseMatch(toks, 0) is { } whole && whole.Length == toks.Count)
            return new LookupResult.Word(BuildCard(text.ToLowerInvariant(), whole.Headword));

        var items = new List<Lexeme>();
        for (var i = 0; i < toks.Count;)
        {
            if (PhraseMatch(toks, i) is { } p)
            {
                items.Add(MakeLexeme(string.Join(' ', toks.Skip(i).Take(p.Length)), p.Headword, isPhrase: true));
                i += p.Length;
            }
            else
            {
                items.Add(MakeLexeme(toks[i], PickBase(toks[i]), isPhrase: false));
                i++;
            }
        }
        return new LookupResult.Sentence(text, items);
    }

    /// Not English when the text is mostly in another script, or when most of a longer
    /// selection is unknown to the English dictionary. Short selections trust the dictionary.
    private bool IsForeign(string text, List<string> toks)
    {
        if (toks.Count <= MaxPhrase && HasEntry(string.Join(' ', toks))) return false;   // "déjà vu", "per se"

        var letters = text.Where(char.IsLetter).ToList();
        var latin = letters.Count(c => c <= 'ɏ');
        if (letters.Count > 0 && latin < letters.Count / 2) return true;               // Cyrillic, CJK, Arabic…

        if (toks.Count < 3) return false;
        var known = toks.Count(t => HasEntry(t) || CandidateLemmas(t).Any(HasEntry));
        return known < toks.Count * 0.6;
    }

    private (int Length, string Headword)? PhraseMatch(List<string> toks, int i)
    {
        var maxN = Math.Min(MaxPhrase, toks.Count - i);
        if (maxN < 2) return null;
        for (var n = maxN; n >= 2; n--)
        {
            var rest = toks.Skip(i + 1).Take(n - 1).ToList();
            foreach (var head in CandidateLemmas(toks[i]).Append(toks[i]))
            {
                var cand = string.Join(' ', rest.Prepend(head));
                if (HasEntry(cand)) return (n, Resolve(cand));
            }
        }
        return null;
    }

    /// Lemmas reached by genuine inflection (past, plural, -ing…), never spelling variants,
    /// so "the" doesn't become "thee".
    private List<string> CandidateLemmas(string surface)
    {
        var outList = new List<string>();
        void Add(string? s) { if (s is not null && s != surface && !outList.Contains(s)) outList.Add(s); }
        foreach (var r in _db.Rows("SELECT DISTINCT s.form_of, s.tags FROM senses s JOIN entries e ON e.id=s.entry_id "
            + "WHERE e.word_lc=? AND s.form_of IS NOT NULL", surface))
            if (r[0] is { } fo && r[1] is { } tags && InflectionTags.Any(tags.Contains)) Add(fo.ToLowerInvariant());
        foreach (var r in _db.Rows("SELECT DISTINCT e.word_lc, f.tags FROM forms f JOIN entries e ON e.id=f.entry_id "
            + "WHERE f.form_lc=? AND f.tags IS NOT NULL AND f.tags NOT LIKE 'form_of:%'", surface))
            if (r[1] is { } tags && InflectionTags.Any(tags.Contains)) Add(r[0]);
        return outList;
    }

    private string? PickBase(string w)
    {
        if (HasTranslation(w)) return w;
        var lemmas = CandidateLemmas(w);
        if (lemmas.FirstOrDefault(HasTranslation) is { } l1) return l1;
        if (IsRealWord(w)) return w;
        if (lemmas.FirstOrDefault(HasEntry) is { } l2) return l2;
        var r = Resolve(w);
        if (r != w && (HasTranslation(r) || IsRealWord(r))) return r;
        return HasEntry(w) ? w : null;
    }

    /// Follow "form of / spelling of" links to a real headword ("gave up" → "give up").
    private string Resolve(string word)
    {
        var w = word;
        var seen = new HashSet<string> { w };
        while (!IsRealWord(w)
               && _db.Scalar("SELECT s.form_of FROM senses s JOIN entries e ON e.id=s.entry_id "
                   + "WHERE e.word_lc=? AND s.form_of IS NOT NULL LIMIT 1", w)?.ToLowerInvariant() is { } next
               && seen.Add(next))
            w = next;
        return w;
    }

    // MARK: Queries

    private bool HasEntry(string w) => _db.Scalar("SELECT 1 FROM entries WHERE word_lc=? LIMIT 1", w) is not null;

    private bool IsRealWord(string w) =>
        _db.Scalar("SELECT 1 FROM senses s JOIN entries e ON e.id=s.entry_id "
            + "WHERE e.word_lc=? AND s.form_of IS NULL LIMIT 1", w) is not null;

    private bool HasTranslation(string w) =>
        _db.Scalar("SELECT 1 FROM translations t JOIN entries e ON e.id=t.entry_id WHERE e.word_lc=? AND t.lang=? "
            + "LIMIT 1", w, TargetLanguage) is not null;

    private Lexeme MakeLexeme(string surface, string? baseWord, bool isPhrase)
    {
        if (baseWord is null) return new Lexeme(surface, null, isPhrase, null, [], null);
        var tr = _db.Rows("SELECT t.word FROM translations t JOIN entries e ON e.id=t.entry_id "
            + "WHERE e.word_lc=? AND t.lang=? GROUP BY t.word ORDER BY MIN(t.id) LIMIT 4", baseWord, TargetLanguage)
            .Select(r => r[0]).OfType<string>().ToList();
        var g = _db.Rows("SELECT e.pos, s.gloss FROM senses s JOIN entries e ON e.id=s.entry_id "
            + "WHERE e.word_lc=? AND s.form_of IS NULL ORDER BY (SELECT COUNT(*) FROM translations t "
            + "WHERE t.entry_id=e.id) DESC, e.id, s.idx LIMIT 1", baseWord)
            .FirstOrDefault();
        return new Lexeme(surface, baseWord, isPhrase, g?[0], tr, g?[1]);
    }

    public WordCard BuildCard(string surface, string headword)
    {
        var blocks = new List<PosBlock>();
        var entries = _db.Rows("SELECT id, pos, ipa, "
            + "(SELECT COUNT(*) FROM translations t WHERE t.entry_id=entries.id) AS n "
            + "FROM entries WHERE word_lc=? ORDER BY n DESC, id", headword);
        foreach (var e in entries)
        {
            if (e[0] is not { } id) continue;
            var bySense = new Dictionary<string, List<string>>();
            var loose = new List<string>();
            foreach (var t in _db.Rows(
                "SELECT sense_id, word FROM translations WHERE entry_id=? AND lang=? ORDER BY id",
                long.Parse(id, CultureInfo.InvariantCulture), TargetLanguage))
            {
                if (t[1] is not { } w) continue;
                if (t[0] is { } sid) { if (!bySense.TryGetValue(sid, out var l)) bySense[sid] = l = []; l.Add(w); }
                else if (!loose.Contains(w)) loose.Add(w);
            }
            var senses = _db.Rows("SELECT id, gloss, example FROM senses WHERE entry_id=? AND form_of IS NULL "
                + "ORDER BY idx LIMIT 6", long.Parse(id, CultureInfo.InvariantCulture))
                .Select(s => new SenseInfo(s[1] ?? "", s[2], s[0] is { } k && bySense.TryGetValue(k, out var tr)
                    ? tr : []))
                .ToList();
            if (senses.Count == 0 && loose.Count == 0) continue;
            blocks.Add(new PosBlock(e[1] ?? "", e[2], senses, loose));
        }
        return new WordCard(surface, headword, blocks);
    }

    public void Dispose() => _db.Dispose();
}
