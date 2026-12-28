import CryptoKit
import SwiftUI

/// The latest release, as GitHub describes it.
struct Release: Decodable {
    struct Asset: Decodable {
        var name: String
        var size: Int
        var digest: String?
        var browser_download_url: URL
    }
    var tag_name: String
    var assets: [Asset] = []

    var version: Version? { Version(tag_name) }

    /// The disk image, if it is one this app should fetch: from its own releases, of a sensible size, with a checksum.
    var image: (url: URL, sha256: String)? {
        for a in assets where a.name.hasSuffix(".dmg") {
            let u = a.browser_download_url, d = a.digest ?? ""
            guard u.scheme == "https", u.host() == "github.com", u.path().hasPrefix("/\(Updater.repo)/releases/download/\(tag_name)/"),
                  (1...300_000_000).contains(a.size), d.hasPrefix("sha256:"), d.count == 71 else { continue }
            return (u, String(d.dropFirst(7)).lowercased())
        }
        return nil
    }
}

/// Asks GitHub for the latest release, and downloads it when told to. It sends nothing about the user or their projects.
@Observable
final class Updater {
    static let repo = "TheCrazyHeadset/project-master"

    enum Stage: Equatable {
        case idle, checking, current(Version), available(Version), downloading(Version, Double), ready(Version, URL), failed(String)
    }

    enum Problem: LocalizedError {
        case noImage, damaged
        var errorDescription: String? {
            switch self {
            case .noImage: "The latest release has no download the app can check. Try again later."
            case .damaged: "The download didn\u{2019}t match what was released, so it was thrown away. Try again."
            }
        }
    }

    let current: Version
    /// What the Software Update window is showing.
    private(set) var stage = Stage.idle
    @ObservationIgnored private let prefs: Prefs
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let fetch: () async throws -> Release
    @ObservationIgnored private let load: (URL, @escaping (Double) -> Void) async throws -> URL
    @ObservationIgnored private var lastTry = Date.distantPast
    @ObservationIgnored private var work: Task<Void, Never>?

    init(prefs: Prefs, current: String? = nil,
         folder: URL = .cachesDirectory.appending(path: "local.project-master.updates", directoryHint: .isDirectory),
         fetch: @escaping () async throws -> Release = Updater.latest,
         load: @escaping (URL, @escaping (Double) -> Void) async throws -> URL = Updater.download) {
        self.prefs = prefs
        self.folder = folder
        self.fetch = fetch
        self.load = load
        self.current = Version(current ?? Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") ?? Version("0")!
    }

    /// The newer version to offer on the home screen, if there is one that has not been skipped.
    var offer: Version? {
        guard prefs.autoUpdate, let v = Version(prefs.latestSeen), v > current, prefs.skipped != v.description else { return nil }
        return v
    }

    func skip(_ v: Version) { prefs.skipped = v.description }

    /// Once a day, quietly. With no connection it tries again an hour later at the earliest.
    @MainActor func checkIfDue(now: Date = Date()) async {
        let age = now.timeIntervalSince(prefs.lastCheck)
        guard prefs.autoUpdate, !(0..<86_400).contains(age), !(0..<3600).contains(now.timeIntervalSince(lastTry)) else { return }
        lastTry = now
        _ = try? await look(now: now)
    }

    @MainActor private func look(now: Date = Date()) async throws -> (Version, Release) {
        let r = try await fetch()
        guard let v = r.version else { throw URLError(.cannotParseResponse) }
        prefs.latestSeen = v.description
        prefs.lastCheck = now
        return (v, r)
    }

    private var isBusy: Bool {
        switch stage {
        case .checking, .downloading: true
        default: false
        }
    }

    // MARK: The Software Update window

    /// Looks for a newer version, unless one is already on its way or waiting.
    @MainActor func check() {
        if case .ready(_, let file) = stage, FileManager.default.fileExists(atPath: file.path) { return }
        guard !isBusy else { return }
        stage = .checking
        run {
            let (v, _) = try await self.look()
            return v > self.current ? .available(v) : .current(v)
        }
    }

    @MainActor func download() {
        if case .ready(_, let file) = stage, FileManager.default.fileExists(atPath: file.path) { return }
        guard !isBusy else { return }
        stage = .checking
        run {
            let (v, r) = try await self.look()
            guard v > self.current else { return .current(v) }
            guard let image = r.image else { throw Problem.noImage }
            self.stage = .downloading(v, 0)
            let got = try await self.load(image.url) { part in
                Task { @MainActor in if case .downloading(v, let was) = self.stage, part > was { self.stage = .downloading(v, part) } }
            }
            defer { try? FileManager.default.removeItem(at: got) }
            try Task.checkCancellation()
            guard try Self.sha256(got) == image.sha256 else { throw Problem.damaged }
            return .ready(v, try self.keep(got, v))
        }
    }

    @MainActor func cancel() {
        work?.cancel()
        work = nil
        stage = .idle
    }

    @MainActor private func run(_ job: @escaping @MainActor () async throws -> Stage) {
        work = Task {
            do {
                let next = try await job()
                if !Task.isCancelled { stage = next }
            } catch {
                guard !Task.isCancelled else { return }
                stage = .failed(error is URLError ? "GitHub couldn\u{2019}t be reached. Check your internet connection and try again." : error.localizedDescription)
            }
        }
    }

    /// The folder is the app's own and only ever holds the latest download.
    @MainActor private func keep(_ file: URL, _ v: Version) throws -> URL {
        let fm = FileManager.default, place = folder.appending(path: "Project Master \(v).dmg")
        try? fm.removeItem(at: folder)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.moveItem(at: file, to: place)
        return place
    }

    /// Opens the disk image and quits, so the app can be replaced.
    @MainActor func install() {
        guard case .ready(_, let file) = stage else { return }
        guard NSWorkspace.shared.open(file) else {
            stage = .failed("The download couldn\u{2019}t be opened. Try again.")
            return
        }
        NSApp.terminate(nil)
    }

    // MARK: Going online

    private static func session(_ delegate: URLSessionDelegate? = nil) -> URLSession {
        // Nothing kept between checks: no cookies, no cache.
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 15
        return URLSession(configuration: settings, delegate: delegate, delegateQueue: nil)
    }

    static func latest() async throws -> Release {
        let session = session()
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ProjectMaster", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Release.self, from: data)
    }

    static func download(_ url: URL, progress: @escaping (Double) -> Void) async throws -> URL {
        let session = session()
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        request.setValue("ProjectMaster", forHTTPHeaderField: "User-Agent")
        let (file, response) = try await session.download(for: request, delegate: Watcher(progress))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            try? FileManager.default.removeItem(at: file)
            throw URLError(.badServerResponse)
        }
        return file
    }

