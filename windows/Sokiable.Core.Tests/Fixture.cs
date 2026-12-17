using Microsoft.Data.Sqlite;

namespace Sokiable.Core.Tests;

/// A tiny dict.sqlite with the importer's schema, enough to exercise lookup rules
/// without the 450 MB real dictionary.
public static class Fixture
{
    public static string BuildDictionary()
    {
        var path = Path.Combine(Path.GetTempPath(), $"sokiable-test-{Guid.NewGuid():N}.sqlite");
        using var c = new SqliteConnection($"Data Source={path}");
        c.Open();
        Exec(c, """
            CREATE TABLE entries(id INTEGER PRIMARY KEY, word TEXT, word_lc TEXT, pos TEXT, ipa TEXT,
              is_phrase INTEGER);
            CREATE TABLE senses(id INTEGER PRIMARY KEY, entry_id INTEGER, idx INTEGER, gloss TEXT, tags TEXT,
              example TEXT, form_of TEXT);
            CREATE TABLE translations(id INTEGER PRIMARY KEY, entry_id INTEGER, sense_id INTEGER, sense_hint TEXT,
              lang TEXT, word TEXT, tags TEXT);
            CREATE TABLE forms(form_lc TEXT, entry_id INTEGER, tags TEXT);
            CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT);
            INSERT INTO meta VALUES('langs','de,uk');

            INSERT INTO entries VALUES(1,'give','give','verb','/ɡɪv/',0);
            INSERT INTO senses VALUES(1,1,0,'To transfer the possession of something to someone else.',NULL,NULL,NULL);
            INSERT INTO translations VALUES(1,1,1,NULL,'uk','дава́ти',NULL);
            INSERT INTO translations VALUES(2,1,1,NULL,'de','geben',NULL);

            INSERT INTO entries VALUES(2,'give up','give up','verb',NULL,1);
            INSERT INTO senses VALUES(2,2,0,'To stop doing something habitual.',NULL,'She gave up smoking.',NULL);
            INSERT INTO translations VALUES(3,2,2,NULL,'uk','кида́ти',NULL);
            INSERT INTO translations VALUES(4,2,2,NULL,'de','aufgeben',NULL);

            INSERT INTO entries VALUES(3,'gave','gave','verb',NULL,0);
            INSERT INTO senses VALUES(3,3,0,'simple past of give','form-of,past',NULL,'give');

            INSERT INTO entries VALUES(4,'she','she','pron',NULL,0);
            INSERT INTO senses VALUES(4,4,0,'The female person previously mentioned.',NULL,NULL,NULL);
            INSERT INTO translations VALUES(5,4,4,NULL,'uk','вона́',NULL);

            INSERT INTO entries VALUES(5,'smoking','smoking','noun',NULL,0);
            INSERT INTO senses VALUES(5,5,0,'The act of smoking tobacco.',NULL,NULL,NULL);
            INSERT INTO translations VALUES(6,5,5,NULL,'uk','палі́ння',NULL);

            INSERT INTO entries VALUES(6,'postpone','postpone','verb','/poʊstˈpoʊn/',0);
            INSERT INTO senses VALUES(6,6,0,'To delay or put off an event.',NULL,NULL,NULL);
            INSERT INTO translations VALUES(7,6,6,NULL,'uk','відклада́ти',NULL);
            INSERT INTO forms VALUES('postponed',6,'past');

            INSERT INTO entries VALUES(7,'the','the','article',NULL,0);
            INSERT INTO senses VALUES(7,7,0,'Definite grammatical article.',NULL,NULL,NULL);
            INSERT INTO entries VALUES(8,'thee','thee','pron',NULL,0);
            INSERT INTO senses VALUES(8,8,0,'Alternative form of the.','alt-of',NULL,'the');
            """);
        return path;
    }

    private static void Exec(SqliteConnection c, string sql)
    {
        using var cmd = c.CreateCommand();
        cmd.CommandText = sql;
        cmd.ExecuteNonQuery();
    }
}
