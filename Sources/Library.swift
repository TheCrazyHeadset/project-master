import SwiftUI

/// All the projects. Each is one file, either somewhere the user chose or in the app's own Projects folder,
/// and at most one is open at a time.
@Observable
final class Library {
    struct Entry: Identifiable {
        var file: URL
        /// Nothing when the file could not be read. Such a file is shown but never written to.
        var project: Project?
        var edited: Date
        var trouble: Trouble?
        /// Kept somewhere the user chose, not in the app's own folder.
        var isChosen = false
        var id: String { file.path }
        var name: String { project?.displayName ?? (isChosen ? file.deletingPathExtension().lastPathComponent : "Unreadable file") }
    }

    enum Trouble: Error {
        case missing, damaged, unreadable
        init(_ error: Error, _ file: URL) {
            self = error is DecodingError ? .damaged : FileManager.default.fileExists(atPath: file.path) ? .unreadable : .missing
        }
        var text: String {
            switch self {
            case .missing: "This file can\u{2019}t be found. It may have been moved, or be on a drive that isn\u{2019}t connected."
            case .damaged: "This file is damaged or isn\u{2019}t a project. It has been left as it is."
            case .unreadable: "macOS didn\u{2019}t let the app read this file. Check System Settings > Privacy & Security > Files & Folders."
            }
        }
    }

    private(set) var entries: [Entry] = []
    private(set) var current: Store?
    var problem: String?
    /// The setup screen for a new project is up.
    var settingUp = false
    let prefs: Prefs
    let updater: Updater
    @ObservationIgnored let folder: URL
    /// Files kept outside the app's folder, remembered in `list`.
    @ObservationIgnored private var chosen: [URL] = []
    @ObservationIgnored private let list: URL
    @ObservationIgnored private let trash: (URL) throws -> Void

    /// `legacy` is where the list was kept under the app’s first name.
    init(root: URL, legacy: URL? = nil, prefs: Prefs = Prefs(),
         trash: @escaping (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) {
        self.prefs = prefs
        updater = Updater(prefs: prefs)
        self.trash = trash
        folder = root.appending(path: "Projects", directoryHint: .isDirectory)
        list = root.appending(path: "chosen files.json")
        carryOver(from: root, legacy: legacy)
        chosen = ((try? JSONDecoder().decode([String].self, from: Data(contentsOf: list))) ?? []).map { URL(fileURLWithPath: $0) }
        refresh()
    }

    static func standard() -> Library {
        if let dir = ProcessInfo.processInfo.environment["PROJECT_MASTER_DATA_DIR"] {
            return Library(root: URL(fileURLWithPath: dir, isDirectory: true))
        }
        let support = URL.applicationSupportDirectory
        return Library(root: support.appending(path: "Project Master", directoryHint: .isDirectory),
                       legacy: support.appending(path: "Motorcycle Rebuild/rebuild.json"))
    }

    /// Before version 2.2 there was a single list. It becomes the first project, and the old file is kept as a backup.
    private func carryOver(from root: URL, legacy: URL?) {
        let fm = FileManager.default, single = root.appending(path: "project.json")
        let isNew = !fm.fileExists(atPath: folder.path)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            if fm.fileExists(atPath: single.path) {
                let copy = newFile()
                try fm.copyItem(at: single, to: copy)
                do {
                    try fm.moveItem(at: single, to: root.appending(path: "project before 2.2 \(copy.lastPathComponent)"))
                } catch {
                    try? fm.removeItem(at: copy)
                    throw error
                }
            } else if isNew, let legacy, fm.fileExists(atPath: legacy.path) {
                try fm.copyItem(at: legacy, to: newFile())
            }
        } catch {
            problem = "Your projects folder could not be set up: \(error.localizedDescription)"
        }
    }

    private func newFile() -> URL { folder.appending(path: UUID().uuidString + ".json") }

    func refresh() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let own = files.filter { ["json", Self.fileExtension].contains($0.pathExtension) }
        entries = (own.map { ($0, false) } + chosen.map { ($0, true) }).map { f, isChosen in
            // A fresh URL, since a URL remembers the date it last saw.
            let f = URL(fileURLWithPath: f.path)
            var e = Entry(file: f, edited: (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast, isChosen: isChosen)
            do { e.project = try Project.read(f) } catch { e.trouble = Trouble(error, f) }
            return e
        }
        .sorted { ($0.edited, $0.id) > ($1.edited, $1.id) }
    }

    // MARK: Opening and closing

    func open(_ entry: Entry) {
        show(entry.file)
    }

    @discardableResult
    private func show(_ file: URL) -> Bool {
        do {
            let data = try Data(contentsOf: file)
            let store = Store(file: file, project: try JSONDecoder().decode(Project.self, from: data), prefs: prefs, onDisk: data)
            store.saveElsewhere = { [weak self, weak store] in
                if let self, let store { askMove(store.file, name: store.project.displayName) }
            }
            current = store
            return true
        } catch {
            problem = Trouble(error, file).text
            refresh()
            return false
        }
    }

    /// Opens a project file from anywhere and remembers it. The file stays where it is.
    @discardableResult
    func openFile(_ url: URL) -> Bool {
        let file = url.standardizedFileURL
        if let c = current, same(c.file, file) { return true }
        close()
        guard current == nil else { return false }
        let known = entries.first { same($0.file, file) }
        guard show(known?.file ?? file) else { return false }
        if known == nil { remember(file) }
        return true
    }

