import Cocoa
import Security

/// Checks GitHub for a newer release and, with the person's OK, installs it.
///
/// Safety: a download is only installed if it is code-signed by the same Apple developer team
/// as the running app, carries the same app ID, passes macOS's own Gatekeeper check, and is a
/// higher version than the one running. The download link itself is not trusted.
final class Updater {
    static let shared = Updater()

    struct Release {
        let version: String
        let dmgURL: URL
        let pageURL: URL
    }

    struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    static var automatic: Bool {
        get { UserDefaults.standard.object(forKey: "autoUpdateCheck") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoUpdateCheck") }
    }

    private var timer: Timer?
    private var busy = false

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// "owner/name" of the GitHub repository, written into Info.plist by the build script.
    private var repo: String? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "WHUpdateRepo") as? String,
              s.range(of: #"^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else { return nil }
        return s
    }

    // MARK: Scheduling

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.automaticCheck() }
        timer?.tolerance = 600
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.automaticCheck() }
    }

    /// At most one automatic check a day.
    private func automaticCheck() {
        guard Updater.automatic else { return }
        let last = UserDefaults.standard.double(forKey: "lastUpdateCheck")
        guard Date().timeIntervalSince1970 - last > 23 * 3600 else { return }
        check(userInitiated: false)
    }

    func check(userInitiated: Bool) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            defer { self.busy = false }
            do {
                let release = try await self.fetchLatest()
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastUpdateCheck")
                guard Updater.isNewer(release.version, than: self.currentVersion) else {
                    if userInitiated {
                        self.alert("You're up to date", "\(AppInfo.displayName) \(self.currentVersion) is the latest version.")
                    }
                    return
                }
                if !userInitiated, UserDefaults.standard.string(forKey: "skippedVersion") == release.version { return }
                await self.offer(release)
            } catch {
                if userInitiated { self.alert("Couldn't check for updates", error.localizedDescription) }
            }
        }
    }

    // MARK: Asking

    @MainActor
    private func offer(_ release: Release) async {
        let canInstall = Updater.ownTeamID() != nil && Updater.canReplaceBundle()
        let a = NSAlert()
        a.messageText = "\(AppInfo.displayName) \(release.version) is available"
        a.informativeText = "You have \(currentVersion)."
            + (canInstall ? "" : " This copy can't update itself, so the download page will open instead.")
        a.addButton(withTitle: canInstall ? "Install and Relaunch" : "Open Download Page")
        a.addButton(withTitle: "Later")
        a.addButton(withTitle: "Skip This Version")
        NSApp.activate(ignoringOtherApps: true)
        switch a.runModal() {
        case .alertFirstButtonReturn:
            guard canInstall else { NSWorkspace.shared.open(release.pageURL); return }
            do {
                try await install(release)
                Updater.relaunch(quitOthers: false)
            } catch {
                let f = NSAlert()
                f.messageText = "The update couldn't be installed"
                f.informativeText = error.localizedDescription
                f.addButton(withTitle: "Open Download Page")
                f.addButton(withTitle: "Cancel")
                if f.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release.pageURL) }
            }
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(release.version, forKey: "skippedVersion")
        default:
            break
        }
    }

    @MainActor
    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    // MARK: Finding the latest release

    func fetchLatest() async throws -> Release {
        guard let repo, let api = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            throw Failure("This copy has no update source configured.")
        }
        var req = URLRequest(url: api, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("WinHabit-Updater", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)) else {
            throw Failure("GitHub didn't return release information.")
        }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let assets = json["assets"] as? [[String: Any]] ?? []
        guard let asset = assets.first(where: { ($0["name"] as? String)?.hasSuffix(".dmg") == true }),
              let dmg = (asset["browser_download_url"] as? String).flatMap(URL.init(string:)),
              dmg.scheme == "https", dmg.host == "github.com", page.scheme == "https" else {
            throw Failure("The latest release has no download attached.")
        }
        return Release(version: version, dmgURL: dmg, pageURL: page)
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    // MARK: Installing

    /// Downloads, verifies and swaps in the new app. Runs off the main thread. Does not relaunch.
    func install(_ release: Release) async throws {
        guard let team = Updater.ownTeamID(), let bundleID = Bundle.main.bundleIdentifier,
              Updater.isPlainToken(team), Updater.isPlainToken(bundleID) else {
            throw Failure("This copy isn't signed by a developer team, so it can't verify updates.")
        }
        guard Updater.canReplaceBundle() else { throw Failure("The app isn't in a folder it can update.") }

        let fm = FileManager.default
        let dest = Bundle.main.bundleURL
        let appName = dest.lastPathComponent
        let work = fm.temporaryDirectory.appendingPathComponent("WinHabitUpdate-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let (tmp, response) = try await URLSession.shared.download(from: release.dmgURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("The download failed.") }
        let dmg = work.appendingPathComponent("update.dmg")
        try fm.moveItem(at: tmp, to: dmg)

        let mount = work.appendingPathComponent("mnt")
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        try Updater.run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen",
                                             "-mountpoint", mount.path], or: "The download couldn't be opened.")
        defer { try? Updater.run("/usr/bin/hdiutil", ["detach", mount.path, "-force"], or: "") }

        let source = mount.appendingPathComponent(appName)
        guard fm.fileExists(atPath: source.path) else { throw Failure("The download doesn't contain \(appName).") }

        // Stage next to the installed app (same disk), check that exact copy, then swap it in.
        let staged = dest.deletingLastPathComponent().appendingPathComponent(".\(appName).update-\(UUID().uuidString)")
        try fm.copyItem(at: source, to: staged)
        do {
            try Updater.verify(staged, team: team, bundleID: bundleID)
            guard let v = Bundle(url: staged)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                  Updater.isNewer(v, than: currentVersion) else {
                throw Failure("The download isn't newer than the installed version.")
            }
            try Updater.run("/usr/sbin/spctl", ["--assess", "--type", "execute", staged.path],
                            or: "macOS did not accept the downloaded app.")
            _ = try fm.replaceItemAt(dest, withItemAt: staged)
        } catch {
            try? fm.removeItem(at: staged)
            throw error
        }
    }

    /// The downloaded app must be signed with a Developer ID certificate of our own team and carry our app ID.
    private static func verify(_ app: URL, team: String, bundleID: String) throws {
        let text = "anchor apple generic and identifier \"\(bundleID)\""
            + " and certificate leaf[subject.OU] = \"\(team)\""
            + " and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
            + " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement else {
            throw Failure("The downloaded app couldn't be checked.")
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw Failure("The downloaded app isn't signed by the developer of this app, so it was not installed.")
        }
    }

    /// Team ID from this running app's own signature; nil for unsigned or ad-hoc builds.
    static func ownTeamID() -> String? {
        var me: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return nil }
        return dict[kSecCodeInfoTeamIdentifier as String] as? String
    }

    private static func isPlainToken(_ s: String) -> Bool {
        s.range(of: #"^[A-Za-z0-9.-]+$"#, options: .regularExpression) != nil
    }

    /// False when run from a read-only place, such as straight from the disk image.
    static func canReplaceBundle() -> Bool {
        let url = Bundle.main.bundleURL
        return !url.path.contains("/AppTranslocation/")
            && FileManager.default.isWritableFile(atPath: url.deletingLastPathComponent().path)
            && FileManager.default.isWritableFile(atPath: url.path)
    }

    private static func run(_ tool: String, _ args: [String], or message: String) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw Failure(message) }
    }

    /// Starts the newly installed app once this one has quit.
    static func relaunch(quitOthers: Bool) {
        if quitOthers, let id = Bundle.main.bundleIdentifier {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id)
            where app.processIdentifier != getpid() { app.terminate() }
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // The process ID and path are passed as arguments, never pasted into the script text.
        p.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; /bin/sleep 0.5; /usr/bin/open \"$2\"",
                       "sh", String(getpid()), Bundle.main.bundleURL.path]
        try? p.run()
        NativeSwitcher.setEnabled(true)
        exit(0)
    }
}
