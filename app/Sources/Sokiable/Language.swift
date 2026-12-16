import Foundation

/// The language Sokiable translates English into. Codes are Wiktionary's (uk, de, cmn…),
/// the same ones stored in `translations.lang`.
enum TargetLanguage {
    static let key = "targetLanguage"

    /// Languages present in the installed dictionary (written by the importer into `meta.langs`).
    static var available: [String] = []

    /// Set by the `--lang` command-line flag; not saved.
    static var override: String?

    static var current: String {
        get {
            if let override { return override }
            if let saved = UserDefaults.standard.string(forKey: key), available.isEmpty || available.contains(saved) {
                return saved
            }
            return systemDefault
        }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// The first non-English language in the user's macOS language list that the dictionary has.
    private static var systemDefault: String {
        for id in Locale.preferredLanguages {
            let code = wiktionaryCode(Locale.Language(identifier: id))
            if code != "en", available.isEmpty || available.contains(code) { return code }
        }
        return available.contains("uk") || available.isEmpty ? "uk" : available[0]
    }

    /// Wiktionary code → identifier Apple Translation / speech understand.
    static func appleCode(_ code: String) -> String {
        switch code {
        case "cmn": return "zh-Hans"
        default: return code
        }
    }

    static func wiktionaryCode(_ lang: Locale.Language) -> String {
        let base = lang.languageCode?.identifier ?? "en"
        return base == "zh" ? "cmn" : base
    }

    /// Name of a language in the interface language ("de" → "німецька").
    static func name(_ code: String) -> String {
        Lang.name(appleCode(code))
    }
}
