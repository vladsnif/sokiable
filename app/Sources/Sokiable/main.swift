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

// Headless check without UI:  Sokiable --lookup "She gave up smoking."
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--lookup" {
    let store = try DictionaryStore(path: supportDir.appendingPathComponent("dict.sqlite").path)
    for text in CommandLine.arguments.dropFirst(2) {
        switch store.analyze(text) {
        case .word(let c):
            print("WORD \(c.surface) → \(c.headword) \(c.ipa ?? "")  [\(c.mainTranslation)]")
            for b in c.blocks.prefix(3) { print("  \(b.pos): " + b.senses.prefix(2).map { "\($0.tr.joined(separator: ", ")) | \($0.gloss.prefix(50))" }.joined(separator: " ; ")) }
        case .sentence(_, let items):
            print("SENTENCE")
            for l in items { print("  \(l.isPhrase ? "★" : " ") \(l.surface) → \(l.base ?? "—") [\(l.pos ?? "?")] \(l.tr.joined(separator: ", "))") }
        case .foreign(_, let lang): print("FOREIGN \(lang)")
        case .empty(let s): print("EMPTY \(s)")
        }
    }
    exit(0)
}

// OCR + lookup without UI:  Sokiable --ocr image.png
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--ocr" {
    let store = try DictionaryStore(path: supportDir.appendingPathComponent("dict.sqlite").path)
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

