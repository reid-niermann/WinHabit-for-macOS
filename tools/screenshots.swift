// Renders the README screenshots using the app's real switcher views with sample windows,
// so no one's actual desktop ends up in the pictures.
//
// Build and run (it needs the app's own sources, minus its main.swift):
//   mkdir -p /tmp/shots && cp tools/screenshots.swift /tmp/shots/main.swift
//   swiftc -swift-version 5 /tmp/shots/main.swift $(ls Sources/*.swift | grep -v main.swift) -o /tmp/shots/shots
//   /tmp/shots/shots screenshots
import Cocoa

// MARK: Sample content

func rgb(_ hex: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

enum Style { case files, browser, code, mail, document, sheet }

/// A generic window picture: title bar, traffic lights and placeholder content.
func mockWindow(_ size: NSSize, _ style: Style) -> NSImage {
    NSImage(size: size, flipped: true) { r in
        let dark = style == .code
        let bg = dark ? rgb(0x1E1F24) : NSColor.white
        let ink = dark ? NSColor.white : NSColor.black
        let path = NSBezierPath(roundedRect: r, xRadius: 12, yRadius: 12)
        path.addClip()
        bg.setFill(); r.fill()
        (dark ? rgb(0x2A2B31) : rgb(0xECECEE)).setFill()
        NSRect(x: 0, y: 0, width: r.width, height: 36).fill()
        for (i, c) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
            rgb(c).setFill()
            NSBezierPath(ovalIn: NSRect(x: 14 + CGFloat(i) * 20, y: 12, width: 12, height: 12)).fill()
        }
        func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor, _ rad: CGFloat = 4) {
            c.setFill(); NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: rad, yRadius: rad).fill()
        }
        let w = r.width, h = r.height
        switch style {
        case .files:
            rgb(0xF4F4F6).setFill(); NSRect(x: 0, y: 36, width: w * 0.22, height: h).fill()
            for i in 0..<7 { bar(16, 56 + CGFloat(i) * 26, w * 0.22 - 40, 10, ink.withAlphaComponent(0.18)) }
            let cols = 4, cw = (w * 0.78 - 60) / CGFloat(cols)
            for i in 0..<12 {
                let x = w * 0.22 + 30 + CGFloat(i % cols) * cw, y = 64 + CGFloat(i / cols) * (h - 100) / 3
                bar(x + cw * 0.2, y, cw * 0.5, cw * 0.4, rgb(0x5AA7FF, 0.85), 8)
                bar(x + cw * 0.15, y + cw * 0.4 + 10, cw * 0.6, 8, ink.withAlphaComponent(0.2))
            }
        case .browser:
            bar(w * 0.2, 9, w * 0.6, 18, ink.withAlphaComponent(0.08), 9)
            bar(0, 36, w, h * 0.42, rgb(0x3F5BEA), 0)
            bar(w * 0.1, 36 + h * 0.13, w * 0.45, 22, NSColor.white.withAlphaComponent(0.95))
            bar(w * 0.1, 36 + h * 0.13 + 36, w * 0.3, 12, NSColor.white.withAlphaComponent(0.6))
            for i in 0..<3 {
                let cw = (w * 0.8 - 40) / 3, x = w * 0.1 + CGFloat(i) * (cw + 20)
                bar(x, 36 + h * 0.48, cw, h * 0.28, rgb(0xF0F1F5), 10)
                bar(x + 14, 36 + h * 0.48 + 16, cw * 0.6, 10, ink.withAlphaComponent(0.25))
            }
        case .code:
            rgb(0x25262B).setFill(); NSRect(x: 0, y: 36, width: w * 0.2, height: h).fill()
            for i in 0..<9 { bar(16, 54 + CGFloat(i) * 22, w * 0.2 - 44 - CGFloat(i % 3) * 12, 8, NSColor.white.withAlphaComponent(0.2)) }
            let colors = [0xFF7AB2, 0x6BDFFF, 0xD9C97C, 0xA3E9A4, 0xFFFFFF]
            var y: CGFloat = 54, i = 0
            while y < h - 20 {
                var x = w * 0.2 + 24 + CGFloat((i * 7) % 4) * 22
                for k in 0..<(2 + (i * 5) % 4) {
                    let len = CGFloat(30 + ((i + k) * 37) % 110)
                    bar(x, y, len, 8, rgb(colors[(i + k * 2) % colors.count], 0.75))
                    x += len + 10
                }
                y += 20; i += 1
            }
        case .mail:
            rgb(0xF4F4F6).setFill(); NSRect(x: 0, y: 36, width: w * 0.3, height: h).fill()
            for i in 0..<6 {
                let y = 52 + CGFloat(i) * (h - 60) / 6
                if i == 1 { bar(8, y - 6, w * 0.3 - 16, (h - 60) / 6 - 4, rgb(0x3F5BEA, 0.9), 8) }
                let c = i == 1 ? NSColor.white : ink
                bar(20, y + 4, w * 0.16, 9, c.withAlphaComponent(0.6))
                bar(20, y + 22, w * 0.24, 7, c.withAlphaComponent(0.3))
            }
            bar(w * 0.34, 60, w * 0.4, 16, ink.withAlphaComponent(0.7))
            for i in 0..<9 { bar(w * 0.34, 100 + CGFloat(i) * 22, w * (0.6 - CGFloat(i % 3) * 0.08), 8, ink.withAlphaComponent(0.18)) }
        case .document:
            rgb(0xE9EAEE).setFill(); NSRect(x: 0, y: 36, width: w, height: h).fill()
            bar(w * 0.14, 56, w * 0.72, h, NSColor.white, 2)
            bar(w * 0.2, 86, w * 0.4, 16, ink.withAlphaComponent(0.75))
            for i in 0..<14 { bar(w * 0.2, 124 + CGFloat(i) * 20, w * (0.6 - CGFloat(i % 4) * 0.05), 7, ink.withAlphaComponent(0.2)) }
        case .sheet:
            bar(0, 36, w, 26, rgb(0x1F9D55), 0)
            let rows = Int((h - 62) / 24), cols = 6
            for row in 0..<rows { for c in 0..<cols {
                let cw = w / CGFloat(cols)
                bar(CGFloat(c) * cw + 10, 72 + CGFloat(row) * 24, cw - 30 - CGFloat((row + c) % 3) * 14, 8,
                    ink.withAlphaComponent(row == 0 ? 0.5 : 0.16))
            } }
            for i in 0..<5 { bar(w * 0.55 + CGFloat(i) * 26, h - 30 - CGFloat(20 + i * 22), 18, CGFloat(20 + i * 22), rgb(0x1F9D55, 0.8), 3) }
        }
        return true
    }
}

