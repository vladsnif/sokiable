import AppKit
import SwiftUI
import Translation

// MARK: - View model

final class LookupModel: ObservableObject {
    @Published var result: LookupResult?
    @Published var note: String?  // "Recognized from an image", errors…
    @Published var machineTranslation: String?
    @Published var translating = false
    @Published var translationConfig: TranslationSession.Configuration?
    @Published var explanation: String?
    @Published var explaining = false
    @Published var saved: Set<String> = []
    @Published var explainingAgent: Agent = .current

    var sourceApp: String?
    var textToTranslate: String?
    var words: UserWords?
    var onClose: () -> Void = {}

    var selectedText: String {
        switch result {
        case .word(let c): return c.surface
        case .sentence(let s, _): return s
        case .foreign(let s, _): return s
        case .empty(let s): return s
        case nil: return ""
        }
    }

    func show(_ r: LookupResult, note: String? = nil) {
        result = r
        self.note = note
        explanation = nil
        explaining = false
        machineTranslation = nil
        saved = []
        switch r {
        case .sentence(let s, let items):
            requestTranslation(s)
            saved = Set(items.compactMap(\.base).filter { words?.contains($0) == true })
        case .word(let c):
            if c.mainTranslation.isEmpty { requestTranslation(c.surface) }
            if words?.contains(c.headword) == true { saved = [c.headword] }
        case .foreign(let s, let lang):
            requestTranslation(s, from: lang)
        case .empty: break
        }
    }

    /// Into the chosen language; text already in that language goes into English instead.
    private func requestTranslation(_ text: String, from lang: String = "en") {
        textToTranslate = text
        translating = true
        let target = Self.translationTarget(from: lang)
        var config = TranslationSession.Configuration(
            source: Locale.Language(identifier: lang),
            target: Locale.Language(identifier: target))
        if let old = translationConfig, old.source == config.source, old.target == config.target {
            config = old
            config.invalidate()  // same languages, new text → run the task again
        }
        translationConfig = config
    }

    static func translationTarget(from lang: String) -> String {
        let target = TargetLanguage.appleCode(TargetLanguage.current)
        let same = Locale.Language(identifier: lang).languageCode == Locale.Language(identifier: target).languageCode
        return same ? "en" : target
    }

    func toggleSave(word: String, surface: String?, translation: String?) {
        let key = word.lowercased()
        if saved.contains(key) {
            words?.remove(key)
            saved.remove(key)
        } else {
            words?.save(word: key, surface: surface, translation: translation, context: selectedText, app: sourceApp)
            saved.insert(key)
        }
    }

    /// ⌘R: headword slowly, or the whole sentence.
    func speakMain() {
        switch result {
        case .word(let c): Speaker.shared.speak(c.headword, slow: true)
        case .sentence(let s, _), .empty(let s): Speaker.shared.speak(s)
        case .foreign(let s, let lang): Speaker.shared.speak(s, language: lang)
        case nil: break
        }
    }

    func explain() {
        guard !explaining else { return }
        let request: String
        switch result {
        case .word(let c):
            request =
                c.surface == c.headword
                ? "Word/phrase: “\(c.headword)”"
                : "Word/phrase: “\(c.headword)” (in the text: “\(c.surface)”)"
        case .sentence(let s, _): request = "Sentence: “\(s)”"
        case .foreign(let s, let lang): request = "Text in \(Lang.name(lang)): “\(s)”"
        case .empty(let s): request = "Text: “\(s)”"
        case nil: return
        }
        explaining = true
        explanation = nil
        explainingAgent = Agent.current
        Explainer.explain(request, agent: explainingAgent) { [weak self] r in
            self?.explaining = false
            switch r {
            case .success(let t): self?.explanation = t
            case .failure(let e): self?.explanation = "⚠️ \(e.localizedDescription)"
            }
        }
    }
}

// MARK: - Views

