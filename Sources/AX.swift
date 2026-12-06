import Cocoa
import ApplicationServices

// Maps an accessibility window element to its window-server ID.
@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ wid: UnsafeMutablePointer<CGWindowID>) -> AXError

enum AX {
    static func value<T>(_ el: AXUIElement, _ attr: String) -> T? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success else { return nil }
        return v as? T
    }

    static func element(_ el: AXUIElement, _ attr: String) -> AXUIElement? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success, let v,
              CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    static func windowID(_ el: AXUIElement) -> CGWindowID? {
        var wid: CGWindowID = 0
        guard _AXUIElementGetWindow(el, &wid) == .success, wid != 0 else { return nil }
        return wid
    }

    /// Window frame in global top-left-origin coordinates.
    static func frame(_ el: AXUIElement) -> CGRect? {
        var p: CFTypeRef?, s: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &p) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &s) == .success,
              let p, let s,
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &pt), AXValueGetValue(s as! AXValue, .cgSize, &sz) else { return nil }
        // These numbers come from another app, so don't trust them to be sane.
        let limit: CGFloat = 100_000
        guard [pt.x, pt.y, sz.width, sz.height].allSatisfy({ $0.isFinite && abs($0) < limit }),
              sz.width >= 0, sz.height >= 0 else { return nil }
        return CGRect(origin: pt, size: sz)
    }

    static func setFrame(_ el: AXUIElement, _ rect: CGRect) {
        var pt = rect.origin, sz = rect.size
        guard let pv = AXValueCreate(.cgPoint, &pt), let sv = AXValueCreate(.cgSize, &sz) else { return }
        // Size, then position, then size again: the first resize can be clamped
        // by the screen the window is leaving.
        AXUIElementSetAttributeValue(el, kAXSizeAttribute as CFString, sv)
        AXUIElementSetAttributeValue(el, kAXPositionAttribute as CFString, pv)
        AXUIElementSetAttributeValue(el, kAXSizeAttribute as CFString, sv)
    }

    static func setPosition(_ el: AXUIElement, _ point: CGPoint) {
        var pt = point
        guard let pv = AXValueCreate(.cgPoint, &pt) else { return }
        AXUIElementSetAttributeValue(el, kAXPositionAttribute as CFString, pv)
    }

    static func setBool(_ el: AXUIElement, _ attr: String, _ value: Bool) {
        AXUIElementSetAttributeValue(el, attr as CFString, value ? kCFBooleanTrue : kCFBooleanFalse)
    }

    static func focusedWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(axApp, 0.3)
        return element(axApp, kAXFocusedWindowAttribute) ?? element(axApp, kAXMainWindowAttribute)
    }
}

// MARK: - Bringing another app's window to the front

/// Uses the window server's own "front process" call when it is available,
/// because NSRunningApplication.activate is unreliable from a background app.
enum WindowFocus {
    private typealias GetPSN = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> Int32
    private typealias SetFront = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UInt32, UInt32) -> Int32
    private typealias PostEvent = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> Int32

    private static let skylight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let getPSN: GetPSN? = {
        guard let s = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "GetProcessForPID") else { return nil }
        return unsafeBitCast(s, to: GetPSN.self)
    }()
    private static let setFront: SetFront? = {
        guard let h = skylight, let s = dlsym(h, "_SLPSSetFrontProcessWithOptions") else { return nil }
        return unsafeBitCast(s, to: SetFront.self)
    }()
    private static let postEvent: PostEvent? = {
        guard let h = skylight, let s = dlsym(h, "SLPSPostEventRecordTo") else { return nil }
        return unsafeBitCast(s, to: PostEvent.self)
    }()

    static func focus(_ w: WindowInfo) {
        if w.appOnly {
            // Same as clicking the app in the Dock: macOS jumps to its desktop or full-screen space.
            if w.app.isHidden { w.app.unhide() }
            if let url = w.app.bundleURL {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            } else {
                w.app.activate(options: [.activateAllWindows])
            }
            return
        }
        if w.minimized { AX.setBool(w.element, kAXMinimizedAttribute, false) }
        if w.app.isHidden { w.app.unhide() }

        var psn = ProcessSerialNumber()
        var usedPrivate = false
        if let getPSN, let setFront, let postEvent, getPSN(w.app.processIdentifier, &psn) == 0 {
            _ = setFront(&psn, w.id, 0x200)
            var bytes = [UInt8](repeating: 0, count: 0xf8)
            bytes[0x04] = 0xf8
            bytes[0x3a] = 0x10
            var wid = w.id
            memcpy(&bytes[0x3c], &wid, MemoryLayout<UInt32>.size)
            memset(&bytes[0x20], 0xff, 0x10)
            bytes[0x08] = 0x01
            _ = postEvent(&psn, &bytes)
            bytes[0x08] = 0x02
            _ = postEvent(&psn, &bytes)
            usedPrivate = true
        } else {
            w.app.activate(options: [])
        }
        AXUIElementPerformAction(w.element, kAXRaiseAction as CFString)
        AX.setBool(w.element, kAXMainAttribute, true)

        if usedPrivate {
            // Safety net in case the private path did nothing on this OS version.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                if NSWorkspace.shared.frontmostApplication?.processIdentifier != w.app.processIdentifier {
                    w.app.activate(options: [])
                    AXUIElementPerformAction(w.element, kAXRaiseAction as CFString)
                }
            }
        }
    }
}

