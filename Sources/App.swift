import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let library = Library.standard()
    func applicationDidFinishLaunching(_ n: Notification) { Self.library.prefs.apply() }
    func applicationDidBecomeActive(_ n: Notification) { Task { await Self.library.updater.checkIfDue() } }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
    func application(_ app: NSApplication, open urls: [URL]) { if let u = urls.first { Self.library.openFile(u) } }

    /// Quitting saves first, and asks if it can't.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        app.mainWindow?.makeFirstResponder(nil)
        guard let store = Self.library.current, !store.flush() else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Your latest changes to \u{201C}\(store.project.displayName)\u{201D} aren\u{2019}t saved."
        alert.informativeText = "Go back to save them somewhere else, or quit and lose them."
        alert.addButton(withTitle: "Go Back")
        alert.addButton(withTitle: "Quit Without Saving").hasDestructiveAction = true
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
}

@main
struct ProjectMasterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let library = AppDelegate.library
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        let store = library.current
        Window("Project Master", id: "main") {
            RootView(library: library).frame(minWidth: 860, minHeight: 560)
        }
        .defaultSize(width: 1320, height: 820)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates\u{2026}") {
                    library.updater.check()
                    openWindow(id: UpdateView.window)
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("New Job") { store?.focusAdd += 1 }.keyboardShortcut("n").disabled(store == nil)
                Button("New Section") { store?.askSection() }
                    .keyboardShortcut("n", modifiers: [.command, .option]).disabled(store == nil)
                Button("New Project\u{2026}") { library.goHome { library.settingUp = true } }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Open Project File\u{2026}") { library.goHome { library.askOpen() } }.keyboardShortcut("o")
                Divider()
                Button("Move Project File\u{2026}") { store?.saveElsewhere() }.disabled(store == nil)
                Button("Show Project File in Finder") {
                    guard let store else { return }
                    store.flush()
                    NSWorkspace.shared.activateFileViewerSelecting([store.file])
                }
                .disabled(store == nil)
            }
            CommandGroup(replacing: .help) {}
            CommandGroup(before: .toolbar) {
                Button("All Projects") { library.goHome() }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                    .disabled(store == nil)
                Button("\(store?.showDrawer == true ? "Hide" : "Show") \(store?.drawer == .timeline ? "Timeline" : "Dependency Map")") {
                    store?.showDrawer.toggle()
                }
                .keyboardShortcut("d")
                .disabled(store == nil)
                Divider()
            }
            CommandMenu("Job") {
                Button("Complete or Reopen") { if let store, let id = store.selection { store.toggle(id) } }
                    .keyboardShortcut(.return)
                    .disabled(store?.selection == nil)
                Divider()
                Button("Move Up") { if let store, let id = store.selection { store.shift(id, by: -1) } }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                    .disabled(store?.selection.map { store!.canShift($0, by: -1) } != true)
                Button("Move Down") { if let store, let id = store.selection { store.shift(id, by: 1) } }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                    .disabled(store?.selection.map { store!.canShift($0, by: 1) } != true)
                Divider()
                Button("Previous Job") { store?.step(-1) }.keyboardShortcut("[").disabled(store == nil)
                Button("Next Job") { store?.step(1) }.keyboardShortcut("]").disabled(store == nil)
            }
        }
        Window("Software Update", id: UpdateView.window) { UpdateView(updater: library.updater) }
            .windowResizability(.contentSize)
            .commandsRemoved()
        Settings { SettingsView(library: library, prefs: library.prefs) }
    }
}

struct ContentView: View {
    let store: Store
    let goHome: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Larger text needs a little more room.
    static var listMin: CGFloat { 290 + 24 * max(Style.extra, 0) }
    static var mapMin: CGFloat { 280 + 20 * max(Style.extra, 0) }
    static var detailMin: CGFloat { 380 + 20 * max(Style.extra, 0) }

