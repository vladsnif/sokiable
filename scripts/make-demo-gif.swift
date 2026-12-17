// Builds docs/demo.gif from real panel renders (`Sokiable --snapshot`).
//
//   scripts/make-demo-gif.sh        (renders the panels, then runs this)
//
// The scene around the panel (window, selection, keys) is drawn here; the panels are
// the app's own SwiftUI views rendered to PNG.
import AppKit
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count == 4 else {
    print("usage: make-demo-gif.swift out.gif word-panel.png sentence-panel.png"); exit(1)
}
let out = URL(fileURLWithPath: args[1])
let wordPanel = NSImage(contentsOfFile: args[2])!
let sentencePanel = NSImage(contentsOfFile: args[3])!

let W: CGFloat = 1200, H: CGFloat = 760
let panelScale: CGFloat = 0.62

let lines = [
    "The team met on Thursday to review the release plan.",
    "We decided to postpone the launch by a week.",
    "She gave up smoking last year.",
]
let textFont = NSFont.systemFont(ofSize: 30)
let textX: CGFloat = 110, firstLineY: CGFloat = 170, lineGap: CGFloat = 58

func lineY(_ i: Int) -> CGFloat { firstLineY + CGFloat(i) * lineGap }
func width(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: textFont]).width }

/// One frame: which text is selected, whether the keys show, which panel is open.
struct Frame {
    var line: Int? = nil
    var from = "", selected = ""
    var keys = false
    var panel: NSImage? = nil
    var delay: Double = 0.08
}

func draw(_ f: Frame) -> CGImage {
    let img = NSImage(size: NSSize(width: W, height: H), flipped: true) { _ in
        // Desktop
        NSGradient(
            starting: NSColor(calibratedRed: 0.80, green: 0.85, blue: 0.95, alpha: 1),
            ending: NSColor(calibratedRed: 0.93, green: 0.88, blue: 0.95, alpha: 1))!
            .draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: 90)

        // Editor window
        let win = NSRect(x: 50, y: 50, width: W - 100, height: H - 100)
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 30
        shadow.shadowOffset = NSSize(width: 0, height: -8)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(roundedRect: win, xRadius: 14, yRadius: 14).fill()
        NSGraphicsContext.restoreGraphicsState()
        for (i, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            c.withAlphaComponent(0.85).setFill()
            NSBezierPath(ovalIn: NSRect(x: win.minX + 22 + CGFloat(i) * 26, y: win.minY + 20, width: 16, height: 16))
                .fill()
        }
        ("Release notes" as NSString).draw(
            at: NSPoint(x: win.midX - 70, y: win.minY + 14),
            withAttributes: [
                .font: NSFont.systemFont(ofSize: 20, weight: .semibold), .foregroundColor: NSColor.secondaryLabelColor,
            ])

        // Selection
        if let l = f.line, !f.selected.isEmpty {
            let x = textX + width(f.from)
            NSColor.selectedTextBackgroundColor.withAlphaComponent(0.9).setFill()
            NSBezierPath(
                roundedRect: NSRect(x: x - 2, y: lineY(l) - 4, width: width(f.selected) + 4, height: 44),
                xRadius: 4, yRadius: 4
            ).fill()
        }
        // Text
        for (i, s) in lines.enumerated() {
            (s as NSString).draw(
                at: NSPoint(x: textX, y: lineY(i)),
                withAttributes: [.font: textFont, .foregroundColor: NSColor.black.withAlphaComponent(0.85)])
        }

        // Keys
        if f.keys {
            let caps = ["⌃", "⌥", "T"]
            let capW: CGFloat = 74, gap: CGFloat = 14
            let total = CGFloat(caps.count) * capW + CGFloat(caps.count - 1) * gap
            for (i, k) in caps.enumerated() {
                let r = NSRect(x: (W - total) / 2 + CGFloat(i) * (capW + gap), y: H - 170, width: capW, height: 74)
                NSColor.black.withAlphaComponent(0.78).setFill()
                NSBezierPath(roundedRect: r, xRadius: 14, yRadius: 14).fill()
                let a: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 38, weight: .medium), .foregroundColor: NSColor.white,
                ]
                let sz = (k as NSString).size(withAttributes: a)
                (k as NSString).draw(
                    at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2), withAttributes: a)
            }
        }

        // Panel, just below the selection like in the app
        if let p = f.panel, let l = f.line {
            let size = NSSize(width: p.size.width * panelScale, height: p.size.height * panelScale)
            var x = textX + width(f.from) + 12
            x = min(x, W - size.width - 30)
            let y = min(lineY(l) + 52, H - size.height - 20)
            let r = NSRect(origin: NSPoint(x: x, y: y), size: size)
            let sh = NSShadow()
            sh.shadowBlurRadius = 24
            sh.shadowOffset = NSSize(width: 0, height: -6)
            sh.shadowColor = NSColor.black.withAlphaComponent(0.25)
            NSGraphicsContext.saveGraphicsState()
            sh.set()
            NSBezierPath(roundedRect: r, xRadius: 16, yRadius: 16).addClip()
            p.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        }
        return true
    }
    var rect = NSRect(x: 0, y: 0, width: W, height: H)
    return img.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
}

/// Select `target` inside line `l` letter-group by letter-group, press the keys, show the panel.
func scene(line l: Int, target: String, panel: NSImage) -> [Frame] {
    let s = lines[l]
    let start = s.range(of: target)!.lowerBound
    let from = String(s[..<start])
    var frames = [Frame(delay: 0.8)]
    let steps = 7
    for i in 1...steps {
        let n = Int((Double(target.count) * Double(i) / Double(steps)).rounded())
        frames.append(Frame(line: l, from: from, selected: String(target.prefix(n))))
    }
    frames.append(Frame(line: l, from: from, selected: target, delay: 0.5))
    frames.append(Frame(line: l, from: from, selected: target, keys: true, delay: 0.6))
    frames.append(Frame(line: l, from: from, selected: target, keys: true, panel: panel, delay: 0.4))
    frames.append(Frame(line: l, from: from, selected: target, panel: panel, delay: 3.2))
    return frames
}

let frames =
    scene(line: 1, target: "postpone", panel: wordPanel)
    + scene(line: 2, target: lines[2], panel: sentencePanel)

let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
CGImageDestinationSetProperties(
    dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
for f in frames {
    CGImageDestinationAddImage(
        dest, draw(f),
        [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: f.delay]] as CFDictionary)
}
guard CGImageDestinationFinalize(dest) else { print("failed to write \(out.path)"); exit(1) }
print("wrote \(out.path): \(frames.count) frames")
