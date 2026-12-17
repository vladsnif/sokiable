using Microsoft.Data.Sqlite;

namespace Sokiable.Core;

/// Small wrapper: every query returns rows of nullable strings, like the macOS app's SQLiteDB.
public sealed class Db : IDisposable
{
    private readonly SqliteConnection _conn;
    private readonly object _lock = new();

    public Db(string path, bool readOnly)
    {
        var mode = readOnly ? SqliteOpenMode.ReadOnly : SqliteOpenMode.ReadWriteCreate;
        _conn = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = path, Mode = mode }.ToString());
        _conn.Open();
    }

    public List<string?[]> Rows(string sql, params object?[] args)
    {
        lock (_lock)
        {
            using var cmd = Command(sql, args);
            using var r = cmd.ExecuteReader();
            var rows = new List<string?[]>();
            while (r.Read())
            {
                var row = new string?[r.FieldCount];
                for (var i = 0; i < r.FieldCount; i++)
                    row[i] = r.IsDBNull(i) ? null : Convert.ToString(r.GetValue(i),
                        System.Globalization.CultureInfo.InvariantCulture);
                rows.Add(row);
            }
            return rows;
        }
    }

    public string? Scalar(string sql, params object?[] args)
    {
        lock (_lock)
        {
            using var cmd = Command(sql, args);
            var v = cmd.ExecuteScalar();
            return v is null or DBNull ? null : Convert.ToString(v, System.Globalization.CultureInfo.InvariantCulture);
        }
    }

    public int Run(string sql, params object?[] args)
    {
        lock (_lock)
        {
            using var cmd = Command(sql, args);
            return cmd.ExecuteNonQuery();
        }
    }

    private SqliteCommand Command(string sql, object?[] args)
    {
        var cmd = _conn.CreateCommand();
        cmd.CommandText = sql;
        // Positional "?" placeholders, as in the Swift code: SQLite numbers them ?1, ?2…
        for (var i = 0; i < args.Length; i++)
            cmd.Parameters.AddWithValue("$" + (i + 1), args[i] ?? DBNull.Value);
        cmd.CommandText = NumberPlaceholders(sql);
        return cmd;
    }

    /// "a=? AND b=?" → "a=$1 AND b=$2" (outside string literals).
    internal static string NumberPlaceholders(string sql)
    {
        var sb = new System.Text.StringBuilder(sql.Length + 8);
        var n = 0;
        var inString = false;
        foreach (var c in sql)
        {
            if (c == '\'') inString = !inString;
            if (c == '?' && !inString) { sb.Append('$').Append(++n); continue; }
            sb.Append(c);
        }
        return sb.ToString();
    }

    public void Dispose() => _conn.Dispose();
}