private struct SnapshotKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Dev-only: render without ScrollView/Buttons so ImageRenderer can draw everything.
    var isSnapshot: Bool {
        get { self[SnapshotKey.self] }
        set { self[SnapshotKey.self] = newValue }
    }
}

struct LookupView: View {
    @ObservedObject var model: LookupModel
    @Environment(\.isSnapshot) private var isSnapshot

    @ViewBuilder private func scrolling<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        if isSnapshot {
            c()
        } else {
            // Trailing gutter: the overlay scroller sits there instead of on top of the "+" buttons.
            ScrollView { c().padding(.trailing, 14) }
                .padding(.trailing, -14)
                .frame(maxHeight: 460).fixedSize(horizontal: false, vertical: true)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let note = model.note {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            if case .word(let card) = model.result {
                WordHeader(card: card, model: model)  // pinned: stays clickable while the senses scroll
            }
            scrolling {
                VStack(alignment: .leading, spacing: 10) {
                    switch model.result {
                    case .word(let card): WordCardView(card: card, model: model)
                    case .sentence(let text, let items): SentenceView(text: text, items: items, model: model)
                    case .foreign(let text, let lang): ForeignView(text: text, lang: lang, model: model)
                    case .empty(let s):
                        Text(s.isEmpty ? "Nothing is selected." : "No English words found in “\(s.prefix(80))”.")
                            .foregroundStyle(.secondary)
                    case nil: ProgressView()
                    }
                    ExplanationView(model: model)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()
            HStack {
                if isSnapshot {
                    Label("Explain · \(Agent.current.shortTitle)", systemImage: "sparkles").padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                } else {
                    Button {
                        model.explain()
                    } label: {
                        Label(
                            model.explaining
                                ? "\(model.explainingAgent.shortTitle) is thinking…"
                                : "Explain · \(Agent.current.shortTitle)",
                            systemImage: "sparkles")
                    }
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(model.explaining)
                }
                Spacer()
                Text("⌘R speak · ⌘E explain · ⌘D save").font(.caption2).foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(14)
        .frame(width: 440)
        .translationTask(model.translationConfig) { session in
            guard let text = model.textToTranslate else { return }
            do {
                let r = try await session.translate(text)
                await MainActor.run {
                    model.machineTranslation = r.targetText; model.translating = false
                }
            } catch {
                await MainActor.run {
                    model.machineTranslation = "⚠️ Translation unavailable: \(error.localizedDescription)"
                    model.translating = false
                }
            }
        }
        .background(
            ZStack {
                Button("", action: model.onClose).keyboardShortcut(.cancelAction)
                Button("", action: model.speakMain).keyboardShortcut("r", modifiers: .command)
            }.opacity(0)
        )
    }
}

struct SaveButton: View {
    let word: String
    let surface: String?
    let translation: String?
    @ObservedObject var model: LookupModel
    var shortcut = false
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        let isSaved = model.saved.contains(word.lowercased())
        if isSnapshot {
            Image(systemName: isSaved ? "checkmark.circle.fill" : "plus.circle").foregroundStyle(Color.accentColor)
        } else {
            button(isSaved)
        }
    }

    @ViewBuilder private func button(_ isSaved: Bool) -> some View {
        let b = Button {
            model.toggleSave(word: word, surface: surface, translation: translation)
        } label: {
            Image(systemName: isSaved ? "checkmark.circle.fill" : "plus.circle")
                .foregroundStyle(isSaved ? Color.green : Color.accentColor)
        }
        .buttonStyle(.borderless)
        .help(isSaved ? "Remove from my words" : "Add to my words")
        if shortcut { b.keyboardShortcut("d", modifiers: .command) } else { b }
    }
}

enum Lang {
    /// "pt" → "Portuguese"
    static func name(_ code: String) -> String {
        Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code
    }
}

struct ForeignView: View {
    let text: String
    let lang: String
    @ObservedObject var model: LookupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(Lang.name(lang)) → \(Lang.name(LookupModel.translationTarget(from: lang)))")
                .font(.caption.bold()).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 6) {
                Text(text).font(.callout).foregroundStyle(.secondary).lineLimit(6).textSelection(.enabled)
                Spacer(minLength: 0)
                SpeakButton(text: text, language: lang)
            }
            MachineTranslationView(model: model)
            Text("Word breakdown and dictionary are available for English text only.")
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }
}

struct SpeakButton: View {
    let text: String
    var language = "en"
    var slow = false
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        if isSnapshot {
            Image(systemName: "speaker.wave.2").foregroundStyle(.secondary)
        } else {
            Button {
                Speaker.shared.speak(text, language: language, slow: slow)
            } label: {
                Image(systemName: "speaker.wave.2")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Speak")
        }
    }
}

struct WordHeader: View {
    let card: WordCard
    @ObservedObject var model: LookupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(card.headword).font(.title2.bold())
                if let ipa = card.ipa { Text(ipa).foregroundStyle(.secondary) }
                SpeakButton(text: card.headword, slow: true)
                Spacer()
                SaveButton(
                    word: card.headword, surface: card.surface,
                    translation: card.mainTranslation.isEmpty ? model.machineTranslation : card.mainTranslation,
                    model: model, shortcut: true
                )
                .font(.title3)
            }
            if card.surface != card.headword {
                Text("in the text: \(card.surface)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct WordCardView: View {
    let card: WordCard
    @ObservedObject var model: LookupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if card.mainTranslation.isEmpty {
                MachineTranslationView(model: model)
            }
            ForEach(card.blocks) { block in
                VStack(alignment: .leading, spacing: 4) {
                    Text(block.pos.uppercased()).font(.caption.bold()).foregroundStyle(.secondary)
                    ForEach(Array(block.senses.enumerated()), id: \.element.id) { i, s in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(i + 1).").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                if !s.tr.isEmpty {
                                    Text(s.tr.joined(separator: ", ")).font(.body.weight(.semibold))
                                }
                                Text(s.gloss).font(.callout).foregroundStyle(s.tr.isEmpty ? .primary : .secondary)
                                if let ex = s.example { Text(ex).font(.caption).italic().foregroundStyle(.secondary) }
                            }
                        }
                        .padding(.bottom, 2)
                    }
                    if !block.otherTr.isEmpty {
                        Text(block.otherTr.joined(separator: ", ")).font(.body.weight(.semibold))
                    }
                }
            }
        }
    }
}

