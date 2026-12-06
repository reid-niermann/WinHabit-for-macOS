import Cocoa
import ScreenCaptureKit

// MARK: - Cell

/// Cell metrics at scale 1. The thumbnail height is fixed; the width follows the window's shape.
enum CellMetrics {
    static let pad: CGFloat = 8
    static let headerH: CGFloat = 24
    static let headerGap: CGFloat = 6
    static let thumbH: CGFloat = 150
    static let minThumbW: CGFloat = 110
    static let maxThumbW: CGFloat = 300
    static var cellH: CGFloat { 2 * pad + headerH + headerGap + thumbH }

    static func thumbWidth(for size: CGSize?) -> CGFloat {
        guard let size, size.width > 1, size.height > 1 else { return thumbH * 1.5 }
        return max(minThumbW, min(maxThumbW, thumbH * size.width / size.height))
    }
}

final class WindowCell: NSView {
    let index: Int
    var onHover: ((Int) -> Void)?
    var onClick: ((Int) -> Void)?
    private let thumb = NSImageView()
    private let bigIcon = NSImageView()
    private let backing = NSView()
    private let thumbFrame: NSRect
    private let scale: CGFloat
    private let dimmed: Bool
    private var area: NSTrackingArea?

    var isSelected = false { didSet { updateSelection() } }

    init(frame: NSRect, index: Int, window: WindowInfo, thumbnail: NSImage?, scale: CGFloat) {
        self.index = index
        self.scale = scale
        self.dimmed = window.minimized || (window.app.isHidden && !window.appOnly)
        let pad = CellMetrics.pad * scale
        let headerH = CellMetrics.headerH * scale
        self.thumbFrame = NSRect(x: pad, y: pad, width: frame.width - 2 * pad, height: CellMetrics.thumbH * scale)
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10 * scale
        layer?.borderColor = NSColor.controlAccentColor.cgColor

        let iconSize = 20 * scale
        let icon = NSImageView(frame: NSRect(x: pad, y: bounds.height - pad - headerH + (headerH - iconSize) / 2,
                                             width: iconSize, height: iconSize))
        icon.image = window.app.icon
        icon.imageScaling = .scaleProportionallyUpOrDown
        addSubview(icon)

        let label = NSTextField(labelWithString: window.title)
        label.font = .systemFont(ofSize: max(10, 13 * scale), weight: .medium)
        label.textColor = dimmed ? NSColor.white.withAlphaComponent(0.6) : .white
        label.lineBreakMode = .byTruncatingTail
        let lh = label.intrinsicContentSize.height
        label.frame = NSRect(x: pad + iconSize + 6 * scale,
                             y: bounds.height - pad - headerH + (headerH - lh) / 2,
                             width: bounds.width - 2 * pad - iconSize - 6 * scale, height: lh)
        addSubview(label)

        // Placeholder shown until (or instead of) a live thumbnail.
        backing.frame = thumbFrame
        backing.wantsLayer = true
        backing.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.25).cgColor
        backing.layer?.cornerRadius = 6 * scale
        addSubview(backing)

        let big = min(thumbFrame.width, thumbFrame.height) * 0.55
        bigIcon.frame = NSRect(x: thumbFrame.midX - big / 2, y: thumbFrame.midY - big / 2, width: big, height: big)
        bigIcon.image = window.app.icon
        bigIcon.imageScaling = .scaleProportionallyUpOrDown
        bigIcon.alphaValue = dimmed ? 0.5 : 1
        addSubview(bigIcon)

        thumb.imageScaling = .scaleAxesIndependently
        thumb.wantsLayer = true
        thumb.layer?.cornerRadius = 6 * scale
        thumb.layer?.masksToBounds = true
        thumb.alphaValue = dimmed ? 0.45 : 1
        thumb.isHidden = true
        addSubview(thumb)

