import AppKit

/// Asks GitHub for the latest release and tells the user when it's newer than this build.
/// It only reports and links to the download; it never replaces the app itself.
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    struct Release: Equatable {
        let version: String
        let page: URL
    }

    private static let api = URL(string: "https://api.github.com/repos/rickycourtes/Snaplet/releases/latest")!
    private static let interval: TimeInterval = 24 * 60 * 60

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// A release newer than this build, once a check has found one.
    @Published private(set) var available: Release?
    @Published private(set) var checking = false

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
                if newer { promptToDownload(release) } else { alert("Snaplet is up to date", "You have the latest version, \(Self.currentVersion).") }
            }
        case .failure(let error):
            if userInitiated { alert("Couldn't check for updates", error.localizedDescription) }
        }
    }

    func promptToDownload(_ release: Release) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Snaplet \(release.version) is available"
        a.informativeText = "You have \(Self.currentVersion). Download the new version, quit Snaplet and replace it in Applications. macOS may ask you to allow Accessibility access again."
        a.addButton(withTitle: "Open Download Page")
        a.addButton(withTitle: "Later")
        if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release.page) }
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
        return .success(Release(version: version(fromTag: tag), page: page))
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