struct MachineTranslationView: View {
    @ObservedObject var model: LookupModel
    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "character.bubble").foregroundStyle(.secondary)
            if model.translating && model.machineTranslation == nil {
                ProgressView().controlSize(.small)
            } else {
                Text(model.machineTranslation ?? "").textSelection(.enabled)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct SentenceView: View {
    let text: String
    let items: [Lexeme]
    @ObservedObject var model: LookupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 6) {
                Text(text).font(.callout).foregroundStyle(.secondary).lineLimit(4).textSelection(.enabled)
                Spacer(minLength: 0)
                SpeakButton(text: text)
            }
            MachineTranslationView(model: model)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(items) { lx in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: lx.isPhrase ? "star.fill" : "circle.fill")
                            .font(.system(size: lx.isPhrase ? 9 : 4))
                            .foregroundStyle(lx.isPhrase ? Color.orange : Color.secondary)
                            .frame(width: 10)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 4) {
                                Text(lx.surface).fontWeight(lx.isPhrase ? .semibold : .regular)
                                    .onTapGesture { Speaker.shared.speak(lx.surface, slow: true) }
                                    .help("Click to speak")
                                if let b = lx.base, b != lx.surface { Text("→ \(b)").foregroundStyle(.secondary) }
                                if let p = lx.pos { Text(p).font(.caption2).foregroundStyle(.tertiary) }
                            }
                            if !lx.tr.isEmpty {
                                Text(lx.tr.joined(separator: ", ")).font(.callout.weight(.medium))
                            } else if let g = lx.gloss {
                                Text(g).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            } else if lx.base == nil {
                                Text("not in the dictionary").font(.caption).foregroundStyle(.tertiary)
                            }
                        }
                        Spacer(minLength: 4)
                        if let b = lx.base {
                            SaveButton(word: b, surface: lx.surface, translation: lx.tr.first, model: model)
                        }
                    }
                }
            }
        }
    }
}

