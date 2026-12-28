import SwiftUI

/// All the projects. Each is one file in the Projects folder, and at most one is open at a time.
@Observable
final class Library {
    struct Entry: Identifiable {
        var file: URL
        /// Nothing when the file could not be read. Such a file is shown but never written to.
        var project: Project?
        var edited: Date
        var id: String { file.lastPathComponent }
    }

    private(set) var entries: [Entry] = []
    private(set) var current: Store?
    var problem: String?
    /// Set by the menu to have the home screen ask for a new project.
    var askNew = false
    let prefs: Prefs
    @ObservationIgnored let folder: URL
    @ObservationIgnored private let trash: (URL) throws -> Void

    /// `legacy` is where the list was kept when the app was called Motorcycle Rebuild.
    init(root: URL, legacy: URL? = nil, prefs: Prefs = Prefs(),
         trash: @escaping (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) {
        self.prefs = prefs
        self.trash = trash
        folder = root.appending(path: "Projects", directoryHint: .isDirectory)
        carryOver(from: root, legacy: legacy)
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
        entries = files.filter { $0.pathExtension == "json" }.map { f in
            Entry(file: f, project: try? Project.read(f),
                  edited: (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }
        .sorted { ($0.edited, $0.id) > ($1.edited, $1.id) }
    }

    // MARK: Opening and closing

    func open(_ entry: Entry) {
        do {
            current = Store(file: entry.file, project: try Project.read(entry.file), prefs: prefs)
        } catch {
            problem = "This project could not be opened. Its file has been left as it is."
            refresh()
        }
    }

    /// Back to the home screen. Stays put if the last changes could not be saved.
    func close() {
        guard let store = current, store.flush() else { return }
        current = nil
        refresh()
    }

    /// Finishes any name still being typed, then closes.
    func goHome(thenNew: Bool = false) {
        NSApp.mainWindow?.makeFirstResponder(nil)
        DispatchQueue.main.async {
            self.close()
            if thenNew && self.current == nil { self.askNew = true }
        }
    }

    // MARK: Managing

    func create(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var p = Project()
        if !n.isEmpty { p.name = n }
        let file = newFile()
        attempt {
            try p.write(to: file)
            refresh()
            current = Store(file: file, project: p, prefs: prefs)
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
        attempt { try trash(entry.file) }
        refresh()
    }

    /// Renames your own shop, on every job done there in every project.
    func renameHome(_ new: String) {
        let s = new.trimmingCharacters(in: .whitespacesAndNewlines), old = prefs.homePlace
        guard !s.isEmpty, s != old else { return }
        current?.project.renamePlace(old, to: s)
        attempt {
            for e in entries where e.id != current?.file.lastPathComponent {
                guard var p = e.project else { continue }
                p.renamePlace(old, to: s)
                if p != e.project {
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
        do { try work() } catch { problem = error.localizedDescription }
    }
}

extension Project {
    static func read(_ file: URL) throws -> Project {
        try JSONDecoder().decode(Project.self, from: Data(contentsOf: file))
    }

    func write(to file: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: file, options: .atomic)
    }

    mutating func renamePlace(_ old: String, to new: String) {
        for i in jobs.indices where jobs[i].place.trimmingCharacters(in: .whitespaces).lowercased() == old.lowercased() {
            jobs[i].place = new
        }
    }

    var displayName: String { name.trimmingCharacters(in: .whitespaces).isEmpty ? "Untitled project" : name }
}
