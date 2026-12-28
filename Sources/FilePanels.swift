import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let project = UTType(exportedAs: "local.project-master.project", conformingTo: .json)
}

/// Asking where files go. Everything done with the answers is in Library.
extension Library {
    static let fileExtension = "projectmaster"

    /// The last step of the setup screen, which stays up if this is cancelled.
    func askWhere(_ setup: Setup) {
        let name = setup.name.trimmingCharacters(in: .whitespacesAndNewlines)
        savePanel(title: "New Project", name: name.replacingOccurrences(of: "/", with: "-"), button: "Create",
                  message: "Choose where to keep this project\u{2019}s file.") { url in
            self.create(setup, at: url)
        }
    }

    func askMove(_ file: URL, name: String) {
        savePanel(title: "Move Project File", name: name.replacingOccurrences(of: "/", with: "-"), button: "Move",
                  message: "Choose where to keep this project\u{2019}s file. It moves there, and changes are saved to it from now on.") { url in
            self.move(file, to: url)
        }
    }

    func askOpen(replacing missing: URL? = nil) {
        let panel = NSOpenPanel()
        panel.title = "Open Project File"
        panel.message = "Choose a project file. Changes will be saved to it where it is."
        panel.allowedContentTypes = [.project, .json]
        panel.directoryURL = startFolder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        prefs.lastFolder = url.deletingLastPathComponent().path
        if openFile(url), let missing { forget(missing) }
    }

    private func savePanel(title: String, name: String, button: String, message: String, then: (URL) -> Void) {
        let panel = NSSavePanel()
        panel.title = title
        panel.message = message
        panel.prompt = button
        panel.nameFieldLabel = "Name:"
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [.project]
        panel.isExtensionHidden = true
        panel.canCreateDirectories = true
        panel.directoryURL = startFolder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        prefs.lastFolder = url.deletingLastPathComponent().path
        then(url)
    }

    /// Wherever a file was last chosen, or Documents.
    private var startFolder: URL {
        FileManager.default.fileExists(atPath: prefs.lastFolder) ? URL(fileURLWithPath: prefs.lastFolder, isDirectory: true) : .documentsDirectory
    }
}
