import SwiftUI

struct HeaderBar: View {
    @Bindable var store: Store
    let goHome: () -> Void

    var body: some View {
        let total = store.project.jobs.count
        let done = store.count(.done)
        HStack(spacing: 20) {
            Button(action: goHome) { Image(systemName: "house") }
                .nativeButton()
                .help("All projects")
                .accessibilityLabel("All projects")
            TextField("Project name", text: $store.project.name,
                      prompt: Text("Project name").foregroundStyle(Style.muted))
                .textFieldStyle(.plain)
                .font(Style.font(20, .semibold))
                .foregroundStyle(Style.text)
                .help("Click to rename")
            if total > 0 {
                Text("\(done) of \(total) completed")
                    .font(Style.font(13).monospacedDigit())
                    .foregroundStyle(Style.muted)
                    .fixedSize()
                ZStack(alignment: .leading) {
                    Style.line
                    Style.complete.frame(width: 160 * CGFloat(done) / CGFloat(total))
                }
                .frame(width: 160, height: 6)
                .clipShape(Capsule())
                .accessibilityHidden(true)
                let name = store.drawer == .timeline ? "timeline" : "map"
                Button("\(store.showDrawer ? "Hide" : "Show") \(name)") { store.showDrawer.toggle() }
                    .nativeButton()
                    .fixedSize()
                    .help(store.drawer == .timeline ? "Show or hide the timeline" : "Show or hide the dependency map")
            } else {
                Spacer(minLength: 0)
            }
            SettingsLink { Image(systemName: "gearshape") }
                .nativeButton()
                .help("Settings")
                .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(Style.panel)
    }
}

struct ListPane: View {
    @Bindable var store: Store
    @State private var newTitle = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var addFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if !store.project.jobs.isEmpty {
                VStack(spacing: 8) {
                    // Narrow lists drop the counts, then put the sort under the search.
                    ViewThatFits(in: .horizontal) { filters(counts: true); filters(counts: false) }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { search.frame(minWidth: 100, idealWidth: 100, maxWidth: .infinity); sorting }
                        VStack(alignment: .leading, spacing: 8) { search; sorting }
                    }
                }
                .padding(12)
                Rule()
            }
            list
            if let notice = store.notice {
                Rule()
                NoticeBar(store: store, notice: notice)
            }
            Rule()
            addBar
        }
        .background(Style.back)
    }

    private func filters(counts: Bool) -> some View {
        Segments(options: Filter.allCases, selection: store.filter, fill: true, label: \.rawValue,
                 count: { counts ? store.count($0) : nil }) { store.filter = $0 }
    }

    private var search: some View { FlatField(prompt: "Search", text: $store.search) }

    private var sorting: some View {
        HStack(spacing: 8) {
            Text("Sort").font(Style.font(12)).foregroundStyle(Style.muted).fixedSize()
            Segments(options: SortOrder.allCases.filter { $0 != .date || store.project.timed }, selection: store.sort, label: \.rawValue) { store.sort = $0 }
        }
    }

    @ViewBuilder private var list: some View {
        if !store.isOutline && !store.project.jobs.isEmpty && store.visibleJobs.isEmpty {
            Text(store.search.isEmpty ? emptyText : "Nothing matches \u{201C}\(store.search)\u{201D}.")
                .font(Style.font(13)).foregroundStyle(Style.muted)
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        let shown = store.visibleSections
                        ForEach(store.project.sections, id: \.self) { section in
                            let rows = store.rows(in: section)
                            if shown.contains(section) {
                                SectionHeader(store: store, section: section, shown: shown)
                                if rows.isEmpty && store.project.subsections(of: section).isEmpty { empty(section) }
                                ForEach(rows) { row in
                                    VStack(spacing: 0) {
                                        JobRow(store: store, job: row.job, depth: row.depth, inset: SectionHeader.inset(section))
                                        Rule()
                                    }
                                    .id(row.id)
                                }
                                if let s = store.subsectionIn, shown.last(where: { SectionPath.isIn($0, s) }) == section {
                                    NewSectionRow(store: store, parent: s).id("new subsection")
                                    Rule()
                                }
                            }
                        }
                        if store.isOutline || store.project.jobs.isEmpty {
                            if store.project.sections.isEmpty {
                                Text("No jobs yet. Add one below, or make sections first to keep them in groups.")
                                    .font(Style.font(13)).foregroundStyle(Style.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding([.horizontal, .top], 16)
                            }
                            NewSectionRow(store: store).id("new section")
                        }
                    }
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: store.visibleSections + store.visibleJobs.map(\.id.uuidString))
                }
                .onChange(of: store.selection) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
                .onChange(of: store.focusSection) { proxy.scrollTo("new section") }
                .onChange(of: store.subsectionIn) { _, s in
                    if s != nil { DispatchQueue.main.async { proxy.scrollTo("new subsection") } }
                }
            }
        }
    }

    private func empty(_ section: String) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("No jobs yet").foregroundStyle(Style.muted)
                Spacer()
                Button("Add a job") { store.askJob(in: section) }
                    .buttonStyle(BareButton()).foregroundStyle(Style.accent)
                    .accessibilityLabel("Add a job to \(section)")
            }
            .font(Style.font(13))
            .padding(.leading, 12 + SectionHeader.inset(section))
            .padding(.trailing, 12)
            .padding(.vertical, 8)
            .background(Style.panel)
            Rule()
        }
    }

    private var emptyText: String {
        switch store.filter {
        case .ready: "Nothing is ready to start."
        case .blocked: "Nothing is blocked."
        case .working: "Nothing is being worked on."
        case .done: "Nothing is completed yet."
        case .all: ""
        }
    }

    private var addBar: some View {
        HStack(spacing: 8) {
            TextField("Add a job", text: $newTitle,
                      prompt: Text("Add a job to \(store.addSection)").foregroundStyle(Style.muted))
                .textFieldStyle(.plain)
                .font(Style.font(13))
                .foregroundStyle(Style.text)
                .focused($addFocused)
                .onSubmit(add)
                .padding(.horizontal, 8)
                .frame(height: 28 + Style.extra)
                .box(focused: addFocused)
            Button("Add", action: add)
                .nativeButton()
                .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(12)
        .onChange(of: store.focusAdd) { addFocused = true }
    }

    private func add() {
        store.add(newTitle)
        newTitle = ""
        addFocused = true
    }
}

