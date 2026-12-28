import SwiftUI

/// Shows the home screen, or the project that is open.
struct RootView: View {
    @Bindable var library: Library

    var body: some View {
        Group {
            if let store = library.current {
                ContentView(store: store) { library.goHome() }.id(ObjectIdentifier(store))
            } else {
                HomeView(library: library)
            }
        }
        .modifier(ProblemAlert(library: library, inSetup: false))
        .sheet(isPresented: $library.settingUp) {
            NewProjectView(shop: library.prefs.homePlace, cancel: { library.settingUp = false }, create: { library.askWhere($0) })
                .modifier(ProblemAlert(library: library, inSetup: true))
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in library.checkDisk() }
    }
}

/// On whichever of the two is in front, so it is never stuck behind the setup screen.
struct ProblemAlert: ViewModifier {
    @Bindable var library: Library
    let inSetup: Bool

    func body(content: Content) -> some View {
        content.alert("Something went wrong", isPresented: Binding(get: { library.problem != nil && library.settingUp == inSetup }, set: { if !$0 { library.problem = nil } })) {
            Button("OK") {}
        } message: { Text(library.problem ?? "") }
    }
}

struct HomeView: View {
    let library: Library
    @State private var renaming: Library.Entry?
    @State private var deleting: Library.Entry?
    @State private var forgetting: Library.Entry?
    @State private var name = ""

    var body: some View {
        VStack(spacing: 0) {
            Rule()
            HStack(spacing: 20) {
                Text("Projects").font(Style.font(20, .semibold)).foregroundStyle(Style.text)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Button("Open file") { library.askOpen() }
                        .nativeButton()
                        .help("Open a project file from anywhere, such as one from another computer")
                    Button("New project") { library.settingUp = true }
                        .nativeButton(primary: true)
                }
                SettingsLink { Image(systemName: "gearshape") }
                    .nativeButton()
                    .help("Settings")
                    .accessibilityLabel("Settings")
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(Style.panel)
            Rule()
            if let v = library.updater.offer {
                UpdateBar(updater: library.updater, version: v)
                Rule()
            }
            if library.entries.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("No projects yet").font(Style.font(15, .semibold)).foregroundStyle(Style.text)
                    Text("Make one for anything with jobs to work through. Each project is one file, kept wherever you choose. To bring one from another computer, copy its file here and click Open file.")
                        .font(Style.font(13)).foregroundStyle(Style.muted)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 400), spacing: 16)], alignment: .leading, spacing: 16) {
                        ForEach(library.entries) { entry in
                            ProjectCard(entry: entry, open: { library.open(entry) },
                                        rename: { name = entry.project?.name ?? ""; renaming = entry },
                                        delete: { deleting = entry },
                                        move: { library.askMove(entry.file, name: entry.name) },
                                        find: { library.askOpen(replacing: entry.file) },
                                        forget: { forgetting = entry })
                        }
                    }
                    .padding(20)
                }
            }
        }
        .background(Style.back)
        .onAppear { library.refresh() }
        .alert("Remove \u{201C}\(forgetting?.name ?? "")\u{201D} from this screen?", isPresented: shown($forgetting), presenting: forgetting) { entry in
            Button("Remove", role: .destructive) { library.forget(entry.file) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its file is not deleted. You can bring it back with Open file.")
        }
        .alert("Rename project", isPresented: shown($renaming), presenting: renaming) { entry in
            TextField("Name", text: $name)
            Button("Rename") { library.rename(entry, to: name) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete \u{201C}\(deleting?.name ?? "")\u{201D}?", isPresented: shown($deleting), presenting: deleting) { entry in
            Button("Move to Trash", role: .destructive) { library.delete(entry) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The project\u{2019}s file, with all its jobs, goes to the Trash.")
        }
    }

    private func shown(_ entry: Binding<Library.Entry?>) -> Binding<Bool> {
        Binding(get: { entry.wrappedValue != nil }, set: { if !$0 { entry.wrappedValue = nil } })
    }
}

struct ProjectCard: View {
    let entry: Library.Entry
    let open: () -> Void
    let rename: () -> Void
    let delete: () -> Void
    var move: () -> Void = {}
    var find: () -> Void = {}
    var forget: () -> Void = {}
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                Text(entry.name)
                    .font(Style.font(15, .semibold)).foregroundStyle(Style.text)
                    .lineLimit(1)
                    .padding(.trailing, 30)
                if let p = entry.project { summary(p) } else if let t = entry.trouble {
                    Text(t.text).font(Style.font(12)).foregroundStyle(Style.color(.blocked))
                }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    if entry.trouble != .missing { Text("Edited \(Day(entry.edited).short())").foregroundStyle(Style.muted) }
                    Spacer(minLength: 0)
                    if let p = entry.project, p.timed, !p.jobs.allSatisfy(\.done) {
                        let plan = Plan(p), late = plan.daysPast(p.target) != nil
                        Text("Finishes \(plan.finish?.short() ?? "")").foregroundStyle(late ? Style.high : Style.muted)
                            .help(late ? "Past its target of \(p.target!.short())" : "")
                    }
                }
                .font(Style.font(12)).lineLimit(1)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 156 + 6 * Style.extra)
            .box(Style.group)
            .overlay {
                if hovering && entry.project != nil {
                    RoundedRectangle(cornerRadius: Style.group, style: .continuous).strokeBorder(Style.accent, lineWidth: 2)
                }
            }
        }
        .buttonStyle(BareButton())
        .disabled(entry.project == nil)
        .onHover { hovering = $0 }
        .overlay(alignment: .topTrailing) {
            Menu { actions } label: { Image(systemName: "ellipsis.circle").font(Style.font(15)).foregroundStyle(Style.muted) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .padding(15)
                .accessibilityLabel("More for \(entry.name)")
        }
        .contextMenu { actions }
        .help((entry.file.path as NSString).abbreviatingWithTildeInPath)
    }

    @ViewBuilder private var actions: some View {
        if entry.project != nil {
            Button("Open", action: open)
            Button("Rename\u{2026}", action: rename)
            Button("Move File\u{2026}", action: move)
        }
        if entry.trouble == .missing { Button("Find File\u{2026}", action: find) } else {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.file]) }
        }
        Divider()
        if entry.isChosen { Button("Remove from This Screen\u{2026}", action: forget) }
        if entry.trouble != .missing { Button("Delete\u{2026}", role: .destructive, action: delete) }
    }

    @ViewBuilder private func summary(_ p: Project) -> some View {
        let total = p.jobs.count, done = p.jobs.filter(\.done).count
        if total == 0 {
            Text("No jobs yet").font(Style.font(13)).foregroundStyle(Style.muted)
        } else {
            let states = p.jobs.map(p.status)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Style.line
                    Style.complete.frame(width: g.size.width * CGFloat(done) / CGFloat(total))
                }
            }
            .frame(height: 6)
            .clipShape(Capsule())
            .accessibilityHidden(true)
            Text("\(done) of \(total) completed").font(Style.font(13)).foregroundStyle(Style.text)
            if done < total {
                Text("\(states.filter { $0 == .working }.count) working, \(states.filter { $0 == .ready }.count) ready to start")
                    .font(Style.font(12)).foregroundStyle(Style.muted)
            }
        }
    }
}