struct ExplanationView: View {
    @ObservedObject var model: LookupModel

    /// Inline markdown without clickable links: the answer is shaped by text from any web page,
    /// so a link in it could point anywhere and carry anything in its URL.
    static func render(_ markdown: String) -> AttributedString {
        guard
            var attr = try? AttributedString(
                markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        else { return AttributedString(markdown) }
        for run in attr.runs where run.link != nil { attr[run.range].link = nil }
        return attr
    }
    var body: some View {
        if model.explaining {
            HStack {
                ProgressView().controlSize(.small);
                Text("\(model.explainingAgent.shortTitle) is explaining…").foregroundStyle(.secondary)
            }
        } else if let e = model.explanation {
            let attr = Self.render(e)
            Text(attr)
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

// MARK: - Floating panel near the cursor (does not steal focus from the app you read in)

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
}

final class PanelController {
    let model = LookupModel()
    private let panel: KeyPanel
    private var outsideClick: Any?

    init(words: UserWords?) {
        panel = KeyPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 200),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView, .closable],
            backing: .buffered, defer: true)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        [.closeButton, .miniaturizeButton, .zoomButton].forEach { panel.standardWindowButton($0)?.isHidden = true }
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        model.words = words
        model.onClose = { [weak self] in self?.close() }
        let host = NSHostingController(rootView: LookupView(model: model))
        host.sizingOptions = [.preferredContentSize]
        panel.contentViewController = host
        // SwiftUI resizes the panel after it is shown (translation arrives, long OCR text…).
        // Keep the panel on screen whenever that happens.
        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) {
            [weak self] _ in
            self?.keepOnScreen()
        }
    }

    func present(_ result: LookupResult, note: String? = nil, sourceApp: String?) {
        model.sourceApp = sourceApp
        model.show(result, note: note)
        let wasVisible = panel.isVisible
        panel.layoutIfNeeded()
        if !wasVisible { positionNearMouse() }
        panel.orderFrontRegardless()
        keepOnScreen()
        panel.makeKey()
        installOutsideClickMonitor()
        sokiableLog.notice(
            """
            panel: shown=\(self.panel.isVisible, privacy: .public) \
            frame=\(NSStringFromRect(self.panel.frame), privacy: .public)
            """
        )
    }

    func close() {
        panel.orderOut(nil)
        if let m = outsideClick { NSEvent.removeMonitor(m); outsideClick = nil }
    }

    private func positionNearMouse() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main!
        let vf = screen.visibleFrame
        let size = panel.frame.size
        var origin = NSPoint(x: mouse.x + 12, y: mouse.y - size.height - 16)
        if origin.y < vf.minY { origin.y = mouse.y + 24 }
        origin.x = min(max(origin.x, vf.minX + 8), vf.maxX - size.width - 8)
        origin.y = min(max(origin.y, vf.minY + 8), vf.maxY - size.height - 8)
        panel.setFrameOrigin(origin)
    }

    private func keepOnScreen() {
        guard panel.isVisible else { return }
        let f = panel.frame
        let screen = NSScreen.screens.first { $0.frame.intersects(f) } ?? NSScreen.main!
        let vf = screen.visibleFrame
        var o = f.origin
        o.x = min(max(o.x, vf.minX + 8), vf.maxX - f.width - 8)
        o.y = min(max(o.y, vf.minY + 8), vf.maxY - f.height - 8)
        if o != f.origin { panel.setFrameOrigin(o) }
    }

    private func installOutsideClickMonitor() {
        guard outsideClick == nil else { return }
        // Global monitors only see clicks in *other* apps — exactly "clicked away".
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.close()
        }
    }
}