        // Badge for windows that are not currently on screen.
        if dimmed {
            let name = window.minimized ? "minus.circle.fill" : "eye.slash.circle.fill"
            let size = 26 * scale
            // In the corner, so it doesn't cover the app icon when there is no thumbnail.
            let badge = NSImageView(frame: NSRect(x: thumbFrame.maxX - size - 6 * scale, y: thumbFrame.minY + 6 * scale,
                                                  width: size, height: size))
            let cfg = NSImage.SymbolConfiguration(pointSize: size * 0.85, weight: .regular)
                .applying(.init(paletteColors: [.white, NSColor.black.withAlphaComponent(0.55)]))
            badge.image = NSImage(systemSymbolName: name,
                                  accessibilityDescription: window.minimized ? "Minimized" : "Hidden")?
                .withSymbolConfiguration(cfg)
            badge.imageScaling = .scaleProportionallyUpOrDown
            addSubview(badge)
        }

        if let thumbnail { setThumbnail(thumbnail) }
    }

    required init?(coder: NSCoder) { fatalError() }

    func setThumbnail(_ image: NSImage) {
        // Fit the image view exactly to the picture so the rounded corners land on its edges.
        let s = image.size
        guard s.width > 0, s.height > 0 else { return }
        let k = min(thumbFrame.width / s.width, thumbFrame.height / s.height)
        let w = s.width * k, h = s.height * k
        thumb.frame = NSRect(x: thumbFrame.midX - w / 2, y: thumbFrame.midY - h / 2, width: w, height: h)
        thumb.image = image
        thumb.isHidden = false
        bigIcon.isHidden = true
        backing.isHidden = true
    }

    private func updateSelection() {
        layer?.backgroundColor = isSelected ? NSColor.white.withAlphaComponent(0.14).cgColor : NSColor.clear.cgColor
        layer?.borderWidth = isSelected ? max(2, 3 * scale) : 0
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        // mouseMoved only: a cell that merely appears under a resting pointer must not steal selection.
        let a = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a)
        area = a
    }

    override func mouseMoved(with event: NSEvent) { onHover?(index) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        onClick?(index)
    }
}

// MARK: - Switcher

final class Switcher {
    /// True from the first Command+Tab until Command is released. Read by the event tap.
    private(set) var isActive = false

    private var windows: [WindowInfo] = []
    private var cells: [WindowCell] = []
    private var rowOf: [Int] = []
    private var rows: [[Int]] = []
    private var selected = 0
    private var generation = 0
    private var presentToken = 0
    private var showTimer: Timer?
    private var releaseTimer: Timer?
    private var presented = false
    private var lastCommit: (key: String, at: Date)?
    private let store = WindowStore.shared

    init() {
        store.onChange = { [weak self] in self?.storeChanged() }
    }

