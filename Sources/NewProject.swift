import SwiftUI

/// What the setup screen asks before a project is made. All of it can be changed later.
struct Setup: Equatable {
    var name = ""
    var place = ""
    var sections: [String] = []
    var timed = false
    var start: Day?
    var target: Day?
    var workdays = Set(1...7)

    var isReady: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// `shop` is the one named in Settings, which a project uses unless it names its own.
    func project(shop: String) -> Project {
        var p = Project()
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { p.name = n }
        p.place = Project.ownPlace(place, shop: shop)
        p.sections = sections
        p.tidySections()
        p.timed = timed
        if timed { p.start = start; p.target = target; p.workdays = workdays }
        return p
    }
}

/// The short setup screen for a new project.
struct NewProjectView: View {
    @State private var setup: Setup
    @State private var section = ""
    /// The section the next one goes inside.
    @State private var within: String?
    @State private var latest: String?
    @FocusState private var focus: Field?
    private let cancel: () -> Void
    private let create: (Setup) -> Void

    private enum Field { case name, section, place }

    init(shop: String, cancel: @escaping () -> Void, create: @escaping (Setup) -> Void) {
        _setup = State(initialValue: Setup(place: shop))
        self.cancel = cancel
        self.create = create
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("New Project").font(Style.font(17, .semibold)).foregroundStyle(Style.text)
            VStack(alignment: .leading, spacing: 6) {
                heading("Name")
                field("Such as Kitchen remodel", $setup.name, .name).onSubmit(finish)
            }
            VStack(alignment: .leading, spacing: 6) {
                heading("Sections")
                if !setup.sections.isEmpty { sections }
                HStack(spacing: 8) {
                    field(within.map { "New subsection in \(SectionPath.name($0))" } ?? "Such as Planning", $section, .section).onSubmit {
                        if !isBlank { addSection() } else if within != nil { within = nil } else { finish() }
                    }
                    Button("Add", action: addSection).nativeButton().disabled(isBlank)
                    if within != nil { Button("Done") { within = nil; focus = .section }.nativeButton() }
                }
                note("Groups for the jobs, in the order you\u{2019}ll work through them. You can leave this for later.")
            }
            VStack(alignment: .leading, spacing: 6) {
                heading("Where most of the work is done")
                field("Such as Home", $setup.place, .place).onSubmit(finish)
                note("New jobs start with this. You can change it on any job.")
            }
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $setup.timed) { heading("Time management tools").frame(maxWidth: .infinity, alignment: .leading) }
                    .toggleStyle(.switch).controlSize(.small)
                if setup.timed {
                    DateRow(label: "Starts", day: $setup.start, usual: .today)
                    DateRow(label: "Finish by", day: $setup.target, usual: (setup.start ?? .today).advanced(by: 30))
                    HStack {
                        Text("Working days").font(Style.font(13)).foregroundStyle(Style.text)
                        Spacer(minLength: 8)
                        WeekdayPicker(days: setup.workdays) { n in
                            let new = setup.workdays.symmetricDifference([n])
                            if !new.isEmpty { setup.workdays = new }
                        }
                    }
                } else {
                    note("Turn on for a timeline with real dates. Off, you get a map of what depends on what.")
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", action: cancel).nativeButton().keyboardShortcut(.cancelAction)
                Button("Create\u{2026}", action: finish)
                    .nativeButton(primary: true)
                    .disabled(!setup.isReady)
                    .help("Next, choose where to keep the project\u{2019}s file")
            }
        }
        .padding(20)
        .frame(width: 440 + 24 * max(Style.extra, 0))
        .background(Style.back)
        .onAppear { focus = .name }
    }

    /// Scrolls past five, so the buttons below stay on the screen.
    @ViewBuilder private var sections: some View {
        let row = 31 + Style.extra
        if setup.sections.count <= 5 {
            rows(row).box(Style.group)
        } else {
            // Keeps to the one just added, which is at the end unless it went inside another.
            ScrollViewReader { proxy in
                ScrollView { rows(row) }
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: latest) { _, s in if let s { DispatchQueue.main.async { proxy.scrollTo(s) } } }
            }
                .frame(height: row * 5 - 1)
                .box(Style.group)
        }
    }

    private func rows(_ height: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(setup.sections, id: \.self) { s in
                let i = setup.sections.firstIndex(of: s)!
                if i > 0 { Rule() }
                HStack(spacing: 10) {
                    Text(SectionPath.name(s)).font(Style.font(13)).foregroundStyle(Style.text).lineLimit(1)
                        .padding(.leading, SectionHeader.inset(s))
                    Spacer(minLength: 8)
                    Button("Add inside") { within = s; focus = .section }
                        .buttonStyle(BareButton()).font(Style.font(12)).foregroundStyle(within == s ? Style.accent : Style.muted)
                        .accessibilityLabel("Add a subsection to \(s)")
                    MoveArrows(name: s, up: can(s, -1), down: can(s, 1)) { step in change { $0.shift(section: s, by: step, among: $0.sections) } }
                    Button("Remove") { change { $0.delete(section: s) } }
                        .buttonStyle(BareButton()).font(Style.font(12)).foregroundStyle(Style.muted)
                        .accessibilityLabel("Remove \(s)")
                }
                .padding(.horizontal, 10)
                .frame(height: height - 1)
                .id(s)
            }
        }
    }

    private var isBlank: Bool { section.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func can(_ s: String, _ step: Int) -> Bool {
        setup.project(shop: "").neighbour(ofSection: s, by: step, among: setup.sections) != nil
    }

    /// Changes the sections the way an open project would.
    private func change(_ edit: (inout Project) -> Void) {
        var p = setup.project(shop: "")
        edit(&p)
        setup.sections = p.sections
        if let w = within, !p.sections.contains(w) { within = nil }
    }

    private func addSection() {
        change { latest = $0.addSection(section, in: within) }
        section = ""
        focus = .section
    }

    private func finish() {
        guard setup.isReady else { return }
        // One typed but not added yet still counts.
        if !isBlank { addSection() }
        create(setup)
    }

    private func field(_ prompt: String, _ text: Binding<String>, _ which: Field) -> some View {
        TextField(prompt, text: text, prompt: Text(prompt).foregroundStyle(Style.muted))
            .textFieldStyle(.plain)
            .font(Style.font(13))
            .foregroundStyle(Style.text)
            .focused($focus, equals: which)
            .padding(.horizontal, 8)
            .frame(height: 28 + Style.extra)
            .box(focused: focus == which)
    }

    private func heading(_ s: String) -> some View {
        Text(s).font(Style.font(13, .semibold)).foregroundStyle(Style.text)
    }

    private func note(_ s: String) -> some View {
        Text(s).font(Style.font(12)).foregroundStyle(Style.muted).fixedSize(horizontal: false, vertical: true)
    }
}