    private final class Watcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let progress: (Double) -> Void
        private var watch: NSKeyValueObservation?
        init(_ progress: @escaping (Double) -> Void) { self.progress = progress }
        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            watch = task.progress.observe(\.fractionCompleted) { [progress] p, _ in progress(p.fractionCompleted) }
        }
    }

    static func sha256(_ file: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Across the top of the home screen when there is something newer.
struct UpdateBar: View {
    let updater: Updater
    let version: Version
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 8) {
            Text("Project Master \(version.description) is available. You have \(updater.current.description).")
                .font(Style.font(13)).foregroundStyle(Style.text)
            Spacer(minLength: 12)
            Button("Skip this version") { updater.skip(version) }
            Button("Download") {
                updater.download()
                openWindow(id: UpdateView.window)
            }
        }
        .nativeButton()
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Style.selected)
    }
}

/// The Software Update window.
struct UpdateView: View {
    static let window = "update"
    let updater: Updater
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch updater.stage {
            case .idle, .checking:
                message("Checking for updates\u{2026}")
                ProgressView().progressViewStyle(.linear)
                buttons { Button("Cancel", action: stop) }
            case .current(let v):
                message("Project Master is up to date.", "You have \(updater.current), and the latest release is \(v).")
                buttons { Button("OK") { dismiss() }.nativeButton(primary: true) }
            case .available(let v):
                message("Project Master \(v) is available.", "You have \(updater.current).")
                buttons {
                    Button("Later") { dismiss() }
                    Button("Download") { updater.download() }.nativeButton(primary: true)
                }
            case .downloading(let v, let part):
                message("Downloading Project Master \(v)\u{2026}")
                ProgressView(value: min(max(part, 0), 1))
                buttons { Button("Cancel", action: stop) }
            case .ready(let v, _):
                message("Project Master \(v) is ready to install.",
                        "Project Master will quit and the download will open. Drag the new app into Applications and choose Replace. Your projects stay as they are.")
                buttons {
                    Button("Later") { dismiss() }
                    Button("Quit and Open") { updater.install() }.nativeButton(primary: true)
                }
            case .failed(let why):
                message("The update didn\u{2019}t work.", why)
                buttons {
                    Button("Close") { dismiss() }
                    Button("Try Again") { updater.check() }.nativeButton(primary: true)
                }
            }
        }
        .padding(20)
        .frame(width: 420 + 20 * max(Style.extra, 0), alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(Style.back)
        .onAppear { if updater.stage == .idle { updater.check() } }
    }

    private func stop() {
        updater.cancel()
        dismiss()
    }

    private func message(_ title: String, _ more: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Style.font(15, .semibold)).foregroundStyle(Style.text)
            if let more { Text(more).font(Style.font(13)).foregroundStyle(Style.muted).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func buttons(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 8) { Spacer(); content() }.nativeButton()
    }
}