/// At the end of the list, or of the section it will be in.
struct NewSectionRow: View {
    let store: Store
    var parent: String?
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            TextField(prompt, text: $name, prompt: Text(prompt).foregroundStyle(Style.muted))
                .textFieldStyle(.plain)
                .font(Style.font(13))
                .foregroundStyle(Style.text)
                .focused($focused)
                .onSubmit(add)
                .padding(.horizontal, 8)
                .frame(height: 28 + Style.extra)
                .box(focused: focused)
            Button(parent == nil ? "Add section" : "Add", action: add)
                .nativeButton()
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            if parent != nil { Button("Cancel") { store.subsectionIn = nil }.nativeButton() }
        }
        .padding(12)
        .padding(.leading, parent.map { SectionHeader.inset($0) + SectionHeader.indent } ?? 0)
        .onChange(of: store.focusSection) { if parent == nil { focused = true } }
        .onAppear { if parent != nil { focused = true } }
        .onExitCommand { if parent != nil { store.subsectionIn = nil } }
    }

    private var prompt: String { parent.map { "New subsection in \(SectionPath.name($0))" } ?? "New section" }

    private func add() {
        if parent == nil { store.newSection(name) } else { store.newSubsection(name) }
        name = ""
    }
}

struct SectionHeader: View {
    static let indent: CGFloat = 18
    /// How far in a section and its jobs sit.
    static func inset(_ section: String) -> CGFloat { CGFloat(min(SectionPath.depth(section), 5)) * indent }