struct Sample {
    let bundleID: String, title: String, size: NSSize, style: Style
}

let samples: [Sample] = [
    Sample(bundleID: "com.apple.Safari", title: "Trip planning", size: NSSize(width: 1280, height: 800), style: .browser),
    Sample(bundleID: "com.apple.finder", title: "Documents", size: NSSize(width: 1000, height: 640), style: .files),
    Sample(bundleID: "com.apple.dt.Xcode", title: "Switcher.swift", size: NSSize(width: 1440, height: 900), style: .code),
    Sample(bundleID: "com.apple.mail", title: "Inbox", size: NSSize(width: 1100, height: 720), style: .mail),
    Sample(bundleID: "com.apple.iWork.Numbers", title: "Budget 2026", size: NSSize(width: 900, height: 620), style: .sheet),
    Sample(bundleID: "com.apple.TextEdit", title: "Meeting notes", size: NSSize(width: 700, height: 880), style: .document),
]

func windowInfo(_ s: Sample) -> WindowInfo {
    let app = NSRunningApplication.runningApplications(withBundleIdentifier: s.bundleID).first ?? .current
    return WindowInfo(id: 0, element: AXUIElementCreateSystemWide(), app: app, title: s.title, minimized: false, size: s.size)
}

// MARK: Scene

final class Desktop: NSView {
    var windows: [(NSRect, NSImage)] = []
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSGradient(colors: [rgb(0x7FB4FF), rgb(0x4D63E6), rgb(0x2B1F8F)])!.draw(in: bounds, angle: 55)
        NSColor.white.withAlphaComponent(0.22).setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 26).fill()
        for (rect, image) in windows {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
            shadow.shadowBlurRadius = 30
            shadow.shadowOffset = NSSize(width: 0, height: -12)
            NSGraphicsContext.saveGraphicsState()
            shadow.set()
            image.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}

