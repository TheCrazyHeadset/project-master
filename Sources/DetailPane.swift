import SwiftUI

struct DetailPane: View {
    let store: Store
    let job: Job
    @State private var picking: Picking?
    @State private var query = ""
    @State private var subTitle = ""
    @State private var notesHeight: CGFloat = 0
    @FocusState private var notesFocused: Bool
    @FocusState private var subFocused: Bool

    enum Picking { case prereq, section }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                title
                notes
                state
                subJobs
                prerequisites
                neededFor
                if store.project.timed { JobSchedule(store: store, job: job) }
                place
                parts
                if job.parent == nil { section }
                footer
            }
            .padding(20)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Style.back)
    }

    // MARK: Name, status, priority

    private var title: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let parent = job.parent.flatMap({ store.project.job($0) }) {
                Button { store.jump(to: parent.id) } label: {
                    HStack(spacing: 4) {
                        Text("Part of").foregroundStyle(Style.muted)
                        Text(parent.displayTitle).foregroundStyle(Style.accent)
                    }
                    .font(.system(size: 13)).lineLimit(1)
                }
                .buttonStyle(BareButton())
            }
            FlatField(prompt: "Job name", text: store.text(job.id, \.title), size: 17, weight: .semibold)
        }
    }

    private var state: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 24) { statusPicker; priorityPicker }
                VStack(alignment: .leading, spacing: 12) { statusPicker; priorityPicker }
            }
            Text(statusText).font(.system(size: 13)).foregroundStyle(Style.color(store.project.status(job)))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var statusPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            heading("Status")
            Segments(options: Progress.allCases, selection: job.progress, label: \.label, enabled: allowed) {
                store.set(job.id, to: $0)
            }
        }
    }

    private var priorityPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            heading("Priority")
            Segments(options: Priority.allCases, selection: job.priority, label: \.label) { p in
                store.edit(job.id) { $0.priority = p }
            }
        }
    }

    private func allowed(_ p: Progress) -> Bool {
        if job.done || p == .notStarted { return true }
        return p == .completed ? store.project.canComplete(job) : store.project.status(job) != .blocked
    }

    private var statusText: String {
        let open = store.project.openChildren(of: job.id).count
        let subs = "\(open) sub job\(open == 1 ? "" : "s") to finish before this can be completed"
        switch store.project.status(job) {
        case .ready: return open > 0 ? "Ready to start, \(subs)" : "Ready to start"
        case .working: return open > 0 ? "In progress, \(subs)" : "In progress"
        case .blocked:
            let n = store.project.blockers(of: job).count
            return "Blocked by \(n) unfinished job\(n == 1 ? "" : "s")"
        case .done:
            return job.doneAt.map { "Completed " + $0.formatted(date: .abbreviated, time: .omitted) } ?? "Completed"
        }
    }

    private func heading(_ s: String) -> some View {
        Text(s).font(.system(size: 13, weight: .semibold)).foregroundStyle(Style.text)
    }

    private func hint(_ s: String) -> some View {
        Text(s).font(.system(size: 13)).foregroundStyle(Style.muted)
    }

    // MARK: Sub jobs

    private var subJobs: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Sub jobs")
            let items = store.project.sorted(store.project.children(of: job.id), by: store.sort, completedLast: store.prefs.completedLast,
                                             plan: store.sort == .date ? store.plan : nil)
            if !items.isEmpty { rows(items) { _ in EmptyView() } }
            if job.done {
                if items.isEmpty { hint("None. Reopen this job to add one.") }
            } else {
                HStack(spacing: 8) {
                    TextField("Add a sub job", text: $subTitle,
                              prompt: Text("Add a sub job").foregroundStyle(Style.muted))
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(Style.text)
                        .focused($subFocused)
                        .onSubmit(addSub)
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .box(focused: subFocused)
                    Button("Add", action: addSub)
                        .nativeButton()
                        .disabled(subTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func addSub() {
        store.addSubJob(subTitle, to: job.id)
        subTitle = ""
        subFocused = true
    }

    // MARK: Prerequisites

    private var prerequisites: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Prerequisites")
            let items = store.project.prerequisites(of: job)
            let inherited = store.project.inheritedPrerequisites(of: job)
            if items.isEmpty {
                if inherited.isEmpty { hint("None. This job can start any time.") }
            } else {
                rows(items) { p in
                    Button("Remove") { store.removal = .prerequisite(p.id, job: job.id) }
                        .buttonStyle(BareButton())
                        .font(.system(size: 12))
                        .foregroundStyle(Style.muted)
                        .accessibilityLabel("Remove prerequisite \(p.displayTitle)")
                }
            }
            if !inherited.isEmpty {
                hint("Also needed, because of the job this is part of:")
                rows(inherited) { _ in EmptyView() }
            }
            if picking == .prereq {
                prereqPicker
            } else {
                Button("Add prerequisite") { query = ""; picking = .prereq }.nativeButton()
            }
        }
    }

    private var prereqPicker: some View {
        let options = store.project.validPrerequisites(for: job.id).filter {
            (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
                    || $0.section.localizedCaseInsensitiveContains(query))
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                FlatField(prompt: "Find a job", text: $query) {
                    if let first = options.first, !query.isEmpty { pick(first) }
                }
                Button("Close") { picking = nil }.nativeButton()
            }
            if options.isEmpty {
                hint(query.isEmpty ? "No jobs left to add." : "No match.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(options) { o in
                            Button { pick(o) } label: {
                                HStack {
                                    Text(o.displayTitle).foregroundStyle(Style.text)
                                    Spacer(minLength: 12)
                                    Text(o.parent.flatMap { store.project.job($0)?.displayTitle } ?? o.section)
                                        .foregroundStyle(Style.muted)
                                }
                                .font(.system(size: 13))
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .frame(height: 30)
                            }
                            .buttonStyle(BareButton())
                            Rule()
                        }
                    }
                }
                .frame(height: min(CGFloat(options.count) * 31, 217))
                .box(Style.group)
            }
            hint(job.done ? "Only completed jobs can be added to a completed job."
                 : "Jobs that already depend on this one are left out.")
        }
    }

    private func pick(_ p: Job) {
        store.project.add(prereq: p.id, to: job.id)
        query = ""
    }

    @ViewBuilder private var neededFor: some View {
        let items = store.project.dependents(of: job.id)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                heading("Needed for")
                rows(items) { _ in EmptyView() }
            }
        }
    }

    private func rows<T: View>(_ items: [Job], @ViewBuilder trailing: @escaping (Job) -> T) -> some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                let s = store.project.status(item)
                if item.id != items.first?.id { Rule() }
                HStack(spacing: 12) {
                    Button { store.jump(to: item.id) } label: {
                        HStack(spacing: 12) {
                            Text(item.displayTitle).foregroundStyle(Style.text).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(s.label)
                                .foregroundStyle(Style.color(s))
                        }
                        .font(.system(size: 13))
                    }
                    .buttonStyle(BareButton())
                    .help("Go to this job")
                    trailing(item)
                }
                .padding(.horizontal, 10)
                .frame(height: 32)
            }
        }
        .box(Style.group)
    }

    // MARK: Place and parts

    private var place: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Where it\u{2019}s being done")
            FlatField(prompt: "Shop or place", text: store.text(job.id, \.place))
            let known = store.knownPlaces(besides: job).prefix(4)
            if !known.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(known, id: \.self) { p in
                            Button(p) { store.edit(job.id) { $0.place = p } }.nativeButton()
                        }
                    }
                }
            }
        }
    }

    private var parts: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Parts")
            ForEach(job.parts) { part in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        FlatField(prompt: "Part", text: store.partText(job.id, part.id, \.name))
                        FlatField(prompt: "Where it\u{2019}s from", text: store.partText(job.id, part.id, \.source))
                    }
                    HStack(spacing: 8) {
                        Segments(options: PartStatus.allCases, selection: part.status, label: \.label) { s in
                            store.editPart(job.id, part.id) { $0.status = s }
                        }
                        Spacer(minLength: 0)
                        Button("Remove") { store.removal = .part(part.id, job: job.id) }
                            .buttonStyle(BareButton())
                            .font(.system(size: 12))
                            .foregroundStyle(Style.muted)
                            .accessibilityLabel("Remove part \(part.name)")
                    }
                }
                .padding(10)
                .box(Style.group)
            }
            Button("Add part") { store.edit(job.id) { $0.parts.append(Part()) } }.nativeButton()
        }
    }

    // MARK: Section, notes, footer

    private var section: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Section")
            if picking == .section {
                VStack(spacing: 0) {
                    ForEach(store.project.sections, id: \.self) { s in
                        if s != store.project.sections.first { Rule() }
                        Button { setSection(s) } label: {
                            HStack {
                                Text(s).foregroundStyle(Style.text)
                                Spacer()
                                if s == job.section { Text("Current").foregroundStyle(Style.muted) }
                            }
                            .font(.system(size: 13))
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                        }
                        .buttonStyle(BareButton())
                    }
                }
                .box(Style.group)
                HStack(spacing: 8) {
                    FlatField(prompt: "New section name", text: $query) { setSection(query) }
                    Button("Create") { setSection(query) }
                        .nativeButton()
                        .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Close") { picking = nil }.nativeButton()
                }
            } else {
                HStack(spacing: 12) {
                    Text(job.section).font(.system(size: 13)).foregroundStyle(Style.text)
                    Button("Change") { query = ""; picking = .section }.nativeButton()
                }
            }
        }
    }

    private func setSection(_ s: String) {
        guard !s.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        store.project.move(job.id, toSection: s)
        picking = nil
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Notes")
            notesBox
            hint("Measurements, part numbers, anything worth remembering.")
        }
    }

    private static let notesMin: CGFloat = 90, notesMax: CGFloat = 320

    /// Grows with the text up to notesMax, then scrolls. A hidden copy of the text sets the height.
    private var notesBox: some View {
        Text(job.notes + (job.notes.isEmpty || job.notes.hasSuffix("\n") ? " " : ""))
            .font(.system(size: 13))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { notesHeight = $0 }
            .hidden()
            .frame(height: min(max(notesHeight, Self.notesMin), Self.notesMax), alignment: .top)
            .overlay {
                TextEditor(text: store.text(job.id, \.notes))
                    .font(.system(size: 13))
                    .foregroundStyle(Style.text)
                    .scrollContentBackground(.hidden)
                    .scrollDisabled(notesHeight <= Self.notesMax)
                    .focused($notesFocused)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 8)
                    .accessibilityLabel("Notes")
            }
            .box(focused: notesFocused)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button("Move up") { store.project.shift(job.id, by: -1, completedLast: store.prefs.completedLast) }
                .disabled(store.sort != .list || store.project.neighbour(of: job.id, by: -1, completedLast: store.prefs.completedLast) == nil)
            Button("Move down") { store.project.shift(job.id, by: 1, completedLast: store.prefs.completedLast) }
                .disabled(store.sort != .list || store.project.neighbour(of: job.id, by: 1, completedLast: store.prefs.completedLast) == nil)
            Spacer()
            Button(job.parent == nil ? "Delete job" : "Delete sub job") { store.removal = .job(job.id) }
        }
        .nativeButton()
    }
}