    let store: Store
    let section: String
    /// Every section in the list right now, in order.
    let shown: [String]
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        let jobs = store.project.jobs(inside: section)
        HStack {
            TextField("Section", text: $name)
                .textFieldStyle(.plain)
                .font(Style.font(13, .semibold))
                .foregroundStyle(Style.text)
                .focused($focused)
                .onSubmit { focused = false }
                .help("Click to rename this section")
            more
            MoveArrows(name: section, up: can(-1), down: can(1), why: can(-1) || can(1) ? nil : "This is the only one here") {
                store.project.shift(section: section, by: $0, among: shown)
            }
            if jobs.isEmpty {
                Button("Delete") { store.removal = .section(section) }
                    .buttonStyle(BareButton())
                    .font(Style.font(12)).foregroundStyle(Style.muted)
                    .accessibilityLabel("Delete the section \(section)")
            } else {
                Text("\(jobs.filter(\.done).count)/\(jobs.count)")
                    .font(Style.font(12).monospacedDigit())
                    .foregroundStyle(Style.muted)
            }
        }
        .padding(.leading, 12 + Self.inset(section))
        .padding(.trailing, 12)
        .padding(.top, SectionPath.parent(section) == nil ? 14 : 10)
        .padding(.bottom, 6)
        .overlay(alignment: .bottom) { Rule() }
        .onAppear { name = SectionPath.name(section) }
        .onChange(of: focused) { _, now in
            guard !now else { return }
            let new = name
            name = SectionPath.name(section)
            store.project.rename(section: section, to: new)
        }
    }

    private var more: some View {
        let project = store.project
        return Menu {
            Button("Add a Job") { store.askJob(in: section) }
            Button("Add a Subsection") { store.askSubsection(in: section) }
            Divider()
            let places = project.sections.filter { project.canMove(section: section, into: $0) }
            Menu("Move Into") { ForEach(places, id: \.self) { p in Button(p) { store.project.move(section: section, into: p) } } }
                .disabled(places.isEmpty)
            if SectionPath.parent(section) != nil {
                Button("Make It a Main Section") { store.project.move(section: section, into: nil) }
                    .disabled(!project.canMove(section: section, into: nil))
            }
        } label: { Image(systemName: "ellipsis.circle").font(Style.font(13)).foregroundStyle(Style.muted) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Add a job or subsection, or move this section")
            .accessibilityLabel("More for the section \(section)")
    }

    private func can(_ step: Int) -> Bool { store.project.neighbour(ofSection: section, by: step, among: shown) != nil }
}

/// Up and down, for a section or a job.
struct MoveArrows: View {
    let name: String
    let up: Bool, down: Bool
    /// Said in place of the usual tip when nothing can move.
    var why: String?
    let move: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            arrow(-1, up)
            Rule(vertical: true).frame(height: 10)
            arrow(1, down)
        }
        .background(Style.track, in: RoundedRectangle(cornerRadius: Style.radius - 2, style: .continuous))
        .fixedSize()
    }

    private func arrow(_ step: Int, _ can: Bool) -> some View {
        Button { move(step) } label: {
            Image(systemName: step < 0 ? "chevron.up" : "chevron.down")
                .font(Style.font(10, .bold))
                .foregroundStyle(Style.text)
                .opacity(can ? 1 : 0.25)
                .frame(width: 26, height: 17 + Style.extra)
        }
        .buttonStyle(BareButton())
        .disabled(!can)
        .help(why ?? (step < 0 ? "Move up" : "Move down"))
        .accessibilityLabel("Move \(name) \(step < 0 ? "up" : "down")")
    }
}

struct JobRow: View {
    let store: Store
    let job: Job
    let depth: Int
    var inset: CGFloat = 0

    var body: some View {
        let status = store.project.status(job)
        HStack(alignment: .top, spacing: 10) {
            Button { store.toggle(job.id) } label: { CheckBox(status: status) }
                .buttonStyle(BareButton())
                .accessibilityLabel(status == .done ? "Reopen \(job.displayTitle)" : "Complete \(job.displayTitle)")
            Button { store.select(job.id) } label: {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(job.displayTitle)
                            .font(Style.font(13))
                            .strikethrough(status == .done)
                            .foregroundStyle(status == .done ? Style.muted : Style.text)
                        if status == .blocked {
                            line(waiting, Style.color(.blocked))
                        } else if status == .working {
                            line("Working", Style.accent)
                        }
                        if store.project.timed, !job.done, let late = store.plan.daysLate(job) {
                            line("Due \(job.due!.short(from: store.today)), running \(late) day\(late == 1 ? "" : "s") late", Style.high)
                        }
                        if !facts.isEmpty { line(facts, Style.muted) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if store.selection != job.id { PriorityTag(priority: job.priority, quiet: status == .done) }
                }
            }
            .buttonStyle(BareButton())
            if store.selection == job.id {
                MoveArrows(name: job.displayTitle, up: store.canShift(job.id, by: -1), down: store.canShift(job.id, by: 1), why: store.whyNoMoving) {
                    store.shift(job.id, by: $0)
                }
                PriorityTag(priority: job.priority, quiet: status == .done)
            }
        }
        .padding(.leading, 12 + inset + CGFloat(min(depth, 6)) * 22)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
        .background(store.selection == job.id ? Style.selected : Style.panel)
    }