// Render the panel to a PNG (dev check of the layout):  Sokiable --snapshot out.png "text"
if CommandLine.arguments.count >= 4, CommandLine.arguments[1] == "--snapshot" {
    let store = try DictionaryStore(path: supportDir.appendingPathComponent("dict.sqlite").path)
    let model = LookupModel()
    model.show(store.analyze(CommandLine.arguments[3]))
    model.translating = false
    if model.machineTranslation == nil { model.machineTranslation = "(тут буде переклад Apple Translation)" }
    MainActor.assumeIsolated {
        let view = LookupView(model: model).environment(\.isSnapshot, true)
            .background(Color(nsColor: .windowBackgroundColor))
        let r = ImageRenderer(content: view)
        r.scale = 2
        if let cg = r.cgImage {
            let rep = NSBitmapImageRep(cgImage: cg)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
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

    func applicationDidFinishLaunching(_ note: Notification) {
        do { store = try DictionaryStore(path: supportDir.appendingPathComponent("dict.sqlite").path) }
        catch { alert("Не знайшов словник", "Поклади dict.sqlite у \(supportDir.path) (це робить scripts/build-app.sh).\n\n\(error.localizedDescription)") }
        words = try? UserWords(path: supportDir.appendingPathComponent("user.sqlite").path)
        panel = PanelController(words: words)

        setUpMenu()

        hotKeys = HotKeys()
        hotKeys.register(keyCode: kVK_ANSI_T, modifiers: controlKey | optionKey) { [weak self] in self?.lookupSelection() }
        hotKeys.register(keyCode: kVK_ANSI_O, modifiers: controlKey | optionKey) { [weak self] in self?.lookupScreenRegion() }

        services.onText = { [weak self] s in self?.lookup(s, sourceApp: NSWorkspace.shared.frontmostApplication?.localizedName) }
        services.onImage = { [weak self] img in self?.lookupImage(img, sourceApp: NSWorkspace.shared.frontmostApplication?.localizedName) }
        NSApp.servicesProvider = services
        NSUpdateDynamicServices()

        // Visual check without Accessibility:  open Sokiable.app --args --demo "some text"
        if let i = CommandLine.arguments.firstIndex(of: "--demo"), i + 1 < CommandLine.arguments.count {
            lookup(CommandLine.arguments[i + 1], sourceApp: "demo")
            return
        }
        _ = SelectionReader.ensureAccessibility(prompt: true)
    }

    // MARK: Entry points

    private func lookupSelection() {
        sokiableLog.info("hotkey: selection")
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
        sokiableLog.info("hotkey: region")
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
            panel.present(.empty(""), note: "На зображенні не знайшов тексту.", sourceApp: sourceApp)
        } else {
            lookup(text, sourceApp: sourceApp, note: "Розпізнано з зображення")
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
            sokiableLog.info("lookup: \(trimmed.count, privacy: .public) chars → \(kind, privacy: .public)")
            self?.panel.present(result, note: note, sourceApp: sourceApp)
            self?.refreshCount()
        }
    }

    // MARK: Menu bar

    private func setUpMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "character.book.closed", accessibilityDescription: "Sokiable")
        let menu = NSMenu()
        menu.addItem(item("Перекласти виділене  ⌃⌥T", #selector(menuLookup)))
        menu.addItem(item("Розпізнати область екрана  ⌃⌥O", #selector(menuRegion)))
        menu.addItem(.separator())
        countItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        countItem.isEnabled = false
        menu.addItem(countItem)
        menu.addItem(item("Експортувати мій словник у CSV…", #selector(exportCSV)))
        menu.addItem(.separator())
        let langs = NSMenuItem(title: "Мова перекладу", action: nil, keyEquivalent: "")
        langMenu = NSMenu()
        langMenu.delegate = self
        langs.submenu = langMenu
        menu.addItem(langs)
        let agents = NSMenuItem(title: "«Поясни» через", action: nil, keyEquivalent: "")
        agentMenu = NSMenu()
        agentMenu.delegate = self
        agents.submenu = agentMenu
        menu.addItem(agents)
        menu.addItem(item("Відкрити папку Sokiable", #selector(openFolder)))
        loginItem = item("Запускати при вході в систему", #selector(toggleLoginItem))
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(item("Вийти", #selector(NSApplication.terminate(_:)), key: "q"))
        statusItem.menu = menu
        refreshCount()
    }

    private func item(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = sel == #selector(NSApplication.terminate(_:)) ? NSApp : self
        return i
    }

    private func refreshCount() {
        countItem?.title = "У моєму словнику: \(words?.count ?? 0)"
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
            alert("Не вдалося змінити автозапуск",
                  "\(error.localizedDescription)\n\nМожна додати Sokiable вручну: System Settings → General → Login Items.")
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

    @objc private func pickLanguage(_ sender: NSMenuItem) {
        guard let code = sender.representedObject as? String else { return }
        TargetLanguage.current = code
        panel.close()   // the open card still shows the previous language
    }

    @objc private func openFolder() { NSWorkspace.shared.open(supportDir) }

    @objc private func exportCSV() {
        let p = NSSavePanel()
        p.nameFieldStringValue = "sokiable-words.csv"
        NSApp.activate(ignoringOtherApps: true)
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try words?.exportCSV(to: url) } catch { alert("Не вдалося зберегти", error.localizedDescription) }
    }

    /// Privacy & Security → Accessibility (not the general Accessibility settings).
    static let accessibilityPane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    private func askForAccessibility() {
        _ = SelectionReader.ensureAccessibility(prompt: true)   // makes macOS list Sokiable in that pane
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Потрібен доступ Accessibility"
        a.informativeText = "Privacy & Security → Device Control and Data Access (у старіших macOS: Accessibility) → увімкни Sokiable. Без цього я не бачу виділений текст в інших програмах.\n\nЯкщо Sokiable там уже увімкнений, але не працює (так буває після перезбирання), вимкни його й увімкни знову."
        a.addButton(withTitle: "Відкрити налаштування")
        a.addButton(withTitle: "Пізніше")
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
        if menu === langMenu {
            menu.removeAllItems()
            let langs = TargetLanguage.available.sorted { TargetLanguage.name($0) < TargetLanguage.name($1) }
            for code in langs {
                let i = NSMenuItem(title: TargetLanguage.name(code).capitalized(with: Locale(identifier: "uk")),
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
            let i = NSMenuItem(title: installed ? a.title : "\(a.title) — не встановлено",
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
    let names: [SMAppService.Status: String] = [.enabled: "enabled", .notRegistered: "not registered",
                                                .requiresApproval: "requires approval", .notFound: "not found"]
    print("login item: \(names[svc.status] ?? "unknown")")
    exit(0)
}

// Agent check from the terminal:  Sokiable --explain codex "ran into"
if CommandLine.arguments.count >= 4, CommandLine.arguments[1] == "--explain", let a = Agent(rawValue: CommandLine.arguments[2]) {
    let started = Date()
    switch Explainer.run(a, "Слово/фраза: «\(CommandLine.arguments[3])»") {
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
