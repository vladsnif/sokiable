import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Vision
import os

/// `log stream --predicate 'subsystem == "local.sokiable.app"'` — steps only, never the selected text.
let sokiableLog = Logger(subsystem: "local.sokiable.app", category: "flow")

// MARK: - Global hotkeys (Carbon; no extra permissions needed)

final class HotKeys {
    private var refs: [EventHotKeyRef] = []
    private var handlers: [UInt32: () -> Void] = [:]
    private static var shared: HotKeys?

    init() {
        HotKeys.shared = self
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in
                var hk = EventHotKeyID()
                GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
                DispatchQueue.main.async { HotKeys.shared?.handlers[hk.id]?() }
                return noErr
            }, 1, &spec, nil, nil)
    }

    /// keyCode: kVK_ANSI_*; modifiers: Carbon masks (controlKey | optionKey …)
    func register(keyCode: Int, modifiers: Int, _ handler: @escaping () -> Void) {
        let id = UInt32(handlers.count + 1)
        handlers[id] = handler
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x534F4B49 /* 'SOKI' */), id: id)
        if RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hkID, GetApplicationEventTarget(), 0, &ref) == noErr,
            let ref
        {
            refs.append(ref)
        } else {
            NSLog("Sokiable: hotkey %d is taken by another app", keyCode)
        }
    }
}

// MARK: - Clipboard restore

/// Puts the user's clipboard back, but only if nobody wrote to it since `expectedChangeCount`.
/// The restored items carry the nspasteboard.org markers so clipboard managers skip this write:
/// they already hold the original content.
func restorePasteboard(_ pb: NSPasteboard, _ saved: [NSPasteboardItem], expectedChangeCount: Int) {
    guard pb.changeCount == expectedChangeCount else { return }
    pb.clearContents()
    guard !saved.isEmpty else { return }
    for item in saved {
        for marker in ["org.nspasteboard.TransientType", "org.nspasteboard.ConcealedType"] {
            item.setData(Data(), forType: NSPasteboard.PasteboardType(marker))
        }
    }
    pb.writeObjects(saved)
}

// MARK: - Reading the selection in any app

enum SelectionReader {
    static func ensureAccessibility(prompt: Bool) -> Bool {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(opts)
    }

    /// 1) Accessibility API (no side effects)  2) fallback: synthetic ⌘C, then restore the clipboard.
    static func read(completion: @escaping (String?) -> Void) {
        if let s = viaAccessibility(), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sokiableLog.notice("selection: accessibility, \(s.count, privacy: .public) chars")
            completion(s)
            return
        }
        // Chrome, Electron apps, Terminal… don't expose the selection: copy it instead, but only
        // once the hotkey's own ⌃⌥ are up, or the app receives ⌃⌥⌘C and copies nothing.
        whenModifiersReleased { waited in
            viaCopy { text in
                sokiableLog.notice(
                    """
                    selection: ⌘C after \(waited, privacy: .public) ms, \(text?.count ?? -1, privacy: .public) chars
                    """)
                completion(text)
            }
        }
    }

    /// Calls back once ⌃⌥⌘⇧ are physically up (at most 1.5 s), with the wait in ms.
    /// `hint` (if any) appears near the mouse when the keys are still held after 0.3 s.
    static func whenModifiersReleased(hint: String? = nil, _ then: @escaping (Int) -> Void) {
        var waited = 0
        func check() {
            // combinedSessionState follows the physical keys; hidSystemState lags about a second.
            let held = CGEventSource.flagsState(.combinedSessionState)
                .intersection([.maskAlternate, .maskControl, .maskCommand, .maskShift])
            if !held.isEmpty && waited < 60 {
                waited += 1
                if waited == 12, let hint { KeyHint.show(hint) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.025, execute: check)
            } else {
                KeyHint.hide()
                then(waited * 25)
            }
        }
        check()
    }

    private static func viaAccessibility() -> String? {
        let system = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
            let el = focused
        else { return nil }
        var value: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(el as! AXUIElement, kAXSelectedTextAttribute as CFString, &value) == .success
        else { return nil }
        return value as? String
    }

    private static func viaCopy(completion: @escaping (String?) -> Void) {
        let pb = NSPasteboard.general
        let saved: [NSPasteboardItem] = (pb.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for t in item.types { if let d = item.data(forType: t) { copy.setData(d, forType: t) } }
            return copy
        }
        let before = pb.changeCount

        let src = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)

        var tries = 0
        func poll() {
            tries += 1
            if pb.changeCount != before || tries > 40 {  // up to 1 s: browsers can be slow to copy
                // Taken before reading: a write that lands while we read is not ours to overwrite.
                let copied = pb.changeCount
                let text = copied != before ? pb.string(forType: .string) : nil
                if copied != before {
                    restorePasteboard(pb, saved, expectedChangeCount: copied)
                }
                completion(text)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.025, execute: poll)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: poll)
    }
}

// MARK: - Images: screen region capture + on-device OCR