    private func line(_ s: String, _ color: Color) -> some View {
        Text(s).font(Style.font(12)).foregroundStyle(color).lineLimit(1)
    }

    private var waiting: String {
        let b = store.project.blockers(of: job)
        guard let first = b.first else { return "" }
        return "Waiting on \(first.displayTitle)" + (b.count > 1 ? " and \(b.count - 1) more" : "")
    }

    /// Only what is out of the ordinary: where it sits, sub jobs, another shop, parts.
    private var facts: String {
        var out: [String] = []
        if store.sort == .date { out.append(store.plan.label(job.id)) }
        if store.project.timed, let due = job.due, !job.done, store.plan.daysLate(job) == nil { out.append("Due \(due.short(from: store.today))") }
        if !store.isOutline, let p = job.parent.flatMap({ store.project.job($0) }) { out.append("Part of \(p.displayTitle)") }
        let subs = store.project.children(of: job.id)
        if !subs.isEmpty { out.append("\(subs.filter(\.done).count) of \(subs.count) sub jobs") }
        let place = job.place.trimmingCharacters(in: .whitespaces)
        if !place.isEmpty && !store.isHome(place) { out.append("At \(place)") }
        if !job.parts.isEmpty {
            out.append(job.partsLine)
        }
        return out.joined(separator: ", ")
    }
}

struct PriorityTag: View {
    let priority: Priority
    var quiet = false
    var body: some View {
        Text(priority.label)
            .font(Style.font(11, priority == .high && !quiet ? .semibold : .regular))
            .foregroundStyle(quiet ? Style.muted : Style.color(priority))
            .padding(.horizontal, 7)
            .frame(height: 17 + Style.extra)
            .background(quiet ? Style.muted.opacity(0.09) : Style.bar(priority).opacity(0.16), in: Capsule())
            .accessibilityLabel("\(priority.label) priority")
    }
}

struct CheckBox: View {
    let status: Status
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        ZStack {
            shape.fill(status == .done ? Style.complete : status == .working ? Style.accent
                : status == .blocked ? Style.track : Style.panel)
            if status == .ready { shape.strokeBorder(Style.edge) }
            if status == .done {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
            } else if status == .blocked {
                Image(systemName: "lock.fill").font(.system(size: 8)).foregroundStyle(Style.muted)
            } else if status == .working {
                Image(systemName: "minus").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: 17, height: 17)
    }
}

struct NoticeBar: View {
    let store: Store
    let notice: Notice

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message).font(Style.font(13)).foregroundStyle(Style.text)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                switch notice {
                case .info:
                    Button("OK") { store.notice = nil }
                case .deleted(let record):
                    Button("Undo") { store.undoDelete(record) }
                    Button("Dismiss") { store.notice = nil }
                case .saveFailed:
                    Button("Try again") { store.flush() }
                    Button("Save somewhere else\u{2026}") { store.saveElsewhere() }
                case .conflict:
                    Button("Use the file\u{2019}s version") { store.useFile() }
                    Button("Keep mine") { store.keepMine() }
                case .moved(_, let before):
                    Button("Undo") { store.undoMove(before) }
                    Button("OK") { store.notice = nil }
                case .confirmReopen(let id, let progress, let n):
                    Button("Reopen all \(n + 1)") { store.project.reopen(id, as: progress); store.notice = nil }
                    Button("Cancel") { store.notice = nil }
                }
            }
            .nativeButton()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Style.panel)
    }

    private var message: String {
        switch notice {
        case .info(let s), .moved(let s, _): s
        case .saveFailed(let s): "Your latest changes aren\u{2019}t saved. \(s)"
        case .conflict: "This project\u{2019}s file was changed somewhere else while you had changes here. Which version do you want? The other one will be lost."
        case .deleted(let r):
            "Deleted \u{201C}\(r.root.displayTitle)\u{201D}"
                + (r.items.count == 1 ? "." : " and its \(r.items.count - 1) sub job\(r.items.count == 2 ? "" : "s").")
        case .confirmReopen(_, _, let n):
            n == 1 ? "1 completed job relies on this one, so it will be reopened too."
                : "\(n) completed jobs rely on this one, so they will be reopened too."
        }
    }
}
