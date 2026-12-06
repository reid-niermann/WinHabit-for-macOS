import Cocoa
import ApplicationServices

private let axObserverCallback: AXObserverCallback = { _, element, notification, _ in
    WindowStore.shared.axEvent(element, notification as String)
}

/// Keeps the window list ready so opening the switcher costs no round trips to other apps.
/// The list is rebuilt on a background queue whenever something relevant happens (an app or
/// window gains focus, opens, closes, hides, the desktop changes, Command is pressed) and
/// ordered by how recently each window was used.
/// All state is touched on the main thread only; enumeration runs on `queue`.
final class WindowStore {
    static let shared = WindowStore()

    /// Most recently used first; minimized/hidden windows, then apps on other desktops, last.
    private(set) var windows: [WindowInfo] = []
    private(set) var loaded = false
    var onChange: (() -> Void)?

    private var raw: [WindowInfo] = []
    private var rank: [CGWindowID: Int] = [:]
    private var mru: [CGWindowID] = []
    private var focusSeq = 0
    private let queue = DispatchQueue(label: "local.winhabit.windows", qos: .userInteractive)
    private var refreshing = false
    private var pending = false
    private var debounce: DispatchWorkItem?
    private var observers: [pid_t: AXObserver] = [:]
    private var started = false
    private var lastRefresh = Date.distantPast

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification,
                     NSWorkspace.activeSpaceDidChangeNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refreshSoon() }
        }
        nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            // A just-launched app is often not ready to be observed yet.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.observe(app); self?.refreshSoon() }
            self?.refreshSoon()
        }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            if let obs = self.observers.removeValue(forKey: app.processIdentifier) {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
            }
            self.refreshSoon()
        }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular { observe(app) }
        refresh()
    }

    // MARK: Refreshing

    /// Rebuild in the background. Calls made while one is running are folded into one follow-up.
    func refresh() {
        if refreshing { pending = true; return }
        refreshing = true
        let seq = focusSeq
        queue.async {
            let snap = WindowList.snapshot()
            DispatchQueue.main.async {
                self.apply(snap, focusSeqAtStart: seq)
                self.lastRefresh = Date()
                self.refreshing = false
                if self.pending { self.pending = false; self.refresh() }
            }
        }
    }

    /// For frequent triggers (every press of Command): skip if the list was rebuilt a moment ago.
    func refreshIfStale() {
        if Date().timeIntervalSince(lastRefresh) > 0.3 { refresh() }
    }

    func refreshSoon() {
        debounce?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.refresh() }
        debounce = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: item)
    }

    /// Only for the very first use, before any background refresh has finished.
    func loadNow() {
        apply(WindowList.snapshot(), focusSeqAtStart: focusSeq)
    }

    /// Record that a window was just brought to the front (by us or seen through an event).
    func noteFocused(_ id: CGWindowID) {
        guard id != 0 else { return }
        focusSeq += 1
        bump(id)
        resort()
    }

    private func bump(_ id: CGWindowID) {
        guard id != 0 else { return }
        mru.removeAll { $0 == id }
        mru.insert(id, at: 0)
    }

    private func apply(_ snap: WindowList.Snapshot, focusSeqAtStart: Int) {
        raw = snap.windows
        rank = snap.rank
        loaded = true
        let ids = Set(raw.map { $0.id })
        mru.removeAll { !ids.contains($0) }
        // If a focus change was recorded while this snapshot was being taken, the snapshot's
        // idea of the focused window is older than ours.
        if focusSeqAtStart == focusSeq, let f = snap.focusedID, ids.contains(f) { bump(f) }
        resort()
    }

    private func resort() {
        var mruIndex: [CGWindowID: Int] = [:]
        for (i, id) in mru.enumerated() { mruIndex[id] = i }
        func key(_ w: WindowInfo) -> (Int, Int) {
            if w.appOnly { return (2, 0) }
            if w.minimized || w.app.isHidden { return (1, 0) }
            // Windows never seen focused fall back to front-to-back stacking order.
            return (0, mruIndex[w.id] ?? (100_000 + (rank[w.id] ?? 99_999)))
        }
        let sorted = raw.enumerated().sorted { a, b in
            let (ka, kb) = (key(a.element), key(b.element))
            return ka != kb ? ka < kb : a.offset < b.offset
        }.map { $0.element }

        let changed = sorted.count != windows.count || zip(sorted, windows).contains {
            $0.key != $1.key || $0.title != $1.title || $0.minimized != $1.minimized
        }
        windows = sorted
        if changed { onChange?() }
    }

    // MARK: Accessibility events

    private func observe(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard pid != getpid(), app.activationPolicy == .regular, observers[pid] == nil else { return }
        // Registration talks to the app, so it happens off the main thread in case the app is frozen.
        queue.async {
            var created: AXObserver?
            guard AXObserverCreate(pid, axObserverCallback, &created) == .success, let obs = created else { return }
            let axApp = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(axApp, 0.5)
            for name in [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification,
                         kAXMainWindowChangedNotification, kAXWindowMiniaturizedNotification,
                         kAXWindowDeminiaturizedNotification] {
                AXObserverAddNotification(obs, axApp, name as CFString, nil)
            }
            DispatchQueue.main.async {
                guard self.observers[pid] == nil, !app.isTerminated else { return }
                self.observers[pid] = obs
                CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
            }
        }
    }

    fileprivate func axEvent(_ element: AXUIElement, _ notification: String) {
        if notification == kAXFocusedWindowChangedNotification || notification == kAXMainWindowChangedNotification {
            var pid: pid_t = 0
            AXUIElementGetPid(element, &pid)
            if pid == NSWorkspace.shared.frontmostApplication?.processIdentifier, let id = AX.windowID(element) {
                noteFocused(id)
            }
        }
        refreshSoon()
    }
}
