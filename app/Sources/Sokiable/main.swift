import AppKit
import Carbon.HIToolbox
import SwiftUI
import ServiceManagement

// Any CLI check can pick the language for one run:  Sokiable --lang de --lookup "…"
if let i = CommandLine.arguments.firstIndex(of: "--lang"), i + 1 < CommandLine.arguments.count {
    TargetLanguage.override = CommandLine.arguments[i + 1]
    CommandLine.arguments.removeSubrange(i...i + 1)
}

let supportDir: URL = {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    let u = base.appendingPathComponent("Sokiable")
    try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}()

/// The dictionary to open: one the user built or copied (Application Support) wins over the one
/// shipped inside the app bundle by releases.
let dictionaryPath: String = DictionaryLocation.resolve(
    userFolder: supportDir, bundledFolder: Bundle.main.resourceURL
).path

// Headless check without UI:  Sokiable --lookup "She gave up smoking."
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--lookup" {
    let store = try DictionaryStore(path: dictionaryPath)
    for text in CommandLine.arguments.dropFirst(2) {
        switch store.analyze(text) {
        case .word(let c):
            print("WORD \(c.surface) → \(c.headword) \(c.ipa ?? "")  [\(c.mainTranslation)]")
            for b in c.blocks.prefix(3) {
                print(
                    "  \(b.pos): "
                        + b.senses.prefix(2).map { "\($0.tr.joined(separator: ", ")) | \($0.gloss.prefix(50))" }.joined(
                            separator: " ; "))
            }
        case .sentence(_, let items):
            print("SENTENCE")
            for l in items {
                print(
                    """
                      \(l.isPhrase ? "★" : " ") \(l.surface) → \(l.base ?? "—") [\(l.pos ?? "?")] \
                    \(l.tr.joined(separator: ", "))
                    """
                )
            }
        case .foreign(_, let lang): print("FOREIGN \(lang)")
        case .empty(let s): print("EMPTY \(s)")
        }
    }
    exit(0)
}

// OCR + lookup without UI:  Sokiable --ocr image.png
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--ocr" {
    let store = try DictionaryStore(path: dictionaryPath)
    ImageText.recognize(url: URL(fileURLWithPath: CommandLine.arguments[2])) { text in
        print("TEXT: \(text)")
        switch store.analyze(text) {
        case .word(let c): print("→ WORD \(c.headword)")
        case .sentence(_, let items): print("→ SENTENCE, \(items.count) lexemes")
        case .foreign(_, let l): print("→ FOREIGN \(l)")
        case .empty: print("→ EMPTY")
        }
        exit(0)
    }
    RunLoop.main.run()
}

