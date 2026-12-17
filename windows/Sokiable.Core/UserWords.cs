using System.Globalization;
using System.Text;

namespace Sokiable.Core;

/// Saved words and their review state (user.sqlite). Same schema as the macOS app,
/// so the file can move between the two.
public sealed class UserWords : IDisposable
{
    private readonly Db _db;

    public UserWords(string path)
    {
        _db = new Db(path, readOnly: false);
        _db.Run("""
            CREATE TABLE IF NOT EXISTS words(
              id INTEGER PRIMARY KEY,
              word TEXT NOT NULL,
              surface TEXT,
              translation TEXT,
              context TEXT,
              source_app TEXT,
              created_at TEXT DEFAULT (datetime('now')),
              UNIQUE(word, context))
            """);
        _db.Run("""
            CREATE TABLE IF NOT EXISTS reviews(
              word TEXT PRIMARY KEY,
              due REAL NOT NULL,
              interval REAL NOT NULL,
              ease REAL NOT NULL,
              reps INTEGER NOT NULL,
              lapses INTEGER NOT NULL)
            """);
    }

    public bool Contains(string word) => _db.Scalar("SELECT 1 FROM words WHERE word=? LIMIT 1",
        word.ToLowerInvariant()) is not null;

    public void Save(string word, string? surface, string? translation, string? context, string? app) =>
        _db.Run("INSERT OR IGNORE INTO words(word, surface, translation, context, source_app) VALUES(?,?,?,?,?)",
                word.ToLowerInvariant(), surface, translation, context, app);

    public void Remove(string word)
    {
        _db.Run("DELETE FROM words WHERE word=?", word.ToLowerInvariant());
        _db.Run("DELETE FROM reviews WHERE word=?", word.ToLowerInvariant());
    }

    public int Count => int.Parse(_db.Scalar("SELECT COUNT(DISTINCT word) FROM words") ?? "0",
        CultureInfo.InvariantCulture);

    /// Words due now; never-reviewed words are due at once, oldest first.
    public List<ReviewCard> DueCards(DateTimeOffset now, int limit = 100) =>
        _db.Rows("""
            SELECT w.word, MAX(w.surface), MAX(w.translation),
                   (SELECT context FROM words c WHERE c.word = w.word AND c.context IS NOT NULL
                    ORDER BY c.created_at DESC LIMIT 1),
                   r.interval, r.ease, r.reps, r.lapses
            FROM words w LEFT JOIN reviews r ON r.word = w.word
            WHERE r.due IS NULL OR r.due <= ?
            GROUP BY w.word
            ORDER BY r.due IS NOT NULL, COALESCE(r.due, MIN(w.created_at))
            LIMIT ?
            """, now.ToUnixTimeMilliseconds() / 1000.0, limit)
        .Select(r => new ReviewCard(r[0] ?? "", r[1], r[2], r[3], new Srs.State(
            D(r[4]) ?? 0, D(r[5]) ?? 2.5, (int)(D(r[6]) ?? 0), (int)(D(r[7]) ?? 0))))
        .ToList();

    public int DueCount(DateTimeOffset now) => int.Parse(_db.Scalar("""
        SELECT COUNT(DISTINCT w.word) FROM words w LEFT JOIN reviews r ON r.word = w.word
        WHERE r.due IS NULL OR r.due <= ?
        """, now.ToUnixTimeMilliseconds() / 1000.0) ?? "0", CultureInfo.InvariantCulture);

    public void Record(string word, Srs.State s, DateTimeOffset due) =>
        _db.Run("INSERT OR REPLACE INTO reviews(word, due, interval, ease, reps, lapses) VALUES(?,?,?,?,?,?)",
                word, due.ToUnixTimeMilliseconds() / 1000.0, s.Interval, s.Ease, s.Reps, s.Lapses);

    public void ExportCsv(string path)
    {
        // A cell starting with = + - @ would run as a formula in Excel: the text comes from web pages.
        static string Esc(string? s)
        {
            var v = s ?? "";
            if (v.Length > 0 && "=+-@\t\r".Contains(v[0])) v = "'" + v;
            return "\"" + v.Replace("\"", "\"\"") + "\"";
        }
        var sb = new StringBuilder("word,surface,translation,context,source_app,created_at\n");
        foreach (var r in _db.Rows("SELECT word, surface, translation, context, source_app, created_at FROM words "
            + "ORDER BY created_at"))
            sb.Append(string.Join(',', r.Select(Esc))).Append('\n');
        File.WriteAllText(path, sb.ToString(), new UTF8Encoding(true));   // BOM so Excel reads UTF-8
    }

    private static double? D(string? s) =>
        double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out var d) ? d : null;

    public void Dispose() => _db.Dispose();
}
