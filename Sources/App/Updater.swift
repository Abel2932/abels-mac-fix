import AppKit
import Combine
import CryptoKit
import UserNotifications

// Checks GitHub once a day for a newer release, and installs it with one click after asking.
// Every release zip is signed with a key that only the developer has. The app checks that signature, which also
// covers the version number, before it replaces anything, so a changed or older download is never installed.
// Only the downloaded app updates itself; a copy built from the source code doesn't.
final class Updater: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = Updater()
    private static let repo = "https://github.com/Abel2932/abels-mac-fix"
    private static let publicKey = "Gjqtpwc3fWzwQVO57u3uGtJQAUX6FqyIxB4rVdTjuJ8="

    @Published var enabled = Pref.bool("checkUpdates", default: true) {
        didSet { Pref.set(enabled, "checkUpdates"); if enabled { check() } }
    }
    @Published private(set) var available: String?  // a newer version on GitHub
    @Published private(set) var status = ""
    @Published private(set) var busy = false
    private var installWhenFound = false  // the notification was clicked before this launch had checked

    static var current: String? {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return nil }
        return Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    }

    func start() {
        guard Self.current != nil else { return }
        UNUserNotificationCenter.current().delegate = self
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.check() }
        Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in self?.check() }.tolerance = 3600
    }

    // ---- checking ----
    func check(manual: Bool = false) {
        guard let current = Self.current, enabled || manual, !busy else { return }
        status = "Checking…"
        // GitHub answers ".../releases/latest" with a redirect to ".../releases/tag/v1.2.3". Only that address is
        // read: no account, nothing about this Mac is sent.
        var request = URLRequest(url: URL(string: Self.repo + "/releases/latest")!)
        request.httpMethod = "HEAD"
        request.setValue("Abel's Mac Fix", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { [weak self] _, response, _ in
            let tag = response?.url?.lastPathComponent ?? ""
            DispatchQueue.main.async {
                guard let self else { return }
                guard let latest = Self.version(fromTag: tag) else {
                    self.status = "Couldn't check for updates."; self.installWhenFound = false; return
                }
                self.available = Self.isNewer(latest, than: current) ? latest : nil
                self.status = self.available.map { "Version \($0) is available." } ?? "You have the latest version (\(current))."
                if self.available == nil { UNUserNotificationCenter.current().removeAllDeliveredNotifications() }
                if self.installWhenFound { self.installWhenFound = false; self.install() }
                else if let found = self.available, !manual { self.notify(found) }
            }
        }.resume()
    }

    // ---- the notification ----
    // One per new version. macOS asks whether notifications are allowed the first time there is one to show, not
    // before. A version counts as shown only once macOS took it, so an unanswered question is asked again next time.
    private func notify(_ version: String) {
        guard Pref.d.string(forKey: "updateNotified") != version else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { allowed, _ in
            guard allowed else { return }
            let content = UNMutableNotificationContent()
            content.title = "Abel's Mac Fix \(version) is out"
            content.body = "Click to update."
            center.add(UNNotificationRequest(identifier: "update", content: content, trigger: nil)) { error in
                if error == nil { Pref.set(version, "updateNotified") }
            }
        }
    }

    // Show it even while Settings is in front.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list])
    }

    // Clicking it does the same as "Update to …" in the menu, which asks before it installs.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        done()
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        DispatchQueue.main.async {
            if self.available != nil { self.install() } else { self.installWhenFound = true; self.check(manual: true) }
        }
    }

    // "v1.2.3" -> "1.2.3"; anything else -> nil.
    static func version(fromTag tag: String) -> String? {
        guard tag.hasPrefix("v") else { return nil }
        let v = String(tag.dropFirst())
        let parts = v.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ (1...4).contains($0.count) && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) })
        else { return nil }
        return v
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for (p, q) in zip(x, y) where p != q { return p > q }
        return x.count > y.count
    }

    // The signature covers the version and the zip's SHA-256 (see release-tools/sign-update).
    static func verify(zip: Data, signature: Data, version: String) -> Bool {
        guard let raw = Data(base64Encoded: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else { return false }
        let message = Data("abels-mac-fix update \(version) ".utf8) + Data(SHA256.hash(data: zip))
        return key.isValidSignature(signature, for: message)
    }

    // ---- installing ----
    // Asks first: the app restarts, and macOS asks for its permissions again afterwards.
    func install() {
        guard let version = available, !busy else { return }
        let alert = NSAlert()
        alert.messageText = "Update to Abel's Mac Fix \(version)?"
        alert.informativeText = "The app restarts after updating. macOS then asks you to allow Accessibility and Input Monitoring again."
        alert.addButton(withTitle: "Update")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        busy = true
        status = "Downloading \(version)…"
        let base = Self.repo + "/releases/download/v\(version)/AbelsMacFix.zip"
        Self.download(base) { zip in
            Self.download(base + ".sig") { sig in
                let signature = sig.flatMap { Data(base64Encoded: String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) }
                guard let zip, let signature, Self.verify(zip: zip, signature: signature, version: version) else {
                    return self.failed("The update couldn't be verified, so it wasn't installed.")
                }
                do {
                    let app = try Self.replaceApp(with: zip, version: version)
                    DispatchQueue.main.async { Self.relaunch(app) }
                } catch {
                    self.failed("The update couldn't be installed. You can download it from GitHub instead.")
                }
            }
        }
    }

    private func failed(_ message: String) {
        DispatchQueue.main.async { self.busy = false; self.status = message }
    }

    private static func download(_ url: String, _ done: @escaping (Data?) -> Void) {
        guard let u = URL(string: url) else { return done(nil) }
        URLSession.shared.dataTask(with: u) { data, response, _ in
            done((response as? HTTPURLResponse)?.statusCode == 200 ? data : nil)
        }.resume()
    }

    // Unzips the verified update, checks it's this app at the expected version, and puts it in place of this one.
    static func replaceApp(with zip: Data, version: String, current: URL = Bundle.main.bundleURL,
                           bundleID: String? = Bundle.main.bundleIdentifier) throws -> URL {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("abels-mac-fix-update-" + UUID().uuidString)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let zipFile = work.appendingPathComponent("update.zip")
        try zip.write(to: zipFile)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zipFile.path, work.appendingPathComponent("new").path]
        try unzip.run()
        unzip.waitUntilExit()
        let newApp = work.appendingPathComponent("new/Abel's Mac Fix.app")
        guard unzip.terminationStatus == 0, let info = Bundle(url: newApp)?.infoDictionary,
              info["CFBundleIdentifier"] as? String == bundleID,
              info["CFBundleShortVersionString"] as? String == version else { throw CocoaError(.fileReadCorruptFile) }
        _ = try fm.replaceItemAt(current, withItemAt: newApp)
        return current
    }

    // Opens the new copy once this one has quit (only one copy runs at a time).
    private static func relaunch(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \(getpid()) 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$0\"", app.path]
        try? p.run()
        NSApp.terminate(nil)
    }
}