// Render the panel to a PNG (dev check of the layout):  Sokiable --snapshot out.png "text" ["machine translation"]
if CommandLine.arguments.count >= 4, CommandLine.arguments[1] == "--snapshot" {
    let store = try DictionaryStore(path: dictionaryPath)
    let model = LookupModel()
    model.show(store.analyze(CommandLine.arguments[3]))
    model.translating = false
    // Apple Translation needs a running app; a translation can be passed in for README images.
    if CommandLine.arguments.count >= 5 { model.machineTranslation = CommandLine.arguments[4] }
    if model.machineTranslation == nil { model.machineTranslation = "(Apple Translation result goes here)" }
    MainActor.assumeIsolated {
        let view = LookupView(model: model).environment(\.isSnapshot, true)
            .background(Color(nsColor: .windowBackgroundColor))
        let r = ImageRenderer(content: view)
        r.scale = 2
        if let cg = r.cgImage {
            let rep = NSBitmapImageRep(cgImage: cg)
            try? rep.representation(using: .png, properties: [:])?.write(
                to: URL(fileURLWithPath: CommandLine.arguments[2]))
        }
    }
    exit(0)
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var hotKeys: HotKeys!
    private var store: DictionaryStore?
    private var words: UserWords?
    private var panel: PanelController!
    private let services = ServiceProvider()
    private var countItem: NSMenuItem!
    private var agentMenu: NSMenu!
    private var loginItem: NSMenuItem!
    private var langMenu: NSMenu!
    private var reviewItem: NSMenuItem!
    private var review: ReviewWindowController?

    func applicationDidFinishLaunching(_ note: Notification) {
        do { store = try DictionaryStore(path: dictionaryPath) } catch {
            alert(
                "Dictionary not found",
                """
                Download Sokiable from vladsnif.github.io/sokiable (the release includes the \
                dictionary), or put a dict.sqlite you built into \(supportDir.path).\n\n\(error.localizedDescription)
                """
            )
        }
        words = try? UserWords(path: supportDir.appendingPathComponent("user.sqlite").path)
        panel = PanelController(words: words)

        setUpMenu()

        hotKeys = HotKeys()
        hotKeys.register(keyCode: kVK_ANSI_T, modifiers: controlKey | optionKey) { [weak self] in
            self?.lookupSelection()
        }
        hotKeys.register(keyCode: kVK_ANSI_O, modifiers: controlKey | optionKey) { [weak self] in
            self?.lookupScreenRegion()
        }
        hotKeys.register(keyCode: kVK_ANSI_R, modifiers: controlKey | optionKey) { [weak self] in self?.openReview() }

        services.onText = { [weak self] s in
            self?.lookup(s, sourceApp: NSWorkspace.shared.frontmostApplication?.localizedName)
        }
        services.onImage = { [weak self] img in
            self?.lookupImage(img, sourceApp: NSWorkspace.shared.frontmostApplication?.localizedName)
        }
        NSApp.servicesProvider = services
        NSUpdateDynamicServices()

        // Review window on throwaway sample words:  open Sokiable.app --args --review-demo
        if CommandLine.arguments.contains("--review-demo") {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("sokiable-review-demo.sqlite")
            try? FileManager.default.removeItem(at: tmp)
            if let demo = try? UserWords(path: tmp.path) {
                demo.save(
                    word: "give up", surface: "gave up", translation: nil, context: "She gave up smoking last year.",
                    app: "demo")
                demo.save(
                    word: "appropriate", surface: "appropriate", translation: nil,
                    context: "Is this an appropriate time to call?", app: "demo")
                demo.save(
                    word: "postpone", surface: "postponed", translation: nil,
                    context: "The meeting had been postponed.", app: "demo")
                review = ReviewWindowController(words: demo, store: store)
                review?.show()
            }
            return
        }

        // Visual check without Accessibility:  open Sokiable.app --args --demo "some text"
        if let i = CommandLine.arguments.firstIndex(of: "--demo"), i + 1 < CommandLine.arguments.count {
            lookup(CommandLine.arguments[i + 1], sourceApp: "demo")
            return
        }
        _ = SelectionReader.ensureAccessibility(prompt: true)
    }

    // MARK: Entry points

    private func lookupSelection() {
        sokiableLog.notice("hotkey: selection")
        let app = NSWorkspace.shared.frontmostApplication?.localizedName
        if !SelectionReader.ensureAccessibility(prompt: false) {
            askForAccessibility()
            return
        }
        SelectionReader.read { [weak self] text in
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                self?.panel.present(.empty(""), sourceApp: app)
                return
            }
            self?.lookup(text, sourceApp: app)
        }
    }

    private func lookupScreenRegion() {
        sokiableLog.notice("hotkey: region")
        let app = NSWorkspace.shared.frontmostApplication?.localizedName
        ImageText.captureRegion { [weak self] image in
            guard let image else { return }
            ImageText.recognize(image: image) { text in
                self?.lookupRecognized(text, sourceApp: app)
            }
        }
    }

    private func lookupImage(_ img: NSImage, sourceApp: String?) {
        ImageText.recognize(image: img) { [weak self] text in self?.lookupRecognized(text, sourceApp: sourceApp) }
    }

    private func lookupRecognized(_ text: String, sourceApp: String?) {
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            panel.present(.empty(""), note: "No text found in the image.", sourceApp: sourceApp)
        } else {
            lookup(text, sourceApp: sourceApp, note: "Recognized from an image")
        }
    }

    private func lookup(_ text: String, sourceApp: String?, note: String? = nil) {
        let trimmed = String(text.prefix(2000))
        guard let store else { return }
        store.lookup(trimmed) { [weak self] result in
            let kind: String
            switch result {
            case .word: kind = "word"
            case .sentence: kind = "sentence"
            case .foreign(_, let l): kind = "foreign:\(l)"
            case .empty: kind = "empty"
            }
            sokiableLog.notice("lookup: \(trimmed.count, privacy: .public) chars → \(kind, privacy: .public)")
            self?.panel.present(result, note: note, sourceApp: sourceApp)
            self?.refreshCount()
        }
    }

    // MARK: Menu bar

    private func setUpMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(
            systemSymbolName: "character.book.closed", accessibilityDescription: "Sokiable")
        let menu = NSMenu()
        menu.addItem(item("Translate Selection  ⌃⌥T", #selector(menuLookup)))
        menu.addItem(item("Translate Screen Region  ⌃⌥O", #selector(menuRegion)))
        menu.addItem(.separator())
        reviewItem = item("Review Words  ⌃⌥R", #selector(openReview))
        menu.addItem(reviewItem)
        countItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        countItem.isEnabled = false
        menu.addItem(countItem)
        menu.addItem(item("Export My Words as CSV…", #selector(exportCSV)))
        menu.addItem(.separator())
        let langs = NSMenuItem(title: "Translate Into", action: nil, keyEquivalent: "")
        langMenu = NSMenu()
        langMenu.delegate = self
        langs.submenu = langMenu
        menu.addItem(langs)
        let agents = NSMenuItem(title: "Explain With", action: nil, keyEquivalent: "")
        agentMenu = NSMenu()
        agentMenu.delegate = self
        agents.submenu = agentMenu
        menu.addItem(agents)
        menu.addItem(item("Open Sokiable Folder", #selector(openFolder)))
        loginItem = item("Launch at Login", #selector(toggleLoginItem))
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(item("Quit Sokiable", #selector(NSApplication.terminate(_:)), key: "q"))
        menu.delegate = self
        statusItem.menu = menu
        refreshCount()
    }

    private func item(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = sel == #selector(NSApplication.terminate(_:)) ? NSApp : self
        return i
    }

    private func refreshCount() {
        countItem?.title = "My words: \(words?.count ?? 0)"
        let due = words?.dueCount ?? 0
        reviewItem?.title = due > 0 ? "Review Words (\(due) due)  ⌃⌥R" : "Review Words  ⌃⌥R"
        loginItem?.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    /// Without this Sokiable is gone after every restart of the Mac.
    @objc private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            alert(
                "Couldn’t change Launch at Login",
                """
                \(error.localizedDescription)\n\nYou can add Sokiable manually: System Settings → General → Login \
                Items.
                """
            )
        }
        if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
        refreshCount()
    }

    @objc private func menuLookup() { lookupSelection() }
    @objc private func menuRegion() { lookupScreenRegion() }

    @objc private func pickAgent(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let a = Agent(rawValue: id) else { return }
        Agent.current = a
    }

    @objc private func openReview() {
        guard let words else { return }
        if review == nil { review = ReviewWindowController(words: words, store: store) }
        review?.show()
    }

    @objc private func pickLanguage(_ sender: NSMenuItem) {
        guard let code = sender.representedObject as? String else { return }
        TargetLanguage.current = code
        panel.close()  // the open card still shows the previous language
    }

    @objc private func openFolder() { NSWorkspace.shared.open(supportDir) }

    @objc private func exportCSV() {
        let p = NSSavePanel()
        p.nameFieldStringValue = "sokiable-words.csv"
        NSApp.activate(ignoringOtherApps: true)
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try words?.exportCSV(to: url) } catch { alert("Couldn’t save the file", error.localizedDescription) }
    }

    /// Privacy & Security → Accessibility (not the general Accessibility settings).
    static let accessibilityPane = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    private func askForAccessibility() {
        _ = SelectionReader.ensureAccessibility(prompt: true)  // makes macOS list Sokiable in that pane
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Sokiable needs Accessibility access"
        a.informativeText =
            """
            Turn on Sokiable in System Settings → Privacy & Security → Accessibility. \
            Without it Sokiable can’t read the text you select in other apps.\n\n\
            If Sokiable is already on there but doesn’t work (this can happen after a rebuild), \
            turn it off and on again.
            """
        a.addButton(withTitle: "Open System Settings")
        a.addButton(withTitle: "Later")
        if a.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(Self.accessibilityPane)
        }
    }

    private func alert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}

extension AppDelegate: NSMenuDelegate {
    /// Rebuilt on every open, so a newly installed CLI shows up without restarting Sokiable.
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === statusItem.menu { refreshCount(); return }
        if menu === langMenu {
            menu.removeAllItems()
            let langs = TargetLanguage.available.sorted { TargetLanguage.name($0) < TargetLanguage.name($1) }
            for code in langs {
                let i = NSMenuItem(
                    title: TargetLanguage.name(code).capitalized(with: Locale(identifier: "en")),
                    action: #selector(pickLanguage(_:)), keyEquivalent: "")
                i.target = self
                i.representedObject = code
                i.state = code == TargetLanguage.current ? .on : .off
                menu.addItem(i)
            }
            return
        }
        guard menu === agentMenu else { return }
        menu.removeAllItems()
        for a in Agent.allCases {
            let installed = a.isInstalled
            let i = NSMenuItem(
                title: installed ? a.title : "\(a.title) — not installed",
                action: installed ? #selector(pickAgent(_:)) : nil, keyEquivalent: "")
            i.target = self
            i.representedObject = a.rawValue
            i.state = a == Agent.current ? .on : .off
            menu.addItem(i)
        }
    }
}

// Login item from the terminal:  Sokiable --login-item on|off|status
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--login-item" {
    let svc = SMAppService.mainApp
    do {
        switch CommandLine.arguments[2] {
        case "on": try svc.register()
        case "off": try svc.unregister()
        default: break
        }
    } catch { print("ERROR: \(error.localizedDescription)") }
    let names: [SMAppService.Status: String] = [
        .enabled: "enabled", .notRegistered: "not registered",
        .requiresApproval: "requires approval", .notFound: "not found",
    ]
    print("login item: \(names[svc.status] ?? "unknown")")
    exit(0)
}

// Agent check from the terminal:  Sokiable --explain codex "ran into"
if CommandLine.arguments.count >= 4, CommandLine.arguments[1] == "--explain",
    let a = Agent(rawValue: CommandLine.arguments[2])
{
    let started = Date()
    switch Explainer.run(a, "Word/phrase: “\(CommandLine.arguments[3])”") {
    case .success(let t): print(t)
    case .failure(let e): print("ERROR: \(e.localizedDescription)")
    }
    print(String(format: "— %@, %.1f s", a.title, Date().timeIntervalSince(started)))
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