    /// Picks up changes made to the files outside the app, such as a copy brought back from another computer.
    func checkDisk() { if let current { current.checkDisk() } else { refresh() } }

    /// Back to the home screen. Stays put if the last changes could not be saved.
    func close() {
        guard let store = current, store.flush() else { return }
        current = nil
        refresh()
    }

    /// Finishes any name still being typed, then closes.
    func goHome(then next: @escaping () -> Void = {}) {
        NSApp.mainWindow?.makeFirstResponder(nil)
        DispatchQueue.main.async {
            self.close()
            if self.current == nil { next() }
        }
    }

    // MARK: Where files are

    private func same(_ a: URL, _ b: URL) -> Bool {
        func key(_ u: URL) -> String { u.standardizedFileURL.resolvingSymlinksInPath().path.lowercased() }
        return key(a) == key(b)
    }

    private func isOwn(_ file: URL) -> Bool { same(file.deletingLastPathComponent(), folder) }

    private func saveList() throws { try JSONEncoder().encode(chosen.map(\.path)).write(to: list, options: .atomic) }

    private func remember(_ file: URL) {
        guard !isOwn(file), !chosen.contains(where: { same($0, file) }) else { return }
        chosen.append(file)
        attempt { try saveList() }
        refresh()
    }

    /// Takes a file off the home screen. The file itself is not touched.
    func forget(_ file: URL) {
        chosen.removeAll { same($0, file) }
        attempt { try saveList() }
        refresh()
    }

    /// Moves a project's file. The old one goes only once the new one is known to be good.
    func move(_ old: URL, to new: URL) {
        guard !same(old, new) else { return }
        guard !entries.contains(where: { same($0.file, new) }) else {
            problem = "Another of your projects is already kept in that file. Choose a different name or place."
            return
        }
        let open = current.flatMap { same($0.file, old) ? $0 : nil }
        // If the file changed on another computer, that has to be settled first.
        if let open, !open.flush(), open.isConflicted { return }
        attempt {
            let project = try open?.project ?? Project.read(old)
            try project.write(to: new)
            guard try Project.read(new) == project else { throw Trouble.damaged }
            try open?.moved(to: new)
            remember(new)
            func identity(_ u: URL) -> NSObjectProtocol? { try? URL(fileURLWithPath: u.path).resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier }
            let was = identity(old), now = identity(new)
            if let was, let now, !was.isEqual(now) {
                do { try FileManager.default.removeItem(at: old) } catch {
                    problem = "The project is now saved in its new place, but the old file could not be removed: \(old.path)"
                }
            }
            forget(old)
        }
    }

    // MARK: Managing

    func create(_ name: String, at place: URL? = nil) { create(Setup(name: name), at: place) }

    func create(_ setup: Setup, at place: URL? = nil) {
        if let place, entries.contains(where: { same($0.file, place) }) {
            problem = "Another of your projects is already kept in that file. Choose a different name or place."
            return
        }
        let p = setup.project(shop: prefs.homePlace), file = place ?? newFile()
        attempt {
            try p.write(to: file)
            remember(file)
            refresh()
            if show(file) { settingUp = false }
        }
    }

    func rename(_ entry: Entry, to name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, n != entry.project?.name else { return }
        attempt {
            var p = try Project.read(entry.file)
            p.name = n
            try p.write(to: entry.file)
        }
        refresh()
    }

    /// Moves the project's file to the Trash.
    func delete(_ entry: Entry) {
        attempt {
            try trash(entry.file)
            forget(entry.file)
        }
        refresh()
    }

    /// Renames your own shop, on every job done there in every project that doesn’t name a place of its own.
    func renameHome(_ new: String) {
        let s = new.trimmingCharacters(in: .whitespacesAndNewlines), old = prefs.homePlace
        guard !s.isEmpty, s != old else { return }
        if current?.project.place == nil { current?.project.renamePlace(old, to: s) }
        attempt {
            for e in entries where current.map({ !same($0.file, e.file) }) ?? true {
                guard let was = try? Project.read(e.file), was.place == nil else { continue }
                var p = was
                p.renamePlace(old, to: s)
                if p != was {
                    try p.write(to: e.file)
                    // Not an edit anyone made to this project, so it keeps its place in the list.
                    try FileManager.default.setAttributes([.modificationDate: e.edited], ofItemAtPath: e.file.path)
                }
            }
        }
        prefs.homePlace = s
        refresh()
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { problem = (error as? Trouble)?.text ?? error.localizedDescription }
    }
}

extension Project {
    static func read(_ file: URL) throws -> Project {
        try JSONDecoder().decode(Project.self, from: Data(contentsOf: file))
    }

    @discardableResult
    func write(to file: URL) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        do { try data.write(to: file, options: .atomic) } catch {
            // Now and then the file is written in full and the error comes after.
            guard (try? Data(contentsOf: file)) == data else { throw error }
        }
        return data
    }

    /// Nil when it is just the shop named in Settings.
    static func ownPlace(_ s: String, shop: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty || t == shop ? nil : t
    }

    mutating func renamePlace(_ old: String, to new: String) {
        for i in jobs.indices where jobs[i].place.trimmingCharacters(in: .whitespaces).lowercased() == old.lowercased() {
            jobs[i].place = new
        }
    }

    var displayName: String { name.trimmingCharacters(in: .whitespaces).isEmpty ? "Untitled project" : name }
}
