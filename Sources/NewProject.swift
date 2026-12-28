import SwiftUI

/// What the setup screen asks before a project is made. All of it can be changed later.
struct Setup: Equatable {
    var name = ""
    var starter = false
    var timed = false
    var target: Day?

    var isReady: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func project(homePlace: String) -> Project {
        var p = Project()
        if starter {
            Starter.fill(&p)
            for i in p.jobs.indices where p.jobs[i].place == Job.homePlace { p.jobs[i].place = homePlace }
        }
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { p.name = n }
        p.timed = timed
        if timed { p.target = target }
        return p
    }
}

/// The short setup screen for a new project.
struct NewProjectView: View {
    @State private var setup = Setup()
    @FocusState private var naming: Bool
    let cancel: () -> Void
    let create: (Setup) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("New Project").font(Style.font(17, .semibold)).foregroundStyle(Style.text)
            VStack(alignment: .leading, spacing: 6) {
                heading("Name")
                TextField("Name", text: $setup.name, prompt: Text("Such as 1978 CB750 or Kitchen").foregroundStyle(Style.muted))
                    .textFieldStyle(.plain)
                    .font(Style.font(13))
                    .focused($naming)
                    .padding(.horizontal, 8)
                    .frame(height: 28 + Style.extra)
                    .box(focused: naming)
            }
            VStack(alignment: .leading, spacing: 6) {
                heading("Start with")
                Segments(options: [false, true], selection: setup.starter, label: { $0 ? "Motorcycle rebuild" : "No jobs" }) { setup.starter = $0 }
                note(setup.starter ? "A typical list of jobs with the prerequisites already set. Change or delete anything in it."
                     : "An empty project. Add your own jobs once it opens.")
            }
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: $setup.timed) { heading("Time management tools").frame(maxWidth: .infinity, alignment: .leading) }
                    .toggleStyle(.switch).controlSize(.small)
                note(setup.timed ? "A timeline, and a schedule on every job." : "A dependency map, and no dates. You can turn these on later in Settings.")
                if setup.timed {
                    DateRow(label: "Finish by", day: $setup.target, usual: Day.today.advanced(by: 30))
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", action: cancel).nativeButton().keyboardShortcut(.cancelAction)
                Button("Create\u{2026}") { if setup.isReady { create(setup) } }
                    .nativeButton(primary: true)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!setup.isReady)
                    .help("Next, choose where to keep the project\u{2019}s file")
            }
        }
        .padding(20)
        .frame(width: 420 + 20 * max(Style.extra, 0))
        .background(Style.back)
        .onAppear { naming = true }
    }

    private func heading(_ s: String) -> some View {
        Text(s).font(Style.font(13, .semibold)).foregroundStyle(Style.text)
    }

    private func note(_ s: String) -> some View {
        Text(s).font(Style.font(12)).foregroundStyle(Style.muted).fixedSize(horizontal: false, vertical: true)
    }
}
