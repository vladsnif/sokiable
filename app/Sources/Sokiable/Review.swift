import AppKit
import SwiftUI

// MARK: - Scheduling (a simplified SM-2, like most flashcard apps)

enum SRS {
    struct State {
        var interval: Double  // days until the next review; 0 = new or just forgotten
        var ease: Double  // how fast intervals grow
        var reps: Int  // successful reviews in a row
        var lapses: Int  // times forgotten
    }

    enum Grade: Int, CaseIterable {
        case again = 1, hard, good, easy
        var title: String { ["Again", "Hard", "Good", "Easy"][rawValue - 1] }
    }

    /// Next state and when the card comes back.
    static func next(_ s: State, _ g: Grade, now: Date = Date()) -> (State, Date) {
        var n = s
        switch g {
        case .again:
            n.reps = 0
            n.lapses += 1
            n.interval = 0
            n.ease = max(1.3, s.ease - 0.2)
            return (n, now.addingTimeInterval(60))  // see it again in this session
        case .hard:
            n.interval = s.reps == 0 ? 1 : max(1, s.interval * 1.2)
            n.ease = max(1.3, s.ease - 0.15)
        case .good:
            n.interval = goodInterval(s)
        case .easy:
            n.interval = s.reps == 0 ? 4 : max(goodInterval(s) + 1, (s.interval * s.ease * 1.3).rounded())
            n.ease = s.ease + 0.15
        }
        n.reps += 1
        return (n, now.addingTimeInterval(n.interval * 86_400))
    }

    private static func goodInterval(_ s: State) -> Double {
        s.reps == 0 ? 1 : s.reps == 1 ? 3 : (s.interval * s.ease).rounded()
    }

    /// "1m", "1d", "3d", "2mo" — shown under the grade buttons.
    static func label(_ s: State, _ g: Grade) -> String {
        let (n, _) = next(s, g)
        if g == .again { return "1m" }
        let d = n.interval
        if d < 30 { return "\(Int(d))d" }
        if d < 365 { return "\(Int((d / 30).rounded()))mo" }
        return String(format: "%.1fy", d / 365)
    }
}

struct ReviewCard: Identifiable {
    var id: String { word }
    let word: String
    let surface: String?
    let translation: String?  // what was shown when the word was saved
    let context: String?  // the sentence it came from
    var state: SRS.State
}

// MARK: - Session

final class ReviewModel: ObservableObject {
    @Published var queue: [ReviewCard] = []
    @Published var revealed = false
    @Published var dictCard: WordCard?
    @Published var reviewedToday = 0
    var onClose: () -> Void = {}

    private let words: UserWords
    private let store: DictionaryStore?

    init(words: UserWords, store: DictionaryStore?) {
        self.words = words
        self.store = store
    }

    var current: ReviewCard? { queue.first }

    func start() {
        queue = words.dueCards()
        reviewedToday = 0
        prepare()
    }

    func reveal() {
        guard current != nil else { return }
        revealed = true
    }

    func grade(_ g: SRS.Grade) {
        guard revealed, var card = current else { return }
        let (state, due) = SRS.next(card.state, g)
        words.record(card.word, state, due: due)
        queue.removeFirst()
        reviewedToday += 1
        if g == .again {  // back at the end of this session
            card.state = state
            queue.append(card)
        }
        prepare()
    }

    private func prepare() {
        revealed = false
        dictCard = nil
        guard let c = current else { return }
        store?.card(for: c.word) { [weak self] card in
            guard self?.current?.word == c.word else { return }
            self?.dictCard = card
        }
    }
}

// MARK: - Views

struct ReviewView: View {
    @ObservedObject var model: ReviewModel

    var body: some View {
        VStack(spacing: 0) {
            if let card = model.current {
                HStack {
                    Text("\(model.queue.count) left").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if card.state.reps == 0 && card.state.lapses == 0 {
                        Text("NEW").font(.caption2.bold()).foregroundStyle(.blue)
                    }
                }
                .padding(.bottom, 12)
                front(card)
                Divider().padding(.vertical, 16).opacity(model.revealed ? 1 : 0)
                if model.revealed { back(card) } else { Spacer(minLength: 0) }
                Spacer(minLength: 16)
                controls(card)
            } else {
                done
            }
        }
        .padding(24)
        .frame(width: 460, height: 520)
        .background(keys)
    }

