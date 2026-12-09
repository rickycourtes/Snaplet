import AppKit
import CryptoKit

/// Asks GitHub for the latest release and tells the user when it's newer than this build.
/// When the user agrees, downloads the release's Snaplet.zip, checks it, swaps it in for this app and relaunches.
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    struct Release: Equatable {
        let version: String
        let page: URL
        /// The Snaplet.zip asset and its "sha256:…" digest, when the release has them.
        let zip: URL?
        let digest: String?
    }

    private static let api = URL(string: "https://api.github.com/repos/rickycourtes/Snaplet/releases/latest")!
    private static let interval: TimeInterval = 24 * 60 * 60

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// A release newer than this build, once a check has found one.
    @Published private(set) var available: Release?
    @Published private(set) var checking = false
    /// True from the click on Install until Snaplet quits to relaunch (or the install fails).
    @Published private(set) var installing = false

    private let d = UserDefaults.standard
    private var timer: Timer?

    /// Checks now if the last check was a day ago or more, then keeps checking about once a day.
    func startAutomaticChecks() {
        timer?.invalidate()
        checkIfDue()
        timer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { [weak self] _ in self?.checkIfDue() }
    }

    private func checkIfDue() {
        guard Settings.shared.checkForUpdates else { return }
        let last = d.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast
        if Date().timeIntervalSince(last) >= Self.interval { check(userInitiated: false) }
    }

    /// From the menu or Settings: reports the result in an alert, including "up to date" and errors.
    func check(userInitiated: Bool) {
        guard !checking else { return }
        checking = true
        var request = URLRequest(url: Self.api, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Snaplet/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, error in
            let result = Self.parse(data: data, response: response, error: error)
            DispatchQueue.main.async { self.finish(result, userInitiated: userInitiated) }
        }.resume()
    }

    private func finish(_ result: Result<Release, Error>, userInitiated: Bool) {
        checking = false
        switch result {
        case .success(let release):
            d.set(Date(), forKey: "lastUpdateCheck")
            let newer = Self.isNewer(release.version, than: Self.currentVersion)
            available = newer ? release : nil
            if userInitiated {
                if newer { promptToInstall(release) } else { alert("Snaplet is up to date", "You have the latest version, \(Self.currentVersion).") }
            }
        case .failure(let error):
            if userInitiated { alert("Couldn't check for updates", error.localizedDescription) }
        }
    }

    func promptToInstall(_ release: Release) {
        guard !installing else { return }
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Snaplet \(release.version) is available"
        if release.zip != nil {
            a.informativeText = "You have \(Self.currentVersion). Snaplet will download the new version, replace itself and relaunch."
            a.addButton(withTitle: "Install and Relaunch")
            a.addButton(withTitle: "Later")
            a.addButton(withTitle: "Release Notes")
        } else {
            a.informativeText = "You have \(Self.currentVersion). Download the new version, quit Snaplet and replace it in Applications."
            a.addButton(withTitle: "Open Download Page")
            a.addButton(withTitle: "Later")
        }
        switch a.runModal() {
        case .alertFirstButtonReturn:
            if release.zip != nil { install(release) } else { NSWorkspace.shared.open(release.page) }
        case .alertThirdButtonReturn:
            NSWorkspace.shared.open(release.page)
        default:
            break
        }
    }

    // MARK: Installing

    /// Downloads the zip, checks its digest, unzips it next to this app, checks the new app,
    /// swaps the two bundles and relaunches. Any failure leaves the current app where it was.
    func install(_ release: Release) {
        guard !installing, let zip = release.zip else { return }
        installing = true
        var request = URLRequest(url: zip, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue("Snaplet/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.downloadTask(with: request) { file, response, error in
            // The downloaded file is deleted when this handler returns, so do the work here, off the main thread.
            let result = Result { try Self.prepare(release, file: file, response: response, error: error) }
            DispatchQueue.main.async {
                switch result {
                case .success(let staged): self.swapAndRelaunch(staged, release: release)
                case .failure(let error): self.installFailed(error, release: release)
                }
            }
        }.resume()
    }

    /// Checks and unzips the download into a folder on the same volume as this app; returns the new Snaplet.app.
    private static func prepare(_ release: Release, file: URL?, response: URLResponse?, error: Error?) throws -> URL {
        if let error { throw error }
        guard let file, let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw CheckError(errorDescription: "The download failed (status \(code)).")
        }
        let data = try Data(contentsOf: file)
        if let digest = release.digest {
            let hex = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest.lowercased() == "sha256:\(hex)" else {
                throw CheckError(errorDescription: "The download doesn't match the checksum GitHub lists for it.")
            }
        }

        let fm = FileManager.default
        let current = Bundle.main.bundleURL
        let work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: current, create: true)
        let zipFile = work.appendingPathComponent("Snaplet.zip")
        try data.write(to: zipFile)
        let unzipped = work.appendingPathComponent("unzipped")
        try run("/usr/bin/ditto", ["-x", "-k", zipFile.path, unzipped.path])

        guard let app = (try fm.contentsOfDirectory(at: unzipped, includingPropertiesForKeys: nil)).first(where: { $0.pathExtension == "app" }),
              let bundle = Bundle(url: app) else {
            throw CheckError(errorDescription: "The download doesn't contain an app.")
        }
        guard bundle.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw CheckError(errorDescription: "The downloaded app isn't Snaplet.")
        }
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        guard version == release.version else {
            throw CheckError(errorDescription: "The download is version \(version), not \(release.version).")
        }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        return app
    }

    /// Moves this app to the Trash, puts the new one in its place, then quits and has the new one opened.
    private func swapAndRelaunch(_ staged: URL, release: Release) {
        let fm = FileManager.default
        let current = Bundle.main.bundleURL
        var trashed: NSURL?
        do {
            try fm.trashItem(at: current, resultingItemURL: &trashed)
            do {
                try fm.moveItem(at: staged, to: current)
            } catch {
                if let trashed = trashed as URL? { try? fm.moveItem(at: trashed, to: current) }
                throw error
            }
        } catch {
            installFailed(error, release: release)
            return
        }
        try? fm.removeItem(at: staged.deletingLastPathComponent().deletingLastPathComponent())

        // A detached shell waits for this process to exit, then opens the new app.
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$1\"",
                              String(ProcessInfo.processInfo.processIdentifier), current.path]
        do {
            try relaunch.run()
        } catch {
            alert("Snaplet \(release.version) is installed", "Open Snaplet again to use it.")
        }
        NSApp.terminate(nil)
    }

    private func installFailed(_ error: Error, release: Release) {
        installing = false
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Couldn't install Snaplet \(release.version)"
        a.informativeText = "\(error.localizedDescription) You can download it from the release page and replace the app yourself."
        a.addButton(withTitle: "Open Download Page")
        a.addButton(withTitle: "Cancel")
        if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release.page) }
    }

    /// Runs a tool and throws its error output when it fails.
    private static func run(_ tool: String, _ arguments: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        let err = Pipe()
        p.standardError = err
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        let output = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            let message = String(data: output, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw CheckError(errorDescription: "\((tool as NSString).lastPathComponent) failed: \(message)")
        }
    }

    private func alert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    private struct CheckError: LocalizedError {
        let errorDescription: String?
    }

    private static func parse(data: Data?, response: URLResponse?, error: Error?) -> Result<Release, Error> {
        if let error { return .failure(error) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, let data else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            return .failure(CheckError(errorDescription: "GitHub answered with status \(code)."))
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)) else {
            return .failure(CheckError(errorDescription: "GitHub's answer didn't include a release."))
        }
        let asset = (json["assets"] as? [[String: Any]])?.first { $0["name"] as? String == "Snaplet.zip" }
        let zip = (asset?["browser_download_url"] as? String).flatMap(URL.init(string:))
        return .success(Release(version: version(fromTag: tag), page: page, zip: zip, digest: asset?["digest"] as? String))
    }

    /// "v2.5" → "2.5".
    static func version(fromTag tag: String) -> String {
        tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
    }

    /// Compares dotted numbers part by part, so 2.10 is newer than 2.9 and 2.5 equals 2.5.0.
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
}
