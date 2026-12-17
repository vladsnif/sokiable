import Foundation
import NaturalLanguage

// MARK: - Models

struct SenseInfo: Identifiable, Hashable {
    let id = UUID()
    let gloss: String
    let example: String?
    let tr: [String]  // translations into the chosen language
}

struct PosBlock: Identifiable, Hashable {
    let id = UUID()
    let pos: String
    let ipa: String?
    let senses: [SenseInfo]
    let otherTr: [String]  // translations not tied to a specific sense
}

struct WordCard: Hashable {
    let surface: String  // what was selected ("gave up")
    let headword: String  // dictionary form ("give up")
    let blocks: [PosBlock]

    var ipa: String? { blocks.compactMap(\.ipa).first }
    var mainTranslation: String {
        let all = blocks.flatMap { $0.senses.flatMap(\.tr) + $0.otherTr }
        return Array(NSOrderedSet(array: all).array as! [String]).prefix(3).joined(separator: ", ")
    }
}

struct Lexeme: Identifiable, Hashable {
    let id = UUID()
    let surface: String
    let base: String?
    let isPhrase: Bool
    let pos: String?
    let tr: [String]
    let gloss: String?
}

enum LookupResult {
    case word(WordCard)
    case sentence(String, [Lexeme])
    case foreign(String, String)  // text, language code ("pt", "de"…): translation only, no breakdown
    case empty(String)
}

// MARK: - Store

/// Where dict.sqlite is: the user's own copy first, then the one bundled with the app.
enum DictionaryLocation {
    static let fileName = "dict.sqlite"

    /// The first existing file; if none exists, the user folder path (for the error message).
    static func resolve(
        userFolder: URL, bundledFolder: URL?, exists: (String) -> Bool = FileManager.default.fileExists(atPath:)
    ) -> URL {
        let user = userFolder.appendingPathComponent(fileName)
        if exists(user.path) { return user }
        if let bundled = bundledFolder?.appendingPathComponent(fileName), exists(bundled.path) { return bundled }
        return user
    }
}

/// Offline English → `TargetLanguage.current` lookup over dict.sqlite (built by importer/build_dict.py).
/// Same rules as importer/lookup.py, with NLTagger lemmas as an extra candidate.
final class DictionaryStore {
    static let maxPhrase = 4
    static let inflectionTags = [
        "past", "plural", "participle", "present", "third-person",
        "comparative", "superlative", "gerund",
    ]
    private let db: SQLiteDB
    private let queue = DispatchQueue(label: "sokiable.dict")

    init(path: String) throws {
        db = try SQLiteDB(path: path, readOnly: true)
        TargetLanguage.available = (db.scalar("SELECT value FROM meta WHERE key='langs'") ?? "")
            .split(separator: ",").map(String.init)
    }

    func lookup(_ text: String, completion: @escaping (LookupResult) -> Void) {
        queue.async {
            let r = self.analyze(text)
            DispatchQueue.main.async { completion(r) }
        }
    }

    /// The dictionary card for a saved word, for the back of a review card.
    func card(for headword: String, completion: @escaping (WordCard) -> Void) {
        queue.async {
            let c = self.wordCard(surface: headword, headword: headword)
            DispatchQueue.main.async { completion(c) }
        }
    }

    // MARK: Analysis

    private struct Token { let surface: String; let nlLemma: String? }

    private func tokenize(_ text: String) -> [Token] {
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = text
        var out: [Token] = []
        tagger.enumerateTags(
            in: text.startIndex..<text.endIndex, unit: .word, scheme: .lemma,
            options: [.omitWhitespace, .omitPunctuation, .omitOther]
        ) { tag, range in
            let s = text[range].lowercased().replacingOccurrences(of: "’", with: "'")
            if s.rangeOfCharacter(from: .letters) != nil {
                out.append(Token(surface: s, nlLemma: tag?.rawValue.lowercased()))
            }
            return true
        }
        return out
    }