    var body: some View {
        VStack(spacing: 0) {
            Rule()
            HeaderBar(store: store, goHome: goHome)
            Rule()
            GeometryReader { g in
                let prefs = store.prefs, total = g.size.width
                let listMax = max(Self.listMin, total - Self.detailMin - 1)
                let list = min(max(prefs.listWidth, Self.listMin), listMax)
                let room = total - list - 1
                let map = min(max(prefs.mapWidth, Self.mapMin), room)
                let open = store.showDrawer && !store.project.jobs.isEmpty
                // The map pushes the job aside when there is space for both, and covers it when there is not.
                let push = open && room - map >= Self.detailMin
                HStack(spacing: 0) {
                    ListPane(store: store).frame(width: list)
                    Rule(vertical: true)
                    // The stack keeps the drawer in place when another job is picked.
                    ZStack { detail }
                        .padding(.trailing, push ? map : 0)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay(alignment: .trailing) {
                            if open {
                                MapPane(store: store).frame(width: map)
                                    .transition(.move(edge: .trailing))
                            }
                        }
                        .clipped()
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: open)
                .overlay(alignment: .topLeading) {
                    // Both sit mostly outside the pane they resize, clear of its scroll bar.
                    // When the map reaches the list the two edges meet, so each strip keeps to its own side.
                    let meet = open && room - map < 2 * ResizeHandle.grip
                    ResizeHandle(width: list, usual: Prefs.usualList, grows: 1) {
                        prefs.listWidth = min(max($0, Self.listMin), listMax)
                    }
                    .frame(width: ResizeHandle.grip).offset(x: meet ? list - ResizeHandle.grip : list - 2)
                    if open {
                        ResizeHandle(width: map, usual: Prefs.usualMap, grows: -1) {
                            prefs.mapWidth = min(max($0, Self.mapMin), room)
                        }
                        .frame(width: ResizeHandle.grip).offset(x: meet ? total - map : total - map - ResizeHandle.grip + 3)
                    }
                }
            }
        }
        .background(Style.back)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in store.today = .today }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in store.today = .today }
        .alert(store.removal.map { store.question($0).title } ?? "",
               isPresented: Binding(get: { store.removal != nil }, set: { if !$0 { store.removal = nil } }),
               presenting: store.removal) { r in
            Button(store.question(r).button, role: .destructive) { store.confirm(r) }
            Button("Cancel", role: .cancel) {}
        } message: { r in Text(store.question(r).message) }
    }

    @ViewBuilder private var detail: some View {
        if let job = store.selection.flatMap({ store.project.job($0) }) {
            DetailPane(store: store, job: job).id(job.id)
        } else {
            Text(store.project.jobs.isEmpty ? "" : "Select a job to see its details.")
                .font(Style.font(13)).foregroundStyle(Style.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Style.back)
        }
    }
}

/// An invisible strip over the edge of a pane. Drag to resize, double-click for the usual size.
struct ResizeHandle: NSViewRepresentable {
    static let grip: CGFloat = 10
    let width: CGFloat
    let usual: CGFloat
    /// 1 when dragging right makes the pane wider, -1 when dragging left does.
    let grows: CGFloat
    let resize: (CGFloat) -> Void

    final class Strip: NSView {
        var handle: ResizeHandle?
        private var start: (x: CGFloat, width: CGFloat)?

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
        override func mouseDown(with event: NSEvent) {
            guard let handle else { return }
            if event.clickCount == 2 { start = nil; handle.resize(handle.usual); return }
            start = (event.locationInWindow.x, handle.width)
        }
        override func mouseDragged(with event: NSEvent) {
            guard let start, let handle else { return }
            handle.resize(start.width + (event.locationInWindow.x - start.x) * handle.grows)
        }
        override func mouseUp(with event: NSEvent) { start = nil }
    }

    func makeNSView(context: Context) -> Strip {
        let v = Strip()
        v.toolTip = "Drag to resize. Double-click for the usual size."
        return v
    }
    func updateNSView(_ v: Strip, context: Context) { v.handle = self }
}
