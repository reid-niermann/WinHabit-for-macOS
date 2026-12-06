import Cocoa

/// Background that reports clicks landing on empty space (between thumbnails).
private final class AssistBackground: NSVisualEffectView {
    var onEmptyClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) { onEmptyClick?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// After a window is snapped to one half, offers the other open windows in the empty half.
/// Picking one snaps it there; Esc, clicking elsewhere or any other key dismisses the offer.
final class SnapAssist {
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "snapAssist") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "snapAssist") }
    }

    /// Read by the event tap to decide whether plain arrow/Return/Esc keys belong to us.
    private(set) var isActive = false

    private var windows: [WindowInfo] = []
    private var cells: [WindowCell] = []
    private var rows: [[Int]] = []
    private var rowOf: [Int] = []
    private var selected = 0
    private var onChoose: ((WindowInfo) -> Void)?
    private var clickMonitor: Any?
    private var appObserver: NSObjectProtocol?
    private var token = 0
    private let maxChoices = 12

    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .popUpMenu
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.acceptsMouseMovedEvents = true
        p.animationBehavior = .none
        p.collectionBehavior = [.fullScreenAuxiliary, .transient]
        return p
    }()

    /// `area` is the empty half, in the top-left-origin coordinates accessibility uses.
    func show(in area: CGRect, excluding: CGWindowID, onChoose: @escaping (WindowInfo) -> Void) {
        let candidates = Array(WindowStore.shared.windows.filter {
            !$0.appOnly && !$0.minimized && !$0.app.isHidden && $0.id != excluding
        }.prefix(maxChoices))
        guard !candidates.isEmpty, let primary = NSScreen.screens.first else { dismiss(); return }

        let frame = NSRect(x: area.minX, y: primary.frame.maxY - area.maxY,
                           width: area.width, height: area.height).insetBy(dx: 8, dy: 8)
        let l = Switcher.fittedLayout(candidates, maxWidth: frame.width, maxHeight: frame.height)

        let bg = AssistBackground(frame: NSRect(origin: .zero, size: frame.size))
        Switcher.style(bg)
        bg.onEmptyClick = { [weak self] in self?.dismiss() }

        windows = candidates
        rows = l.rows
        rowOf = [Int](repeating: 0, count: candidates.count)
        for (r, row) in l.rows.enumerated() { for i in row { rowOf[i] = r } }
        selected = 0
        self.onChoose = onChoose
        token += 1
        let mine = token

        // The grid is centred in the empty half.
        let ox = (frame.width - l.size.width) / 2
        let oy = (frame.height - l.size.height) / 2
        cells = []
        for (i, w) in candidates.enumerated() {
            let f = l.frames[i]
            let cell = WindowCell(frame: NSRect(x: ox + f.minX, y: frame.height - oy - f.maxY,
                                                width: f.width, height: f.height),
                                  index: i, window: w, thumbnail: Thumbnails.shared.cache[w.id], scale: l.scale)
            cell.onHover = { [weak self] i in self?.select(i) }
            cell.onClick = { [weak self] i in self?.select(i); self?.choose() }
            cell.isSelected = (i == 0)
            bg.addSubview(cell)
            cells.append(cell)
        }

        panel.contentView = bg
        panel.setFrame(frame, display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        isActive = true

        Thumbnails.shared.load(for: candidates) { [weak self] wid, image in
            guard let self, self.token == mine, self.isActive else { return }
            self.cells.first { $0.index < self.windows.count && self.windows[$0.index].id == wid }?.setThumbnail(image)
        }

        // Clicking anywhere else, or switching apps some other way, withdraws the offer.
        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.dismiss()
            }
        }
        if appObserver == nil {
            appObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.dismiss() }
        }
    }

    func step(_ delta: Int) {
        guard isActive, !windows.isEmpty else { return }
        select((selected + delta + windows.count) % windows.count)
    }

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

    func choose() {
        guard isActive, selected < windows.count else { return }
        let w = windows[selected]
        let action = onChoose
        dismiss()
        action?(w)
    }

    func dismiss() {
        guard isActive || panel.isVisible else { return }
        isActive = false
        windows = []
        cells = []
        rows = []
        rowOf = []
        onChoose = nil
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
        if let o = appObserver { NSWorkspace.shared.notificationCenter.removeObserver(o); appObserver = nil }
        guard panel.isVisible else { return }
        let mine = token
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.1
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.token == mine, !self.isActive else { return }
            self.panel.orderOut(nil)
        })
    }
}