    private func front(_ card: ReviewCard) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(card.word).font(.system(size: 30, weight: .bold))
                SpeakButton(text: card.word, slow: true)
            }
            if let ctx = card.context {
                Text(highlight(ctx, card.surface ?? card.word))
                    .font(.callout).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).lineLimit(4)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func back(_ card: ReviewCard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let ipa = model.dictCard?.ipa {
                Text(ipa).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
            let main = model.dictCard?.mainTranslation ?? ""
            Text(main.isEmpty ? (card.translation ?? "—") : main)
                .font(.title3.weight(.semibold)).frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
            if let block = model.dictCard?.blocks.first {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(block.pos.uppercased()).font(.caption.bold()).foregroundStyle(.secondary)
                        ForEach(Array(block.senses.prefix(3).enumerated()), id: \.offset) { i, s in
                            VStack(alignment: .leading, spacing: 1) {
                                if !s.tr.isEmpty { Text(s.tr.joined(separator: ", ")).font(.callout.weight(.medium)) }
                                Text("\(i + 1). \(s.gloss)").font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 170)
            }
        }
    }

    @ViewBuilder private func controls(_ card: ReviewCard) -> some View {
        if model.revealed {
            HStack(spacing: 8) {
                ForEach(SRS.Grade.allCases, id: \.rawValue) { g in
                    Button {
                        model.grade(g)
                    } label: {
                        VStack(spacing: 2) {
                            Text(g.title).font(.callout.weight(.medium))
                            Text(SRS.label(card.state, g)).font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .tint(g == .again ? .red : g == .good ? .accentColor : nil)
                }
            }
            Text("1 again · 2 hard · 3 good · 4 easy").font(.caption2).foregroundStyle(.tertiary).padding(.top, 6)
        } else {
            Button {
                model.reveal()
            } label: {
                Text("Show Answer").frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            Text("Space to show the answer").font(.caption2).foregroundStyle(.tertiary).padding(.top, 6)
        }
    }

    private var done: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "checkmark.circle").font(.system(size: 44)).foregroundStyle(.green)
            Text(model.reviewedToday == 0 ? "Nothing to review" : "All done for now").font(.title2.bold())
            Text(
                model.reviewedToday == 0
                    ? "Save words from the panel with ⌘D, and they will show up here."
                    : "Reviewed \(model.reviewedToday) cards. Come back when more are due."
            )
            .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Spacer()
            Button("Close") { model.onClose() }.keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: .infinity)
    }

    /// Hidden buttons give the window its keyboard shortcuts.
    private var keys: some View {
        ZStack {
            Button("") { model.reveal() }.keyboardShortcut(.space, modifiers: [])
            ForEach(SRS.Grade.allCases, id: \.rawValue) { g in
                Button("") { model.grade(g) }.keyboardShortcut(KeyEquivalent(Character("\(g.rawValue)")), modifiers: [])
            }
            Button("") { model.onClose() }.keyboardShortcut(.cancelAction)
        }
        .opacity(0)
    }

    private func highlight(_ text: String, _ word: String) -> AttributedString {
        var a = AttributedString(text)
        if let r = a.range(of: word, options: .caseInsensitive) {
            a[r].font = .callout.bold()
            a[r].foregroundColor = .primary
        }
        return a
    }
}

// MARK: - Window

/// A floating panel on the current Space, over whatever you are doing. It takes the keyboard
/// (Space, 1–4, Esc) without activating Sokiable, so nothing jumps to another window or desktop.
final class ReviewWindowController {
    private var panel: KeyPanel?
    private let model: ReviewModel

    init(words: UserWords, store: DictionaryStore?) {
        model = ReviewModel(words: words, store: store)
        model.onClose = { [weak self] in self?.panel?.close() }
    }

    func show() {
        model.start()
        if panel == nil {
            let p = KeyPanel(
                contentRect: NSRect(x: 0, y: 0, width: 460, height: 520),
                styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView, .closable],
                backing: .buffered, defer: true)
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            [.miniaturizeButton, .zoomButton].forEach { p.standardWindowButton($0)?.isHidden = true }
            p.isMovableByWindowBackground = true
            p.isFloatingPanel = true
            p.level = .floating
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
            p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            p.contentViewController = NSHostingController(rootView: ReviewView(model: model))
            panel = p
        }
        guard let panel else { return }
        // Center on the screen the mouse is on.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main!
        let vf = screen.visibleFrame, size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2))
        panel.orderFrontRegardless()
        panel.makeKey()
    }
}
