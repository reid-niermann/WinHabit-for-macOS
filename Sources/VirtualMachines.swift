import Cocoa
import Carbon

/// Knows when the frontmost app is a virtual machine or remote desktop. There the guest system
/// has its own window switching and snapping on the same keys (Parallels turns ⌘ into the
/// Windows key), so WinHabit steps aside and lets the keys through.
final class VirtualMachines {
    static let shared = VirtualMachines()

    /// Bundle identifier prefixes of apps that show another computer's desktop.
    private static let prefixes = [
        "com.parallels.vm", "com.parallels.macvm",   // Parallels VM windows
        "com.parallels.winapp.",                     // Windows apps shown in Coherence
        "com.vmware.fusion", "com.vmware.horizon", "com.omnissa.horizon",
        "com.utmapp.",                 // UTM
        "org.virtualbox.app.",         // VirtualBox
        "com.microsoft.rdc.",          // Windows App / Microsoft Remote Desktop
        "com.citrix.receiver.", "com.citrix.workspace",
        "com.apple.ScreenSharing",
    ]

    static var pauseEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "pauseInVMs") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "pauseInVMs"); shared.update() }
    }

    /// True while WinHabit should leave the keyboard alone. Main thread only.
    private(set) var isFrontmost = false
    private var observer: NSObjectProtocol?

    func start() {
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            self?.update(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
        update()
    }

    private func update(_ app: NSRunningApplication? = nil) {
        let id = (app ?? NSWorkspace.shared.frontmostApplication)?.bundleIdentifier ?? ""
        isFrontmost = Self.pauseEnabled && Self.prefixes.contains { id.hasPrefix($0) }
        // Only once the keyboard hook runs: before that the built-in switcher must stay on.
        guard observer != nil else { return }
        // Give the built-in ⌘ Tab back at once, so there is always a way out of the VM.
        NativeSwitcher.setEnabled(isFrontmost || IsSecureEventInputEnabled())
    }
}
