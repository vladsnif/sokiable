import AVFoundation

/// Reads English aloud with the best installed voice (Premium → Enhanced → default).
/// Better voices: System Settings → Accessibility → Spoken Content → System voice → Manage Voices.
final class Speaker: NSObject {
    static let shared = Speaker()
    private let synth = AVSpeechSynthesizer()

    private var voices: [String: AVSpeechSynthesisVoice] = [:]

    /// Best installed voice for a language code ("en", "pt", "de"…).
    private func voice(for lang: String) -> AVSpeechSynthesisVoice? {
        if let v = voices[lang] { return v }
        let preferredRegion = ["en": "en-US", "pt": "pt-PT", "de": "de-DE", "es": "es-ES", "fr": "fr-FR"][lang] ?? ""
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix(lang + "-") || $0.language == lang
        }
        func rank(_ v: AVSpeechSynthesisVoice) -> (Int, Int) {
            let q: Int
            switch v.quality {
            case .premium: q = 0
            case .enhanced: q = 1
            default: q = 2
            }
            return (q, v.language == preferredRegion ? 0 : 1)
        }
        let v = candidates.min { rank($0) < rank($1) } ?? AVSpeechSynthesisVoice(language: lang)
        voices[lang] = v
        return v
    }

    /// Tap again while it speaks → stop. `slow` for single words you want to hear clearly.
    func speak(_ text: String, language: String = "en", slow: Bool = false) {
        if synth.isSpeaking {
            synth.stopSpeaking(at: .immediate)
            return
        }
        let u = AVSpeechUtterance(string: text)
        u.voice = voice(for: language)
        u.rate = slow ? AVSpeechUtteranceDefaultSpeechRate * 0.7 : AVSpeechUtteranceDefaultSpeechRate * 0.95
        synth.speak(u)
    }
}
