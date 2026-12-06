import Cocoa

/// Values the build script writes into Info.plist (see config.sh).
enum AppInfo {
    static var donationURL: URL? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "WHDonationURL") as? String, !s.isEmpty else { return nil }
        // Web links only: never hand some other kind of URL (a file, another app's scheme) to the system.
        guard let url = URL(string: s), url.scheme?.lowercased() == "https", url.host != nil else { return nil }
        return url
    }

    /// The name shown to people, e.g. in the menu and the welcome guide.
    static var displayName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "WinHabit"
    }

    static func openDonationPage() {
        if let url = donationURL {
            NSWorkspace.shared.open(url)
        } else {
            // Only reachable in a build made without a donation link.
            let alert = NSAlert()
            alert.messageText = "No donation link set"
            alert.informativeText = "Set DONATE_URL in config.sh and rebuild."
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}

/// First-run guide: what the app does, the two permissions, and the shortcuts.
final class WelcomeWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var timer: Timer?
    private let axStatus = NSImageView()
    private let scStatus = NSImageView()
    private let axButton = NSButton()
    private let scButton = NSButton()
    private var askedAccessibility = false

    func show() {
        if window == nil { build() }
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        UserDefaults.standard.set(true, forKey: "welcomed")
    }

    // MARK: Building

    private func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular,
                       color: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: text)
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        l.isSelectable = false
        return l
    }

    private func permissionRow(status: NSImageView, title: String, detail: String,
                               button: NSButton, action: Selector) -> NSView {
        status.setContentHuggingPriority(.required, for: .horizontal)
        status.widthAnchor.constraint(equalToConstant: 20).isActive = true
        let text = NSStackView(views: [label(title, size: 13, weight: .semibold),
                                       label(detail, size: 12, color: .secondaryLabelColor)])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        button.bezelStyle = .rounded
        button.target = self
        button.action = action
        button.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [status, text, button])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        return row
    }

    private func shortcutRow(_ keys: String, _ what: String) -> NSView {
        let k = label(keys, size: 12, weight: .medium)
        k.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let row = NSStackView(views: [k, label(what, size: 12, color: .secondaryLabelColor)])
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 8
        return row
    }

    private func build() {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 72).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 72).isActive = true

        let done = NSButton(title: "Done", target: self, action: #selector(close))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"
        let support = NSButton(title: "Support WinHabit…", target: self, action: #selector(donate))
        support.bezelStyle = .rounded
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footer = NSStackView(views: [support, spacer, done])
        footer.orientation = .horizontal

        let stack = NSStackView(views: [
            icon,
            label("Welcome to \(AppInfo.displayName)", size: 20, weight: .bold),
            label("Windows-style window switching and snapping for your Mac.", size: 13, color: .secondaryLabelColor),
            label("Permissions", size: 11, weight: .semibold, color: .tertiaryLabelColor),
            permissionRow(status: axStatus, title: "Accessibility (required)",
                          detail: "Lets WinHabit respond to its shortcuts and move and focus windows.",
                          button: axButton, action: #selector(grantAccessibility)),
            permissionRow(status: scStatus, title: "Screen Recording (optional)",
                          detail: "Only used to draw window thumbnails. Nothing is recorded, saved or sent anywhere. Quit and reopen WinHabit after granting.",
                          button: scButton, action: #selector(grantScreenRecording)),
            label("Shortcuts", size: 11, weight: .semibold, color: .tertiaryLabelColor),
            shortcutRow("⌘ Tab", "Switch windows. Hold ⌘, tap Tab; ⇧ goes back."),
            shortcutRow("⌘ ← / →", "Snap to the left or right half."),
            shortcutRow("⌘ ↑ / ↓", "Maximize, quarter, restore or minimize."),
            shortcutRow("⌘ ⇧ ← / →", "Move the window to another display."),
            shortcutRow("Q / ⇧Q in the switcher", "Quit the selected app, or all apps (asks first)."),
            label("WinHabit lives in the menu bar. Change the snap keys, or quit, from its icon there.",
                  size: 12, color: .secondaryLabelColor),
            footer,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.setCustomSpacing(4, after: stack.views[1])
        stack.setCustomSpacing(18, after: stack.views[2])
        stack.setCustomSpacing(18, after: stack.views[5])
        stack.setCustomSpacing(6, after: stack.views[7])
        stack.setCustomSpacing(6, after: stack.views[8])
        stack.setCustomSpacing(6, after: stack.views[9])
        stack.setCustomSpacing(6, after: stack.views[10])
        stack.setCustomSpacing(18, after: stack.views[11])
        stack.setCustomSpacing(18, after: stack.views[12])
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 28, bottom: 20, right: 28)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            content.widthAnchor.constraint(equalToConstant: 500),
        ])
        // Rows stretch to the full width so buttons line up on the right.
        for v in stack.views where v is NSStackView {
            v.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -28).isActive = true
        }

        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 560),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = AppInfo.displayName
        w.isReleasedWhenClosed = false
        // WinHabit has no Dock icon, so once a system permission prompt or System Settings takes
        // focus, an ordinary window would drop behind everything and look as if it had closed.
        // Floating keeps the guide in view until the person closes it themselves.
        w.level = .floating
        w.hidesOnDeactivate = false
        w.collectionBehavior = [.moveToActiveSpace]
        w.contentView = content
        w.delegate = self
        window = w
    }

    private func refresh() {
        func set(_ view: NSImageView, _ button: NSButton, granted: Bool, required: Bool) {
            let name = granted ? "checkmark.circle.fill" : (required ? "exclamationmark.circle.fill" : "circle")
            view.image = NSImage(systemSymbolName: name, accessibilityDescription: granted ? "Granted" : "Not granted")
            view.contentTintColor = granted ? .systemGreen : (required ? .systemOrange : .tertiaryLabelColor)
            button.title = granted ? "Granted" : "Grant…"
            button.isEnabled = !granted
        }
        set(axStatus, axButton, granted: AXIsProcessTrusted(), required: true)
        set(scStatus, scButton, granted: CGPreflightScreenCaptureAccess(), required: false)
    }

    // MARK: Actions

    @objc private func grantAccessibility() {
        // The first click shows the system's own prompt (which also adds WinHabit to the list).
        // macOS shows that prompt only once, so if it was dismissed or denied, later clicks go
        // straight to the right page of System Settings instead of doing nothing.
        if askedAccessibility {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        } else {
            askedAccessibility = true
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
    }

    @objc private func grantScreenRecording() {
        CGRequestScreenCaptureAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    @objc private func donate() { AppInfo.openDonationPage() }
    @objc private func close() { window?.close() }
}