    private let fade: TimeInterval = 0.1

    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .popUpMenu
        p.hasShadow = false   // the shadow draws a pale rim around the rounded corners
        p.hidesOnDeactivate = false
        p.acceptsMouseMovedEvents = true
        p.animationBehavior = .none
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        return p
    }()

    /// Called synchronously from the event tap so following key events are routed here.
    func activate() { isActive = true }

    func begin(backward: Bool) {
        guard isActive else { return }
        // The list is kept ready in the background, so this costs nothing. A refresh was already
        // started when Command went down; if it changes anything, storeChanged() updates us.
        if !store.loaded { store.loadNow() }
        windows = store.windows
        guard !windows.isEmpty else { isActive = false; return }
        generation += 1
        presented = false

        // Like Windows: one tap goes to the previous window.
        let frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var firstIsCurrent = windows[0].app.processIdentifier == frontPid && !windows[0].minimized
        // Right after a switch the system may not have caught up yet; trust what we just did.
        if let c = lastCommit, c.key == windows[0].key, Date().timeIntervalSince(c.at) < 0.5 { firstIsCurrent = true }
        if backward {
            selected = windows.count - 1
        } else {
            selected = (firstIsCurrent && windows.count > 1) ? 1 : 0
        }

        // Short delay so a quick tap switches without flashing the overlay.
        showTimer?.invalidate()
        let t = Timer(timeInterval: 0.05, repeats: false) { [weak self] _ in self?.present() }
        RunLoop.main.add(t, forMode: .common)
        showTimer = t

        // Safety net: if the key-up for Command was missed (macOS can pause the keyboard hook),
        // notice that it is no longer held and switch anyway instead of leaving the overlay stuck.
        releaseTimer?.invalidate()
        let rt = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            if !CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand) { self?.commit() }
        }
        RunLoop.main.add(rt, forMode: .common)
        releaseTimer = rt
    }

    func step(_ delta: Int) {
        guard isActive, !windows.isEmpty else { return }
        select((selected + delta + windows.count) % windows.count)
    }

    /// Up/down: nearest cell horizontally in the neighbouring row (rows have uneven cell widths).
    func stepRow(_ delta: Int) {
        guard isActive, selected < rowOf.count, selected < cells.count else { return }
        let r = rowOf[selected] + delta
        guard r >= 0, r < rows.count else { return }
        let x = cells[selected].frame.midX
        if let best = rows[r].min(by: { abs(cells[$0].frame.midX - x) < abs(cells[$1].frame.midX - x) }) {
            select(best)
        }
    }

    func select(_ i: Int) {
        guard i >= 0, i < windows.count else { return }
        selected = i
        for c in cells { c.isSelected = (c.index == i) }
    }

    func commit() {
        guard isActive else { return }
        let target = selected < windows.count ? windows[selected] : nil
        // Take a fresh picture of the window being left while it is still in front,
        // so its thumbnail is current next time.
        if let leaving = windows.first, leaving.key != target?.key { loadThumbnails(for: [leaving]) }
        dismiss()
        if let target {
            lastCommit = (target.key, Date())
            store.noteFocused(target.id)
            WindowFocus.focus(target)
        }
    }

    /// The background list changed while the switcher is open (it was briefly out of date).
    private func storeChanged() {
        guard isActive else { return }
        let fresh = store.windows
        guard !fresh.isEmpty else { dismiss(); return }
        let sameOrder = fresh.count == windows.count && zip(fresh, windows).allSatisfy { $0.key == $1.key }
        let selectedKey = selected < windows.count ? windows[selected].key : nil
        windows = fresh
        if sameOrder && !presented { return }
        if let k = selectedKey, let i = fresh.firstIndex(where: { $0.key == k }) {
            selected = i
        } else {
            selected = min(selected, fresh.count - 1)
        }
        if presented { present() }
    }

    // MARK: Quitting apps from the switcher

    /// Q: ask the selected window's app to quit (it can still prompt to save). The switcher
    /// stays open and drops the app's windows once it has gone.
    func quitSelectedApp() {
        guard isActive, selected < windows.count else { return }
        let app = windows[selected].app
        if !app.terminate() { NSSound.beep() }
        store.refreshSoon()
    }

    /// Shift+Q: offer to quit every app. Always asks first, because this can lose unsaved work.
    func confirmQuitAll() {
        guard isActive else { return }
        dismiss()
        let me = getpid()
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != me && $0.bundleIdentifier != "com.apple.finder"
        }
        guard !apps.isEmpty else { return }
        let names = apps.compactMap { $0.localizedName }.sorted().joined(separator: ", ")

        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = apps.count == 1 ? "Quit 1 app?" : "Quit all \(apps.count) apps?"
        a.informativeText = "\(names).\n\nQuit All lets each app ask about unsaved changes. "
            + "Force Quit All closes them immediately and unsaved changes are lost. Finder stays open."
        a.addButton(withTitle: "Quit All")
        a.addButton(withTitle: "Cancel")
        let force = a.addButton(withTitle: "Force Quit All")
        force.hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        switch a.runModal() {
        case .alertFirstButtonReturn:  for app in apps { app.terminate() }
        case .alertThirdButtonReturn:  for app in apps { app.forceTerminate() }
        default:                       break
        }
        store.refreshSoon()
    }

    func cancel() {
        guard isActive else { return }
        dismiss()
    }

    private func dismiss() {
        isActive = false
        showTimer?.invalidate()
        showTimer = nil
        releaseTimer?.invalidate()
        releaseTimer = nil
        cells = []
        rows = []
        rowOf = []
        windows = []
        presented = false
        guard panel.isVisible else { return }
        let token = presentToken
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = fade
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            // Skip if the overlay was shown again while this fade was running.
            guard let self, self.presentToken == token, !self.isActive else { return }
            self.panel.orderOut(nil)
        })
    }

    // MARK: Presentation

    struct Layout {
        var frames: [NSRect] = []     // origin from the top-left of the panel
        var rows: [[Int]] = []
        var size = NSSize.zero
        var scale: CGFloat = 1
    }

    /// Largest layout (down to 40% size) whose rows fit the given area.
    static func fittedLayout(_ windows: [WindowInfo], maxWidth: CGFloat, maxHeight: CGFloat) -> Layout {
        var scale: CGFloat = 1
        var l = layout(windows, scale: scale, maxWidth: maxWidth)
        while (l.size.height > maxHeight || l.size.width > maxWidth) && scale > 0.4 {
            scale -= 0.1
            l = layout(windows, scale: scale, maxWidth: maxWidth)
        }
        return l
    }

    /// Dark blurred backdrop with cleanly rounded corners.
    static func style(_ bg: NSVisualEffectView) {
        bg.material = .hudWindow
        bg.blendingMode = .behindWindow
        bg.state = .active
        bg.appearance = NSAppearance(named: .vibrantDark)
        // A mask image is the only way to round a behind-window blur cleanly; a layer
        // corner radius leaves light square corners poking out behind the curve.
        let r: CGFloat = 18
        let mask = NSImage(size: NSSize(width: r * 2 + 1, height: r * 2 + 1), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        mask.resizingMode = .stretch
        bg.maskImage = mask
    }

    static func layout(_ windows: [WindowInfo], scale: CGFloat, maxWidth: CGFloat) -> Layout {
        let outer: CGFloat = 16, gap: CGFloat = 6
        let cellH = CellMetrics.cellH * scale
        let widths = windows.map { CellMetrics.thumbWidth(for: $0.appOnly ? CGSize(width: 3, height: 2) : $0.size) * scale
            + 2 * CellMetrics.pad * scale }

        var rows: [[Int]] = [[]]
        var rowWidths: [CGFloat] = [0]
        for (i, w) in widths.enumerated() {
            let extra = rows[rows.count - 1].isEmpty ? w : w + gap
            if !rows[rows.count - 1].isEmpty && rowWidths[rowWidths.count - 1] + extra > maxWidth - 2 * outer {
                rows.append([i]); rowWidths.append(w)
            } else {
                rows[rows.count - 1].append(i); rowWidths[rowWidths.count - 1] += extra
            }
        }

        let width = (rowWidths.max() ?? 0) + 2 * outer
        let height = CGFloat(rows.count) * cellH + CGFloat(rows.count - 1) * gap + 2 * outer
        var frames = [NSRect](repeating: .zero, count: widths.count)
        for (r, row) in rows.enumerated() {
            var x = (width - rowWidths[r]) / 2     // centre each row
            let top = outer + CGFloat(r) * (cellH + gap)
            for i in row {
                frames[i] = NSRect(x: x, y: top, width: widths[i], height: cellH)
                x += widths[i] + gap
            }
        }
        return Layout(frames: frames, rows: rows, size: NSSize(width: width, height: height), scale: scale)
    }

    private func present() {
        guard isActive, !windows.isEmpty else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
        let avail = screen.visibleFrame

        // Shrink cells until every window fits on this screen.
        let l = Switcher.fittedLayout(windows, maxWidth: avail.width * 0.92, maxHeight: avail.height * 0.9)
        let scale = l.scale
        rows = l.rows
        rowOf = [Int](repeating: 0, count: windows.count)
        for (r, row) in l.rows.enumerated() { for i in row { rowOf[i] = r } }

        // Room under the grid for a one-line key hint.
        let footer: CGFloat = 20
        let bg = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: l.size.width, height: l.size.height + footer))
        Switcher.style(bg)

        cells = []
        for (i, w) in windows.enumerated() {
            let f = l.frames[i]
            let cell = WindowCell(frame: NSRect(x: f.minX, y: footer + l.size.height - f.maxY, width: f.width, height: f.height),
                                  index: i, window: w, thumbnail: Thumbnails.shared.cache[w.id], scale: scale)
            cell.onHover = { [weak self] i in self?.select(i) }
            cell.onClick = { [weak self] i in self?.select(i); self?.commit() }
            cell.isSelected = (i == selected)
            bg.addSubview(cell)
            cells.append(cell)
        }

        presentToken += 1
        panel.contentView = bg
        let hint = NSTextField(labelWithString: "Q  quit app      ⇧Q  quit all apps      Esc  cancel")
        hint.font = .systemFont(ofSize: 11, weight: .medium)
        hint.textColor = NSColor.white.withAlphaComponent(0.5)
        hint.alignment = .center
        hint.lineBreakMode = .byTruncatingTail
        hint.frame = NSRect(x: 12, y: 11, width: l.size.width - 24, height: 15)
        bg.addSubview(hint)

        let total = NSSize(width: l.size.width, height: l.size.height + footer)
        panel.setFrame(NSRect(x: avail.midX - total.width / 2, y: avail.midY - total.height / 2,
                              width: total.width, height: total.height), display: true)
        // Appears at once (no fade-in) so it feels immediate; only the dismissal fades.
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        let firstShow = !presented
        presented = true

        // Nearest to the selection first, so what you are looking at sharpens soonest.
        if firstShow {
            let order = windows.indices.sorted { abs($0 - selected) < abs($1 - selected) }
            loadThumbnails(for: order.map { windows[$0] })
        }
    }

    // MARK: Thumbnails

    private func loadThumbnails(for list: [WindowInfo]) {
        let gen = generation
        Thumbnails.shared.load(for: list) { [weak self] wid, image in
            guard let self, self.generation == gen else { return }
            self.cells.first { $0.index < self.windows.count && self.windows[$0.index].id == wid }?
                .setThumbnail(image)
        }
    }
}

