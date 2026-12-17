import XCTest
@testable import Sokiable

/// A tiny dict.sqlite with the importer's schema, as in windows/Sokiable.Core.Tests/Fixture.cs.
enum Fixture {
    static func tempPath(_ ext: String = "sqlite") -> String {
        NSTemporaryDirectory() + "sokiable-test-\(UUID().uuidString).\(ext)"
    }

    static func buildDictionary() throws -> String {
        let path = tempPath()
        let db = try SQLiteDB(path: path, readOnly: false)
        db.exec(
            """
            CREATE TABLE entries(id INTEGER PRIMARY KEY, word TEXT, word_lc TEXT, pos TEXT, ipa TEXT, is_phrase \
            INTEGER);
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
            """)
        return path
    }
}

final class DictionaryStoreTests: XCTestCase {
    private var path = ""
    private var store: DictionaryStore!

    override func setUpWithError() throws {
        path = try Fixture.buildDictionary()
        store = try DictionaryStore(path: path)
        TargetLanguage.override = "uk"
    }

    override func tearDown() {
        TargetLanguage.override = nil
        TargetLanguage.available = []
        try? FileManager.default.removeItem(atPath: path)
    }

    func testAvailableLanguagesComeFromMeta() {
        XCTAssertEqual(TargetLanguage.available, ["de", "uk"])
    }

    func testInflectedFormResolvesToHeadword() {
        guard case .word(let c) = store.analyze("postponed") else { return XCTFail("expected a word") }
        XCTAssertEqual(c.headword, "postpone")
        XCTAssertEqual(c.mainTranslation, "відклада́ти")
        XCTAssertEqual(c.ipa, "/poʊstˈpoʊn/")
    }

    func testPhrasalVerbSelectionIsOneCard() {
        guard case .word(let c) = store.analyze("gave up") else { return XCTFail("expected a word") }
        XCTAssertEqual(c.headword, "give up")
    }

    func testSentenceFindsThePhrase() {
        guard case .sentence(_, let items) = store.analyze("She gave up smoking.") else {
            return XCTFail("expected a sentence")
        }
        XCTAssertEqual(items.map(\.surface), ["she", "gave up", "smoking"])
        let phrase = items[1]
        XCTAssertTrue(phrase.isPhrase)
        XCTAssertEqual(phrase.base, "give up")
        XCTAssertEqual(phrase.tr, ["кида́ти"])
    }

    func testAbbreviationDoesNotBecomeAlternativeForm() {
        guard case .word(let c) = store.analyze("the") else { return XCTFail("expected a word") }
        XCTAssertEqual(c.headword, "the")
    }

    func testTargetLanguageChangesTranslations() {
        TargetLanguage.override = "de"
        guard case .word(let c) = store.analyze("give up") else { return XCTFail("expected a word") }
        XCTAssertEqual(c.mainTranslation, "aufgeben")
    }

    func testNonEnglishTextIsForeign() {
        for text in ["Доброго ранку, як справи?", "Wir haben das Treffen leider verschoben"] {
            guard case .foreign = store.analyze(text) else { return XCTFail(text) }
        }
    }

    func testPunctuationOnlyIsEmpty() {
        guard case .empty = store.analyze(" ... ") else { return XCTFail("expected empty") }
    }
}

final class UserWordsTests: XCTestCase {
    private var path = ""
    private var words: UserWords!

    override func setUpWithError() throws {
        path = Fixture.tempPath()
        words = try UserWords(path: path)
    }

    override func tearDown() {
        words = nil
        try? FileManager.default.removeItem(atPath: path)
    }

    func testSaveIsIdempotentPerContextAndRemoveDropsTheCard() {
        let sentence = "She gave up smoking."
        words.save(word: "Give up", surface: "gave up", translation: "кидати", context: sentence, app: "t")
        words.save(word: "give up", surface: "gave up", translation: "кидати", context: sentence, app: "t")
        XCTAssertTrue(words.contains("give up"))
        XCTAssertEqual(words.count, 1)
        words.save(word: "give up", surface: "gave up", translation: nil, context: "He gave up.", app: "t")
        XCTAssertEqual(words.count, 1, "two sentences of the same word are one card")
        XCTAssertEqual(words.dueCards().count, 1)

        let state = SRS.State(interval: 1, ease: 2.5, reps: 1, lapses: 0)
        words.record("give up", state, due: Date().addingTimeInterval(86_400))
        XCTAssertEqual(words.dueCount, 0)
        words.remove("give up")
        XCTAssertFalse(words.contains("give up"))
        XCTAssertEqual(words.count, 0)
        XCTAssertTrue(words.dueCards(now: Date().addingTimeInterval(86_400 * 365)).isEmpty)
    }

    func testDatabaseFileIsOwnerOnly() throws {
        let attrs = try FileManager.default.attributesOfItem(atPath: path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }
}
