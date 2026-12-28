import SwiftUI

/// Asks GitHub for the number of the latest release. It sends nothing about the user or their projects,
/// and installs nothing: a new version is downloaded from its release page like the first one was.
@Observable
final class Updater {
    static let repo = "TheCrazyHeadset/project-master"

    let current: Version
    private(set) var checking = false
    @ObservationIgnored private let prefs: Prefs
    @ObservationIgnored private let fetch: () async throws -> String
    @ObservationIgnored private var lastTry = Date.distantPast

    init(prefs: Prefs, current: String? = nil, fetch: @escaping () async throws -> String = Updater.latestTag) {
        self.prefs = prefs
        self.fetch = fetch
        self.current = Version(current ?? Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") ?? Version("0")!
    }

    /// The newer version to offer on the home screen, if there is one that has not been skipped.
    var offer: Version? {
        guard prefs.autoUpdate, let v = Version(prefs.latestSeen), v > current, prefs.skipped != v.description else { return nil }
        return v
    }

    func skip(_ v: Version) { prefs.skipped = v.description }

    func page(_ v: Version) -> URL { URL(string: "https://github.com/\(Self.repo)/releases/tag/v\(v)")! }

    /// Once a day, quietly. With no connection it tries again an hour later at the earliest.
    @MainActor
    func checkIfDue(now: Date = Date()) async {
        let age = now.timeIntervalSince(prefs.lastCheck)
        guard prefs.autoUpdate, !(0..<86_400).contains(age), !(0..<3600).contains(now.timeIntervalSince(lastTry)) else { return }
        lastTry = now
        _ = try? await check(now: now)
    }

    /// The latest version, whether or not it is newer than this one.
    @MainActor
    func check(now: Date = Date()) async throws -> Version {
        checking = true
        defer { checking = false }
        guard let v = Version(try await fetch()) else { throw URLError(.cannotParseResponse) }
        prefs.latestSeen = v.description
        prefs.lastCheck = now
        return v
    }

    /// From the menu or Settings, so it always answers.
    @MainActor
    func ask() async {
        guard !checking else { return }
        let alert = NSAlert()
        do {
            let v = try await check()
            if v > current {
                alert.messageText = "Project Master \(v) is available."
                alert.informativeText = "You have \(current). Download it, quit Project Master, then drag the new one into Applications. Your projects stay as they are."
                alert.addButton(withTitle: "Download\u{2026}")
                alert.addButton(withTitle: "Later")
                if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(page(v)) }
                return
            }
            alert.messageText = "Project Master is up to date."
            alert.informativeText = "You have \(current), and the latest release is \(v)."
        } catch {
            alert.messageText = "Couldn\u{2019}t check for updates."
            alert.informativeText = "GitHub couldn\u{2019}t be reached. Check your internet connection and try again."
        }
        alert.runModal()
    }

    private struct Release: Decodable { var tag_name: String }

    static func latestTag() async throws -> String {
        // Nothing kept between checks: no cookies, no cache.
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: settings)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ProjectMaster", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Release.self, from: data).tag_name
    }
}

/// Across the top of the home screen when there is something newer.
struct UpdateBar: View {
    let updater: Updater
    let version: Version

    var body: some View {
        HStack(spacing: 8) {
            Text("Project Master \(version.description) is available. You have \(updater.current.description).")
                .font(Style.font(13)).foregroundStyle(Style.text)
            Spacer(minLength: 12)
            Button("Skip this version") { updater.skip(version) }
            Button("Download\u{2026}") { NSWorkspace.shared.open(updater.page(version)) }
                .help("Opens the release page on GitHub")
        }
        .nativeButton()
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Style.selected)
    }
}
