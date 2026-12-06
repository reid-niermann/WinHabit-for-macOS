import Cocoa
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let switcher = Switcher()
    private let snapper = Snapper()
    private lazy var tap = HotkeyTap(switcher: switcher, snapper: snapper)
    private var statusItem: NSStatusItem!
    private var permissionTimer: Timer?
    private let welcome = WelcomeWindowController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = MenuBarIcon.make()
        statusItem.isVisible = !UserDefaults.standard.bool(forKey: "hideMenuBarIcon")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        // The keyboard hook can only be installed once Accessibility is granted. Until then the
        // welcome guide explains what is needed, and we keep checking.
        let ready = AXIsProcessTrusted() && tap.start()
        if !ready {
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
                guard let self, AXIsProcessTrusted(), self.tap.start() else { return }
                t.invalidate()
                self.permissionTimer = nil
            }
        }
        if !ready || !UserDefaults.standard.bool(forKey: "welcomed") { welcome.show() }
        Updater.shared.start()
    }

    /// Opening WinHabit again while it is running (from Applications, Spotlight or Launchpad)
    /// is the way back to a hidden menu bar icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !statusItem.isVisible {
            UserDefaults.standard.set(false, forKey: "hideMenuBarIcon")
            statusItem.isVisible = true
        }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        NativeSwitcher.setEnabled(true)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let hooked = AXIsProcessTrusted() && tap.isRunning
        let ax = NSMenuItem(title: hooked ? "Accessibility: granted" : "Grant Accessibility access…",
                            action: hooked ? nil : #selector(openAccessibility), keyEquivalent: "")
        ax.target = self
        menu.addItem(ax)

        let sc = CGPreflightScreenCaptureAccess()
        let scItem = NSMenuItem(title: sc ? "Screen Recording: granted" : "Grant Screen Recording (thumbnails)…",
                                action: sc ? nil : #selector(openScreenRecording), keyEquivalent: "")
        scItem.target = self
        menu.addItem(scItem)

        menu.addItem(.separator())
        let hint = NSMenuItem(title: "Switch windows: ⌘ Tab  (⇧ to go back)", action: nil, keyEquivalent: "")
        menu.addItem(hint)

        let snapItem = NSMenuItem(title: "Snap windows with", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for m in SnapModifier.allCases {
            let item = NSMenuItem(title: m.title, action: #selector(pickSnapModifier(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = m.rawValue
            item.state = (m == tap.snapModifier) ? .on : .off
            sub.addItem(item)
        }
        snapItem.submenu = sub
        menu.addItem(snapItem)

        let assistItem = NSMenuItem(title: "Offer Other Windows After Snapping",
                                    action: #selector(toggleSnapAssist), keyEquivalent: "")
        assistItem.target = self
        assistItem.state = SnapAssist.enabled ? .on : .off
        menu.addItem(assistItem)

        let vmItem = NSMenuItem(title: "Pause in Virtual Machines", action: #selector(toggleVMPause), keyEquivalent: "")
        vmItem.target = self
        vmItem.state = VirtualMachines.pauseEnabled ? .on : .off
        vmItem.toolTip = "Leaves the shortcuts to Parallels, VMware, UTM, VirtualBox and remote desktops while one is in front."
        menu.addItem(vmItem)

        menu.addItem(.separator())
        let hide = NSMenuItem(title: "Hide Menu Bar Icon…", action: #selector(hideMenuBarIcon), keyEquivalent: "")
        hide.target = self
        menu.addItem(hide)
        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        let update = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        update.target = self
        menu.addItem(update)
        let autoUpdate = NSMenuItem(title: "Check for Updates Automatically",
                                    action: #selector(toggleAutoUpdate), keyEquivalent: "")
        autoUpdate.target = self
        autoUpdate.state = Updater.automatic ? .on : .off
        menu.addItem(autoUpdate)

        menu.addItem(.separator())
        for (title, action) in [("Welcome Guide…", #selector(showWelcome)),
                                ("About \(AppInfo.displayName)", #selector(showAbout)),
                                ("Support WinHabit ♥", #selector(donate))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit \(AppInfo.displayName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc private func pickSnapModifier(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let m = SnapModifier(rawValue: raw) else { return }
        SnapModifier.current = m
        tap.snapModifier = m
    }

    @objc private func toggleVMPause() { VirtualMachines.pauseEnabled.toggle() }

    @objc private func hideMenuBarIcon() {
        // Without the icon there is no visible way back, so say how before hiding it.
        let a = NSAlert()
        a.messageText = "Hide the menu bar icon?"
        a.informativeText = "\(AppInfo.displayName) keeps running and its shortcuts keep working. "
            + "To show the icon again, open WinHabit from your Applications folder."
        a.addButton(withTitle: "Hide Icon")
        a.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        UserDefaults.standard.set(true, forKey: "hideMenuBarIcon")
        statusItem.isVisible = false
    }

    @objc private func checkForUpdates() { Updater.shared.check(userInitiated: true) }
    @objc private func toggleAutoUpdate() { Updater.automatic.toggle() }
    @objc private func showWelcome() { welcome.show() }
    @objc private func donate() { AppInfo.openDonationPage() }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(
                string: "Windows-style window switching and snapping for macOS.\nFree to use. If it helps you, consider supporting it from the menu.",
                attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        ])
    }

    @objc private func toggleSnapAssist() {
        SnapAssist.enabled.toggle()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change the login item"
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func openScreenRecording() {
        CGRequestScreenCaptureAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }
}

// `WinHabit --dump` prints what the switcher would list, for troubleshooting.
if CommandLine.arguments.contains("--dump") {
    print("accessibility trusted:", AXIsProcessTrusted())
    print("screen recording:", CGPreflightScreenCaptureAccess())
    for w in WindowList.snapshot().windows {
        print(w.id, w.app.localizedName ?? "?", "|", w.title, w.minimized ? "(minimized)" : "")
    }
    exit(0)
}

// `WinHabit --install-update` updates without any prompts (same checks as the in-app updater).
if CommandLine.arguments.contains("--install-update") {
    Task {
        do {
            let release = try await Updater.shared.fetchLatest()
            guard Updater.isNewer(release.version, than: Updater.shared.currentVersion) else {
                print("Already up to date (\(Updater.shared.currentVersion)).")
                exit(0)
            }
            print("Installing \(release.version)…")
            try await Updater.shared.install(release)
            print("Installed \(release.version).")
            Updater.relaunch(quitOthers: true)
        } catch {
            print("Update failed: \(error.localizedDescription)")
            exit(1)
        }
    }
    dispatchMain()
}

// Helper mode: see NativeSwitcher.startWatchdog.
if let i = CommandLine.arguments.firstIndex(of: "--watch"), i + 1 < CommandLine.arguments.count,
   let parent = pid_t(CommandLine.arguments[i + 1]) {
    NativeSwitcher.runWatchdog(parent: parent)
}

// Give the built-in Command+Tab back even when killed rather than quit.
var signalSources: [DispatchSourceSignal] = []
for sig in [SIGTERM, SIGINT, SIGHUP] {
    signal(sig, SIG_IGN)
    let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    src.setEventHandler {
        NativeSwitcher.setEnabled(true)
        exit(0)
    }
    src.resume()
    signalSources.append(src)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