    func analyze(_ raw: String) -> LookupResult {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let toks = tokenize(text)
        guard !toks.isEmpty else { return .empty(text) }
        if let lang = foreignLanguage(text, toks) { return .foreign(text, lang) }

        if toks.count == 1, let base = pickBase(toks[0]) {
            return .word(wordCard(surface: toks[0].surface, headword: base))
        }
        // A short selection that is itself an idiom / phrasal verb → full card.
        if toks.count <= Self.maxPhrase + 1, let p = phraseMatch(toks, at: 0), p.length == toks.count {
            return .word(wordCard(surface: text.lowercased(), headword: p.headword))
        }

        var items: [Lexeme] = []
        var i = 0
        while i < toks.count {
            if let p = phraseMatch(toks, at: i) {
                let surface = toks[i..<i + p.length].map(\.surface).joined(separator: " ")
                items.append(lexeme(surface: surface, base: p.headword, isPhrase: true))
                i += p.length
            } else {
                items.append(lexeme(surface: toks[i].surface, base: pickBase(toks[i]), isPhrase: false))
                i += 1
            }
        }
        return .sentence(text, items)
    }

    /// nil = treat as English. Short selections trust the English dictionary first
    /// (the recognizer is unreliable on 1–3 words: "gave up" must stay English).
    private func foreignLanguage(_ text: String, _ toks: [Token]) -> String? {
        // 1. The whole selection is an English headword: "déjà vu", "per se", "kindergarten".
        if toks.count <= Self.maxPhrase, hasEntry(toks.map(\.surface).joined(separator: " ")) { return nil }

        let r = NLLanguageRecognizer()
        r.processString(text)
        guard let top = r.dominantLanguage, top != .english, top != .undetermined else { return nil }
        let p = r.languageHypotheses(withMaximum: 3)[top] ?? 0
        // 2. Very confident it's another language: "Guten Morgen" (de 0.97), even if the
        //    single words happen to be English entries too ("morgen" is an English unit of land).
        if p >= 0.9 { return top.rawValue }
        // 3. A few words that all exist in English: trust the dictionary ("gave up" stays English).
        if toks.count <= 3, toks.allSatisfy({ hasEntry($0.surface) || candidateLemmas($0).contains(where: hasEntry) }) {
            return nil
        }
        return p >= 0.5 ? top.rawValue : nil
    }

    private func phraseMatch(_ toks: [Token], at i: Int) -> (length: Int, headword: String)? {
        let maxN = min(Self.maxPhrase, toks.count - i)
        guard maxN >= 2 else { return nil }
        for n in stride(from: maxN, through: 2, by: -1) {
            let rest = toks[(i + 1)..<(i + n)].map(\.surface)
            for head in candidateLemmas(toks[i]) + [toks[i].surface] {
                let cand = ([head] + rest).joined(separator: " ")
                if hasEntry(cand) { return (n, resolve(cand)) }
            }
        }
        return nil
    }

    /// Lemmas reached by genuine inflection (past, plural, -ing…) — never abbreviations or
    /// spelling variants, so "the" doesn't become "thee".
    private func candidateLemmas(_ t: Token) -> [String] {
        var out: [String] = []
        func add(_ s: String?) { if let s, s != t.surface, !out.contains(s) { out.append(s) } }
        if let l = t.nlLemma, hasEntry(l) { add(l) }
        for r in db.rows(
            """
            SELECT DISTINCT s.form_of, s.tags FROM senses s JOIN entries e ON e.id=s.entry_id WHERE e.word_lc=? AND \
            s.form_of IS NOT NULL
            """,
            [t.surface])
        {
            if let fo = r[0], let tags = r[1], Self.inflectionTags.contains(where: tags.contains) {
                add(fo.lowercased())
            }
        }
        for r in db.rows(
            """
            SELECT DISTINCT e.word_lc, f.tags FROM forms f JOIN entries e ON e.id=f.entry_id WHERE f.form_lc=? AND \
            f.tags IS NOT NULL AND f.tags NOT LIKE 'form_of:%'
            """,
            [t.surface])
        {
            if let tags = r[1], Self.inflectionTags.contains(where: tags.contains) { add(r[0]) }
        }
        return out
    }