// MARK: - Thumbnails

/// Window pictures shared by the switcher and the snap picker. Main thread only.
final class Thumbnails {
    static let shared = Thumbnails()
    private(set) var cache: [CGWindowID: NSImage] = [:]
    private var scCache: [CGWindowID: SCWindow] = [:]

    /// Captures each window and calls `onImage` on the main thread as pictures arrive.
    func load(for list: [WindowInfo], onImage: @escaping (CGWindowID, NSImage) -> Void) {
        guard CGPreflightScreenCaptureAccess() else { return }
        // Drop pictures of windows that have closed, so the cache never outgrows what is open.
        if WindowStore.shared.loaded {
            let open = Set(WindowStore.shared.windows.map { $0.id })
            cache = cache.filter { open.contains($0.key) }
        }
        // Minimized windows capture as blank, so they keep the picture taken before minimizing.
        let targets = list.filter { !$0.minimized && !$0.appOnly }.map { (id: $0.id, size: $0.size) }
        guard !targets.isEmpty else { return }
        let known = scCache
        // Pixels actually needed by the largest cell on a Retina display.
        let maxW = CellMetrics.maxThumbW * 2, maxH = CellMetrics.thumbH * 2

        Task { [weak self] in
            // Asking the system for every capturable window is the slow part, so the answer is
            // reused until a window turns up that it doesn't cover.
            var lookup = known
            var requeried = false
            if !targets.allSatisfy({ lookup[$0.id] != nil }) {
                guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                else { return }
                var found: [CGWindowID: SCWindow] = [:]
                for w in content.windows { found[w.windowID] = w }
                lookup = found
                requeried = true
            }
            let byID = lookup

            await withTaskGroup(of: Void.self) { group in
                for t in targets {
                    guard let sc = byID[t.id] else { continue }
                    let size = t.size ?? sc.frame.size
                    guard size.width > 1, size.height > 1 else { continue }
                    let wid = t.id
                    group.addTask { [weak self] in
                        let cfg = SCStreamConfiguration()
                        let s = min(1.0, maxW / size.width, maxH / size.height)
                        cfg.width = max(1, Int(size.width * s))
                        cfg.height = max(1, Int(size.height * s))
                        cfg.showsCursor = false
                        cfg.ignoreShadowsSingleWindow = true
                        let filter = SCContentFilter(desktopIndependentWindow: sc)
                        guard let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter,
                                                                                   configuration: cfg)
                        else { return }
                        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                        await MainActor.run { [weak self] in
                            guard let self else { return }
                            self.cache[wid] = image
                            onImage(wid, image)
                        }
                    }
                }
            }
            if requeried {
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.scCache = byID
                    // Forget thumbnails of windows that no longer exist.
                    self.cache = self.cache.filter { byID[$0.key] != nil }
                }
            }
        }
    }
}