enum ImageText {
    /// Region selection without Screen Recording permission: we press the system shortcut
    /// ⌃⇧⌘4 ("copy picture of selected area to the clipboard"), so the *system* takes the
    /// screenshot. Sokiable only needs Accessibility (to post the keystroke), which it already has.
    /// The image is read from the clipboard, and the clipboard is put back as it was.
    static func captureRegion(completion: @escaping (NSImage?) -> Void) {
        let pb = NSPasteboard.general
        let saved: [NSPasteboardItem] = (pb.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for t in item.types { if let d = item.data(forType: t) { copy.setData(d, forType: t) } }
            return copy
        }
        let before = pb.changeCount

        func restoreClipboard(expected: Int) {
            restorePasteboard(pb, saved, expectedChangeCount: expected)
        }

        // A newer press replaces an earlier capture still waiting (e.g. one cancelled with Esc),
        // so two captures never fight over the clipboard.
        // Pressing O again while ⌃⌥ are still held: the first press is already waiting for them.
        if waitingForKeys { return }
        generation += 1
        let mine = generation
        waitingForKeys = true

        // The ⌃⌥ of our own hotkey may still be held; a held ⌥ would turn ⌃⇧⌘4 into another shortcut.
        SelectionReader.whenModifiersReleased(hint: "Release ⌃⌥ to select an area") { waited in
            waitingForKeys = false
            guard mine == generation else { return }
            let src = CGEventSource(stateID: .hidSystemState)
            let flags: CGEventFlags = [.maskCommand, .maskShift, .maskControl]
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_4), keyDown: down)
                e?.flags = flags
                e?.post(tap: .cghidEventTap)
            }
            sokiableLog.notice("region: posted ⌃⇧⌘4 after waiting \(waited, privacy: .public) ms for modifiers")
            poll(deadline: Date().addingTimeInterval(60))
        }

        // Wait for the screenshot to land on the clipboard (Esc in the system UI → nothing arrives).
        func poll(deadline: Date) {
            guard mine == generation else { return }
            let landed = pb.changeCount
            if landed != before {
                // Decoding a large image takes a moment; restore only if nothing else was copied meanwhile.
                let img = NSImage(pasteboard: pb)
                sokiableLog.notice(
                    """
                    region: clipboard changed, \
                    image=\(img.map { "\(Int($0.size.width))x\(Int($0.size.height))" } ?? "none", privacy: .public)
                    """
                )
                if img != nil { restoreClipboard(expected: landed) }  // something else was copied → leave it alone
                completion(img)
            } else if Date() < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { poll(deadline: deadline) }
            } else {
                sokiableLog.notice("region: no screenshot within 60 s (cancelled?)")
                completion(nil)
            }
        }

    }

    private static var generation = 0
    private static var waitingForKeys = false

    static func recognize(cgImage: CGImage, completion: @escaping (String) -> Void) {
        let req = VNRecognizeTextRequest { req, _ in
            let lines = (req.results as? [VNRecognizedTextObservation] ?? []).compactMap {
                $0.topCandidates(1).first?.string
            }
            let text = lines.joined(separator: " ")
            sokiableLog.notice("ocr: \(lines.count, privacy: .public) lines, \(text.count, privacy: .public) chars")
            DispatchQueue.main.async { completion(text) }
        }
        req.recognitionLevel = .accurate
        req.automaticallyDetectsLanguage = true  // German, Portuguese… not only English
        req.usesLanguageCorrection = true
        DispatchQueue.global(qos: .userInitiated).async {
            do { try VNImageRequestHandler(cgImage: cgImage).perform([req]) } catch {
                sokiableLog.error("ocr failed: \(error.localizedDescription, privacy: .public)")
                DispatchQueue.main.async { completion("") }
            }
        }
    }

    static func recognize(url: URL, completion: @escaping (String) -> Void) {
        guard let img = NSImage(contentsOf: url) else { return completion("") }
        recognize(image: img, completion: completion)
    }

    static func recognize(image: NSImage, completion: @escaping (String) -> Void) {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return completion("") }
        recognize(cgImage: cg, completion: completion)
    }
}

// MARK: - Services menu (right click → Services → "Sokiable: …")

final class ServiceProvider: NSObject {
    var onText: (String) -> Void = { _ in }
    var onImage: (NSImage) -> Void = { _ in }

    @objc func lookupText(
        _ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        guard let s = pboard.string(forType: .string) else { return }
        onText(s)
    }

    @objc func lookupImage(
        _ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        if let urls = pboard.readObjects(forClasses: [NSURL.self]) as? [URL], let u = urls.first, u.isFileURL,
            let img = NSImage(contentsOf: u)
        {
            onImage(img)
        } else if let img = NSImage(pasteboard: pboard) {
            onImage(img)
        }
    }
}

// MARK: - "Release the keys" hint

/// A small label by the mouse, shown while the hotkey's ⌃⌥ are still held: until they are
/// released nothing else can happen, and without it a held hotkey looks like a dead one.
enum KeyHint {
    private static var panel: NSPanel?

    static func show(_ text: String) {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + 24, height: label.frame.height + 12)
        let p =
            panel
            ?? NSPanel(
                contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let bg = NSView(frame: NSRect(origin: .zero, size: size))
        bg.wantsLayer = true
        bg.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.78).cgColor
        bg.layer?.cornerRadius = size.height / 2
        label.frame.origin = NSPoint(x: 12, y: 6)
        bg.addSubview(label)
        p.contentView = bg
        let m = NSEvent.mouseLocation
        p.setFrame(
            NSRect(x: m.x + 14, y: m.y - size.height - 14, width: size.width, height: size.height), display: true)
        p.orderFrontRegardless()
        panel = p
    }

    static func hide() { panel?.orderOut(nil) }
}
