import Cocoa
import Carbon

enum SnapModifier: String, CaseIterable {
    case command, controlOption, controlCommand, off

    var title: String {
        switch self {
        case .command:        return "⌘ Arrow keys"
        case .controlOption:  return "⌃⌥ Arrow keys"
        case .controlCommand: return "⌃⌘ Arrow keys"
        case .off:            return "Off"
        }
    }

    var flags: CGEventFlags? {
        switch self {
        case .command:        return [.maskCommand]
        case .controlOption:  return [.maskControl, .maskAlternate]
        case .controlCommand: return [.maskControl, .maskCommand]
        case .off:            return nil
        }
    }

    static var current: SnapModifier {
        get { SnapModifier(rawValue: UserDefaults.standard.string(forKey: "snapModifier") ?? "") ?? .command }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "snapModifier") }
    }
}

/// Global keyboard hook. Needs the Accessibility permission.
final class HotkeyTap {
    private var tap: CFMachPort?
    private let switcher: Switcher
    private let snapper: Snapper
    var snapModifier = SnapModifier.current
    private var secureTimer: Timer?

    private static let modifierMask: CGEventFlags = [.maskCommand, .maskShift, .maskControl, .maskAlternate]

    init(switcher: Switcher, snapper: Snapper) {
        self.switcher = switcher
        self.snapper = snapper
    }

    var isRunning: Bool { tap != nil }

    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<HotkeyTap>.fromOpaque(refcon).takeUnretainedValue()
            return me.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: CGEventMask(mask),
                                           callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        tap = port
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        NativeSwitcher.setEnabled(false)
        NativeSwitcher.startWatchdog()
        WindowStore.shared.start()
        VirtualMachines.shared.start()

        // While a password field has focus macOS hides keystrokes from this hook, so Command+Tab
        // would do nothing. Give the built-in switcher back for as long as that lasts.
        let t = Timer(timeInterval: 0.5, repeats: true) { _ in
            // Re-applied every tick, not just on change, so the state self-corrects if
            // anything else (such as a previous copy's watchdog) flips it.
            NativeSwitcher.setEnabled(IsSecureEventInputEnabled() || VirtualMachines.shared.isFrontmost)
        }
        t.tolerance = 0.25   // lets the system batch this wake-up with others
        RunLoop.main.add(t, forMode: .common)
        secureTimer = t
        return true
    }

    /// Returns true to swallow the event. Heavy work is deferred so the tap never stalls typing.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        let mods = event.flags.intersection(Self.modifierMask)
        let sw = switcher

        // In a virtual machine the guest handles these keys itself (unless our switcher was
        // already open when the VM came forward, in which case it still has to be closed).
        if VirtualMachines.shared.isFrontmost, !sw.isActive, !snapper.assist.isActive { return false }

        if sw.isActive {
            switch type {
            case .flagsChanged:
                if !mods.contains(.maskCommand) { DispatchQueue.main.async { sw.commit() } }
                return false
            case .keyDown:
                let shift = mods.contains(.maskShift)
                switch key {
                case 48:      DispatchQueue.main.async { sw.step(shift ? -1 : 1) }   // tab
                case 124:     DispatchQueue.main.async { sw.step(1) }
                case 123:     DispatchQueue.main.async { sw.step(-1) }
                case 125:     DispatchQueue.main.async { sw.stepRow(1) }
                case 126:     DispatchQueue.main.async { sw.stepRow(-1) }
                case 53:      DispatchQueue.main.async { sw.cancel() }               // esc
                case 12:      DispatchQueue.main.async { shift ? sw.confirmQuitAll() : sw.quitSelectedApp() }  // Q
                case 36, 49:  DispatchQueue.main.async { sw.commit() }               // return, space
                default:      break
                }
                return true
            default:
                return true
            }
        }

        // Snap picker: plain arrows / Return / Esc drive it; any other key withdraws it and
        // is then handled normally.
        let assist = snapper.assist
        if assist.isActive, type == .keyDown {
            if mods.isEmpty {
                var mine = true
                switch key {
                case 124:         DispatchQueue.main.async { assist.step(1) }
                case 123:         DispatchQueue.main.async { assist.step(-1) }
                case 125:         DispatchQueue.main.async { assist.stepRow(1) }
                case 126:         DispatchQueue.main.async { assist.stepRow(-1) }
                case 36, 49, 76:  DispatchQueue.main.async { assist.choose() }      // return, space, enter
                case 53:          DispatchQueue.main.async { assist.dismiss() }     // esc
                default:          mine = false
                }
                if mine { return true }
            }
            DispatchQueue.main.async { assist.dismiss() }
        }

        // Command going down usually precedes Tab by a moment: use the head start to make sure
        // the window list is current by the time the switcher opens.
        if type == .flagsChanged, key == 55 || key == 54, mods == [.maskCommand] {
            DispatchQueue.main.async { WindowStore.shared.refreshIfStale() }
            return false
        }
        guard type == .keyDown else { return false }

        // Command+Tab, optionally with Shift (replaces the built-in app switcher).
        if key == 48, mods == [.maskCommand] || mods == [.maskCommand, .maskShift] {
            let backward = mods.contains(.maskShift)
            sw.activate()
            DispatchQueue.main.async { sw.begin(backward: backward) }
            return true
        }

        // Snapping.
        if let snapFlags = snapModifier.flags, (123...126).contains(key) {
            let dir: Direction = key == 123 ? .left : key == 124 ? .right : key == 125 ? .down : .up
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let snapper = self.snapper
            if mods == snapFlags {
                if !isRepeat { DispatchQueue.main.async { snapper.snap(dir) } }
                return true
            }
            if mods == snapFlags.union(.maskShift), dir == .left || dir == .right {
                if !isRepeat { DispatchQueue.main.async { snapper.moveToScreen(dir) } }
                return true
            }
        }
        return false
    }
}

/// Turns the built-in Command+Tab app switcher off (and back on), so the keys reach our tap.
/// The setting lives in the window server for the login session, so it must be restored on exit.
enum NativeSwitcher {
    private typealias SetHotKey = @convention(c) (Int32, Bool) -> Int32
    private static let setHotKey: SetHotKey? = {
        guard let s = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSSetSymbolicHotKeyEnabled") else { return nil }
        return unsafeBitCast(s, to: SetHotKey.self)
    }()

    /// A force-quit or crash can't run any cleanup, so a small helper process waits for this
    /// one to disappear and then turns the built-in switcher back on.
    static func startWatchdog() {
        guard let exe = Bundle.main.executableURL else { return }
        let p = Process()
        p.executableURL = exe
        p.arguments = ["--watch", String(getpid())]
        try? p.run()
    }

    static func runWatchdog(parent: pid_t) -> Never {
        // Sleeps until the kernel reports the parent's exit: no polling, no CPU while waiting.
        let src = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit, queue: .main)
        src.setEventHandler {
            setEnabled(true)
            exit(0)
        }
        src.resume()
        if kill(parent, 0) != 0 { setEnabled(true); exit(0) }   // already gone
        dispatchMain()
    }

    static func setEnabled(_ on: Bool) {
        // 1 = Command+Tab, 2 = Command+Shift+Tab
        for id: Int32 in [1, 2] { _ = setHotKey?(id, on) }
    }
}