    private func pickBase(_ t: Token) -> String? {
        let w = t.surface
        if hasTranslation(w) { return w }
        let lemmas = candidateLemmas(t)
        if let l = lemmas.first(where: hasTranslation) { return l }
        if isRealWord(w) { return w }
        if let l = lemmas.first(where: hasEntry) { return l }
        let r = resolve(w)
        if r != w, hasTranslation(r) || isRealWord(r) { return r }
        return hasEntry(w) ? w : nil
    }

    /// Follow "form of / spelling of" links to a real headword ("gave up" → "give up").
    private func resolve(_ word: String) -> String {
        var w = word
        var seen: Set<String> = [w]
        while !isRealWord(w),
            let next = db.scalar(
                """
                SELECT s.form_of FROM senses s JOIN entries e ON e.id=s.entry_id WHERE e.word_lc=? AND s.form_of IS \
                NOT NULL LIMIT 1
                """,
                [w])?.lowercased(),
            !seen.contains(next)
        {
            w = next
            seen.insert(w)
        }
        return w
    }

    // MARK: Queries

    private func hasEntry(_ w: String) -> Bool {
        db.scalar("SELECT 1 FROM entries WHERE word_lc=? LIMIT 1", [w]) != nil
    }

    private func isRealWord(_ w: String) -> Bool {
        db.scalar(
            "SELECT 1 FROM senses s JOIN entries e ON e.id=s.entry_id WHERE e.word_lc=? AND s.form_of IS NULL LIMIT 1",
            [w]) != nil
    }

    private func hasTranslation(_ w: String) -> Bool {
        db.scalar(
            "SELECT 1 FROM translations t JOIN entries e ON e.id=t.entry_id WHERE e.word_lc=? AND t.lang=? LIMIT 1",
            [w, TargetLanguage.current]) != nil
    }

    private func lexeme(surface: String, base: String?, isPhrase: Bool) -> Lexeme {
        guard let base else {
            return Lexeme(surface: surface, base: nil, isPhrase: isPhrase, pos: nil, tr: [], gloss: nil)
        }
        let tr = db.rows(
            """
            SELECT t.word FROM translations t JOIN entries e ON e.id=t.entry_id WHERE e.word_lc=? AND t.lang=? GROUP \
            BY t.word ORDER BY MIN(t.id) LIMIT 4
            """,
            [base, TargetLanguage.current]
        ).compactMap { $0[0] }
        let g = db.rows(
            """
            SELECT e.pos, s.gloss FROM senses s JOIN entries e ON e.id=s.entry_id WHERE e.word_lc=? AND s.form_of IS \
            NULL ORDER BY (SELECT COUNT(*) FROM translations t WHERE t.entry_id=e.id) DESC, e.id, s.idx LIMIT 1
            """,
            [base]
        ).first
        return Lexeme(surface: surface, base: base, isPhrase: isPhrase, pos: g?[0], tr: tr, gloss: g?[1])
    }

    func wordCard(surface: String, headword: String) -> WordCard {
        var blocks: [PosBlock] = []
        let entries = db.rows(
            """
            SELECT id, pos, ipa, (SELECT COUNT(*) FROM translations t WHERE t.entry_id=entries.id) AS n FROM entries \
            WHERE word_lc=? ORDER BY n DESC, id
            """,
            [headword])
        for e in entries {
            guard let id = e[0].flatMap(Int.init) else { continue }
            var bySense: [String: [String]] = [:]
            var loose: [String] = []
            for t in db.rows(
                "SELECT sense_id, word FROM translations WHERE entry_id=? AND lang=? ORDER BY id",
                [id, TargetLanguage.current])
            {
                guard let w = t[1] else { continue }
                if let sid = t[0] { bySense[sid, default: []].append(w) } else if !loose.contains(w) { loose.append(w) }
            }
            let senses = db.rows(
                "SELECT id, gloss, example FROM senses WHERE entry_id=? AND form_of IS NULL ORDER BY idx LIMIT 6", [id]
            ).map {
                SenseInfo(gloss: $0[1] ?? "", example: $0[2], tr: bySense[$0[0] ?? ""] ?? [])
            }
            if senses.isEmpty && loose.isEmpty { continue }
            blocks.append(PosBlock(pos: e[1] ?? "", ipa: e[2], senses: senses, otherTr: loose))
        }
        return WordCard(surface: surface, headword: headword, blocks: blocks)
    }
}