// MARK: - Window list

struct WindowInfo {
    let id: CGWindowID
    let element: AXUIElement
    let app: NSRunningApplication
    let title: String
    let minimized: Bool
    /// An app with no window on this desktop (full screen, or on another desktop).
    /// `id` is 0 and `element` is the application element.
    var appOnly = false
    /// Window size when the list was built; drives the thumbnail's shape.
    var size: CGSize? = nil

    /// Identity that also works for app-only entries, which all share id 0.
    var key: String { appOnly ? "app\(app.processIdentifier)" : "win\(id)" }
}

enum WindowList {
    struct Snapshot {
        var windows: [WindowInfo]          // unsorted
        var rank: [CGWindowID: Int]        // front-to-back stacking position of on-screen windows
        var focusedID: CGWindowID?         // focused window of the frontmost app
    }

    /// Every standard window of every regular app. Safe to call off the main thread.
    static func snapshot() -> Snapshot {
        let me = getpid()
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != me
        }
        // Apps are queried in parallel so one frozen app costs a single short timeout
        // instead of holding up the whole list.
        var perApp = [[WindowInfo]](repeating: [], count: apps.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: apps.count) { i in
            let app = apps[i]
            var out: [WindowInfo] = []
            defer { lock.lock(); perApp[i] = out; lock.unlock() }
            let axApp = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(axApp, 0.1)
            let wins: [AXUIElement] = AX.value(axApp, kAXWindowsAttribute) ?? []
            var listed = 0
            for w in wins {
                let subrole: String? = AX.value(w, kAXSubroleAttribute)
                guard subrole == "AXStandardWindow" || subrole == "AXDialog",
                      let wid = AX.windowID(w) else { continue }
                let title: String = AX.value(w, kAXTitleAttribute) ?? ""
                let minimized: Bool = AX.value(w, kAXMinimizedAttribute) ?? false
                out.append(WindowInfo(id: wid, element: w, app: app,
                                      title: title.isEmpty ? (app.localizedName ?? "Window") : title,
                                      minimized: minimized, size: AX.frame(w)?.size))
                listed += 1
            }
            // Accessibility only reports windows on the current desktop, so an app with none here
            // may be full screen or on another desktop. List the app itself so it stays reachable.
            // Finder is skipped: it is always running and its desktop is not a window.
            if listed == 0, app.bundleIdentifier != "com.apple.finder" {
                out.append(WindowInfo(id: 0, element: axApp, app: app,
                                      title: app.localizedName ?? "App", minimized: false, appOnly: true))
            }
        }
        let out = perApp.flatMap { $0 }

        var rank: [CGWindowID: Int] = [:]
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] {
            for (i, info) in list.enumerated() {
                if let n = info[kCGWindowNumber as String] as? Int { rank[CGWindowID(n)] = i }
            }
        }
        var focused: CGWindowID?
        if let front = NSWorkspace.shared.frontmostApplication {
            let axApp = AXUIElementCreateApplication(front.processIdentifier)
            AXUIElementSetMessagingTimeout(axApp, 0.1)
            focused = AX.element(axApp, kAXFocusedWindowAttribute).flatMap { AX.windowID($0) }
        }
        return Snapshot(windows: out, rank: rank, focusedID: focused)
    }
}
