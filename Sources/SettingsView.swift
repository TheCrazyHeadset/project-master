import SwiftUI

struct SettingsView: View {
    let library: Library
    @Bindable var prefs: Prefs

    var body: some View {
        TabView {
            GeneralSettings(library: library, prefs: prefs).tabItem { Label("General", systemImage: "gearshape") }
            AppearanceSettings(prefs: prefs).tabItem { Label("Appearance", systemImage: "circle.lefthalf.filled") }
            MapSettings(prefs: prefs).tabItem { Label("Map and Timeline", systemImage: "chart.bar.doc.horizontal") }
        }
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct GeneralSettings: View {
    let library: Library
    @Bindable var prefs: Prefs
    @State private var home = ""

    var body: some View {
        Form {
            Section("Projects") {
                TextField("Your shop is called", text: $home)
                    .onSubmit { library.renameHome(home) }
                LabeledContent("Project files") {
                    Button("Show in Finder") {
                        library.current?.flush()
                        NSWorkspace.shared.open(library.folder)
                    }
                }
            }
            Section("New Jobs") {
                Picker("Priority", selection: $prefs.newPriority) {
                    ForEach(Priority.allCases, id: \.self) { Text($0.label) }
                }
                Toggle("Sub jobs copy the main job\u{2019}s place and priority", isOn: $prefs.inherit)
            }
            Section("List") {
                Toggle("Move completed jobs to the bottom of their section", isOn: $prefs.completedLast)
            }
            Section {
                Button("Restore Default Settings") { prefs.reset() }
            } footer: {
                Text("Does not change your jobs, your projects\u{2019} names or your shop\u{2019}s name.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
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
            Picker("List text size", selection: $prefs.textSize) {
                ForEach(TextSize.allCases, id: \.self) { Text($0.label) }
            }
            .pickerStyle(.segmented)
        }
        .formStyle(.grouped)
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
            Section("Map") { Slider(value: $prefs.stepWidth, in: Prefs.steps) { Text("Step width") } }
            Section("Timeline") {
                Toggle("Outline critical jobs", isOn: $prefs.showCritical)
                Toggle("Show the saved plan", isOn: $prefs.showSaved)
                Slider(value: $prefs.dayWidth, in: Prefs.dayWidths) { Text("Day width") }
            }
        }
        .formStyle(.grouped)
    }
}