/// The dark rounded backdrop the real overlay gets from the system blur.
func hud(frame: NSRect) -> NSView {
    let v = NSView(frame: frame)
    v.wantsLayer = true
    v.layer?.backgroundColor = rgb(0x1B1C22, 0.95).cgColor
    v.layer?.cornerRadius = 18
    v.appearance = NSAppearance(named: .darkAqua)
    return v
}

/// Lays the real cells into `panel` (bottom-left origin), returning the grid's size.
func addCells(_ infos: [WindowInfo], thumbs: [NSImage], bundleIDs: [String], to panel: NSView, layout l: Switcher.Layout,
              origin: NSPoint, selected: Int) {
    for (i, w) in infos.enumerated() {
        let f = l.frames[i]
        let cell = WindowCell(frame: NSRect(x: origin.x + f.minX, y: origin.y + l.size.height - f.maxY,
                                            width: f.width, height: f.height),
                              index: i, window: w, thumbnail: thumbs[i], scale: l.scale)
        cell.isSelected = (i == selected)
        // The cell shows the running app's icon; the sample apps need not be running, so set it here.
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIDs[i])
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview"),
           let icon = cell.subviews.compactMap({ $0 as? NSImageView }).first {
            icon.image = NSWorkspace.shared.icon(forFile: url.path)
        }
        panel.addSubview(cell)
    }
}

func render(_ root: NSView, to path: String) {
    let window = NSWindow(contentRect: root.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = root
    root.layoutSubtreeIfNeeded()
    root.display()
    let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
    root.cacheDisplay(in: root.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("wrote", path)
}

_ = NSApplication.shared
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
let W: CGFloat = 1440, H: CGFloat = 900
let infos = samples.map(windowInfo)
let thumbs = samples.map { mockWindow($0.size, $0.style) }

// 1. The Command+Tab switcher over a desktop.
do {
    let root = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))
    let desk = Desktop(frame: root.bounds)
    desk.windows = [(NSRect(x: 90, y: 90, width: 820, height: 560), thumbs[2]),
                    (NSRect(x: 620, y: 240, width: 720, height: 520), thumbs[0])]
    root.addSubview(desk)

    let l = Switcher.fittedLayout(infos, maxWidth: W * 0.92, maxHeight: H * 0.9)
    let footer: CGFloat = 20
    let panel = hud(frame: NSRect(x: (W - l.size.width) / 2, y: (H - l.size.height - footer) / 2,
                                  width: l.size.width, height: l.size.height + footer))
    addCells(infos, thumbs: thumbs, bundleIDs: samples.map(\.bundleID), to: panel, layout: l, origin: NSPoint(x: 0, y: footer), selected: 1)
    let hint = NSTextField(labelWithString: "Q  quit app      ⇧Q  quit all apps      Esc  cancel")
    hint.font = .systemFont(ofSize: 11, weight: .medium)
    hint.textColor = NSColor.white.withAlphaComponent(0.5)
    hint.alignment = .center
    hint.frame = NSRect(x: 12, y: 11, width: l.size.width - 24, height: 15)
    panel.addSubview(hint)
    root.addSubview(panel)
    render(root, to: out + "/switcher.png")
}

// 2. A window snapped left, with the picker offering the others for the right half.
do {
    let root = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))
    let desk = Desktop(frame: root.bounds)
    let half = NSRect(x: 0, y: 26, width: W / 2, height: H - 26)
    desk.windows = [(half, mockWindow(half.size, .browser))]
    root.addSubview(desk)

    let others = Array(infos[1...4]), otherThumbs = Array(thumbs[1...4])
    let area = NSRect(x: W / 2, y: 0, width: W / 2, height: H - 26).insetBy(dx: 8, dy: 8)
    let l = Switcher.fittedLayout(others, maxWidth: area.width, maxHeight: area.height)
    let panel = hud(frame: area)
    addCells(others, thumbs: otherThumbs, bundleIDs: samples[1...4].map(\.bundleID), to: panel, layout: l,
             origin: NSPoint(x: (area.width - l.size.width) / 2, y: (area.height - l.size.height) / 2), selected: 0)
    root.addSubview(panel)
    render(root, to: out + "/snapping.png")
}
