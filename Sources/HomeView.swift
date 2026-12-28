import SwiftUI

/// Shows the home screen, or the project that is open.
struct RootView: View {
    @Bindable var library: Library

    var body: some View {
        Group {
            if let store = library.current {
                ContentView(store: store) { library.goHome() }.id(store.file)
            } else {
                HomeView(library: library)
            }
        }
        .alert("Something went wrong", isPresented: Binding(get: { library.problem != nil }, set: { if !$0 { library.problem = nil } })) {
            Button("OK") {}
        } message: { Text(library.problem ?? "") }
    }
}

struct HomeView: View {
    let library: Library
    @State private var creating = false
    @State private var renaming: Library.Entry?
    @State private var deleting: Library.Entry?
    @State private var name = ""

    var body: some View {
        VStack(spacing: 0) {
            Rule()
            HStack(spacing: 20) {
                Text("Projects").font(.system(size: 20, weight: .semibold)).foregroundStyle(Style.text)
                Spacer(minLength: 0)
                Button("New project") { startNew() }
                    .nativeButton(primary: true)
                SettingsLink { Image(systemName: "gearshape") }
                    .nativeButton()
                    .help("Settings")
                    .accessibilityLabel("Settings")
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(Style.panel)
            Rule()
            if library.entries.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("No projects yet").font(.system(size: 15, weight: .semibold)).foregroundStyle(Style.text)
                    Text("Make one for anything with jobs to work through. Each project keeps its own jobs, parts and map.")
                        .font(.system(size: 13)).foregroundStyle(Style.muted)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 400), spacing: 16)], alignment: .leading, spacing: 16) {
                        ForEach(library.entries) { entry in
                            ProjectCard(entry: entry, open: { library.open(entry) },
                                        rename: { name = entry.project?.name ?? ""; renaming = entry },
                                        delete: { deleting = entry })
                        }
                    }
                    .padding(20)
                }
            }
        }
        .background(Style.back)
        .onAppear { library.refresh(); if library.askNew { startNew() } }
        .onChange(of: library.askNew) { _, ask in if ask { startNew() } }
        .alert("New project", isPresented: $creating) {
            TextField("Name", text: $name)
            Button("Create") { library.create(name) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename project", isPresented: shown($renaming), presenting: renaming) { entry in
            TextField("Name", text: $name)
            Button("Rename") { library.rename(entry, to: name) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete \u{201C}\(deleting?.project?.displayName ?? "this file")\u{201D}?", isPresented: shown($deleting), presenting: deleting) { entry in
            Button("Move to Trash", role: .destructive) { library.delete(entry) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The project and all its jobs go to the Trash.")
        }
    }

    private func startNew() { library.askNew = false; name = ""; creating = true }

    private func shown(_ entry: Binding<Library.Entry?>) -> Binding<Bool> {
        Binding(get: { entry.wrappedValue != nil }, set: { if !$0 { entry.wrappedValue = nil } })
    }
}

struct ProjectCard: View {
    let entry: Library.Entry
    let open: () -> Void
    let rename: () -> Void
    let delete: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                Text(entry.project?.displayName ?? "Unreadable file")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Style.text)
                    .lineLimit(1)
                    .padding(.trailing, 30)
                if let p = entry.project { summary(p) } else {
                    Text("This file is damaged. It has been left as it is.")
                        .font(.system(size: 12)).foregroundStyle(Style.color(.blocked))
                }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Text("Edited \(Day(entry.edited).short())").foregroundStyle(Style.muted)
                    Spacer(minLength: 0)
                    if let p = entry.project, p.usesDates, !p.jobs.allSatisfy(\.done) {
                        let plan = Plan(p), late = plan.daysPast(p.target) != nil
                        Text("Finishes \(plan.finish?.short() ?? "")").foregroundStyle(late ? Style.high : Style.muted)
                            .help(late ? "Past its target of \(p.target!.short())" : "")
                    }
                }
                .font(.system(size: 12)).lineLimit(1)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 156)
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
            Menu { actions } label: { Image(systemName: "ellipsis.circle").font(.system(size: 15)).foregroundStyle(Style.muted) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .padding(15)
                .accessibilityLabel("More for \(entry.project?.displayName ?? "unreadable file")")
        }
        .contextMenu { actions }
    }

    @ViewBuilder private var actions: some View {
        if entry.project != nil {
            Button("Open", action: open)
            Button("Rename\u{2026}", action: rename)
        }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.file]) }
        Divider()
        Button("Delete\u{2026}", role: .destructive, action: delete)
    }

    @ViewBuilder private func summary(_ p: Project) -> some View {
        let total = p.jobs.count, done = p.jobs.filter(\.done).count
        if total == 0 {
            Text("No jobs yet").font(.system(size: 13)).foregroundStyle(Style.muted)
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
            Text("\(done) of \(total) completed").font(.system(size: 13)).foregroundStyle(Style.text)
            if done < total {
                Text("\(states.filter { $0 == .working }.count) working, \(states.filter { $0 == .ready }.count) ready to start")
                    .font(.system(size: 12)).foregroundStyle(Style.muted)
            }
        }
    }
}
