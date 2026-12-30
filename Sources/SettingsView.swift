import SwiftUI

struct SettingsView: View {
    let library: Library
    @Bindable var prefs: Prefs
    @State private var tab = Tab.general

    enum Tab { case project, general, appearance, map }

    var body: some View {
        TabView(selection: $tab) {
            ProjectSettings(library: library).tabItem { Label("Project", systemImage: "folder") }.tag(Tab.project)
            GeneralSettings(library: library, prefs: prefs).tabItem { Label("General", systemImage: "gearshape") }.tag(Tab.general)
            AppearanceSettings(prefs: prefs).tabItem { Label("Appearance", systemImage: "circle.lefthalf.filled") }.tag(Tab.appearance)
            MapSettings(prefs: prefs).tabItem { Label("Map and Timeline", systemImage: "chart.bar.doc.horizontal") }.tag(Tab.map)
        }
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        // From inside a project, the gear is most likely about that project.
        .onAppear { tab = library.current == nil ? .general : .project }
    }
}

/// Settings that belong to the open project and are saved with it.
struct ProjectSettings: View {
    let library: Library

    var body: some View {
        Form {
            if let store = library.current {
                Section(header: Text(store.project.displayName).font(Style.font(13, .semibold))) {
                    PlaceField(store: store)
                    Toggle("Time management tools", isOn: Binding(get: { store.project.timed }, set: { store.project.timed = $0 }))
                    Text("On: a timeline, and a schedule on every job. Off: the dependency map, and no dates. Any dates you\u{2019}ve set are kept while this is off.")
                        .font(Style.font(12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if store.project.timed {
                        LabeledContent("Working days") {
                            WeekdayPicker(days: store.project.workdays) { store.toggleWorkday($0) }
                        }
                    }
                }
                Section(header: Text("Project File").font(Style.font(13, .semibold))) {
                    LabeledContent("Saved in") {
                        Text((store.file.path as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                    }
                    HStack {
                        Button("Move\u{2026}") { store.saveElsewhere() }
                        Button("Show in Finder") {
                            store.flush()
                            NSWorkspace.shared.activateFileViewerSelecting([store.file])
                        }
                    }
                    Text("Everything in this project is in this one file, and changes are saved to it as you make them. To use it on another computer, copy the file there and open it with Project Master.")
                        .font(Style.font(12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Open a project to change its settings or where its file is saved.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .font(Style.font(13))
        .buttonStyle(NativeButton())
    }
}

/// The open project's usual place of work.
struct PlaceField: View {
    let store: Store

    var body: some View {
        TextField("Work is usually done at", text: Binding(get: { store.typedHome ?? store.home }, set: { store.typedHome = $0 }))
            .onSubmit(store.commitHome)
            .onDisappear(perform: store.commitHome)
    }
}

struct GeneralSettings: View {
    let library: Library
    @Bindable var prefs: Prefs
    @State private var home = ""
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            Section(header: Text("Projects").font(Style.font(13, .semibold))) {
                TextField("Your shop is called", text: $home)
                    .onSubmit { library.renameHome(home) }
            }
            Section(header: Text("New Jobs").font(Style.font(13, .semibold))) {
                Picker("Priority", selection: $prefs.newPriority) {
                    ForEach(Priority.allCases, id: \.self) { Text($0.label) }
                }
                Toggle("Sub jobs copy the main job\u{2019}s place and priority", isOn: $prefs.inherit)
            }
            Section(header: Text("List").font(Style.font(13, .semibold))) {
                Toggle("Move completed jobs to the bottom of their section", isOn: $prefs.completedLast)
            }
            Section(header: Text("Updates").font(Style.font(13, .semibold))) {
                Toggle("Check for updates once a day", isOn: $prefs.autoUpdate)
                LabeledContent("Version \(library.updater.current.description)") {
                    Button("Check Now") {
                        library.updater.check()
                        openWindow(id: UpdateView.window)
                    }
                }
            }
            Section {
                Button("Restore Default Settings") { prefs.reset() }
            } footer: {
                Text("Does not change your jobs, your projects\u{2019} names or your shop\u{2019}s name.")
                    .font(Style.font(11)).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .font(Style.font(13))
        .buttonStyle(NativeButton())
        .onAppear { home = prefs.homePlace }
        .onDisappear { library.renameHome(home) }
    }
}

struct AppearanceSettings: View {
    @Bindable var prefs: Prefs
    var body: some View {
        Form {
            Picker("Appearance", selection: $prefs.appearance) {
                Text("Match System").tag(Appearance.system)
                Text("Light").tag(Appearance.light)
                Text("Dark").tag(Appearance.dark)
            }
            .pickerStyle(.segmented)
            Picker("Text size", selection: $prefs.textSize) {
                ForEach(TextSize.allCases, id: \.self) { Text($0.label) }
            }
            .pickerStyle(.segmented)
        }
        .formStyle(.grouped)
        .font(Style.font(13))
        .buttonStyle(NativeButton())
    }
}

struct MapSettings: View {
    @Bindable var prefs: Prefs
    var body: some View {
        Form {
            Picker("Color bars by", selection: $prefs.barColor) {
                Text("Status").tag(BarColor.status)
                Text("Priority").tag(BarColor.priority)
            }
            .pickerStyle(.segmented)
            Toggle("Show arrows between jobs", isOn: $prefs.mapArrows)
            Toggle("Show completed jobs", isOn: $prefs.mapCompleted)
            Section(header: Text("Map").font(Style.font(13, .semibold))) { Slider(value: $prefs.stepWidth, in: Prefs.steps) { Text("Step width") } }
            Section(header: Text("Timeline").font(Style.font(13, .semibold))) {
                Toggle("Outline critical jobs", isOn: $prefs.showCritical)
                Toggle("Show the saved plan", isOn: $prefs.showSaved)
                Slider(value: $prefs.dayWidth, in: Prefs.dayWidths) { Text("Day width") }
            }
        }
        .formStyle(.grouped)
        .font(Style.font(13))
        .buttonStyle(NativeButton())
    }
}
