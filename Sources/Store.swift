import SwiftUI

enum Filter: String, CaseIterable {
    case all = "All", ready = "Ready", working = "Working", blocked = "Blocked", done = "Completed"
}

enum Notice: Equatable {
    case info(String)
    case saveFailed(String)
    /// The file was changed by something else while there were changes here too.
    case conflict
    case deleted(Project.Deleted)
    case confirmReopen(UUID, Progress, count: Int)
    /// Dates changed by dragging, with the job as it was.
    case moved(String, before: Job)
}

/// Something waiting for a yes before it is deleted.
enum Removal: Equatable {
    case job(UUID)
    case part(UUID, job: UUID)
    case prerequisite(UUID, job: UUID)
    case section(String)
    case daysOff([Day])
    case baseline(replace: Bool)
}

/// What the drawer on the right is showing.
enum Drawer { case map, timeline }

@Observable
final class Store {
    var project: Project { didSet { if project != oldValue { cachedPlan = nil; if !loading { scheduleSave() } } } }
    var selection: UUID? { didSet { if selection != oldValue { addTo = nil } } }
    /// The section picked for the next job, when that isn’t the selected job’s.
    var addTo: String?
    var filter: Filter = .all
    var search = ""
    var notice: Notice?
    var removal: Removal?
    let prefs: Prefs
    var sort: SortOrder {
        get { prefs.sort == .date && !project.timed ? .list : prefs.sort }
        set { prefs.sort = newValue }
    }
    var showDrawer = false
    /// A project has one or the other, depending on its time management tools.
    var drawer: Drawer { project.timed ? .timeline : .map }
    var today = Day.today { didSet { if today != oldValue { cachedPlan = nil } } }
    @ObservationIgnored private var cachedPlan: Plan?
    /// The dates as things stand now.
    var plan: Plan {
        let p = project, t = today
        if let c = cachedPlan { return c }
        let new = Plan(p, today: t)
        cachedPlan = new
        return new
    }
    /// Bumped to ask the add field to take the keyboard.
    var focusAdd = 0
    var focusSection = 0
    /// The section getting a new subsection, while its name is typed.
    var subsectionIn: String?

    private(set) var file: URL
    /// What the file held when it was last read or written here, to notice changes made elsewhere.
    @ObservationIgnored private var onDisk: Data?
    /// The project as it was at that moment, to tell what has changed here since.
    @ObservationIgnored private var synced: Project
    @ObservationIgnored private var loading = false
    @ObservationIgnored var saveElsewhere: () -> Void = {}
    @ObservationIgnored private var pending: DispatchWorkItem?

    init(file: URL, project: Project, prefs: Prefs, onDisk: Data? = nil) {
        self.file = file
        self.onDisk = onDisk
        self.project = project
        synced = project
        self.prefs = prefs
    }

    // MARK: Saving

    private func scheduleSave() {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.save() }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    /// Saves now if anything is waiting. False if it could not.
    @discardableResult
    func flush() -> Bool {
        commitHome()
        return pending == nil || save()
    }

    @discardableResult
    private func save() -> Bool {
        pending?.cancel()
        guard catchUp() else { notice = .conflict; return false }
        do {
            onDisk = try project.write(to: file)
            synced = project
            pending = nil
            switch notice {
            case .saveFailed, .conflict: notice = nil
            default: break
            }
            return true
        } catch {
            // Left waiting, so closing or quitting tries again.
            notice = .saveFailed(FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path) ? error.localizedDescription
                : "The folder or drive it was on can\u{2019}t be found.")
            return false
        }
    }

    // MARK: Changes from outside

    /// True when the file holds something this app did not put there.
    var isConflicted: Bool {
        guard let onDisk, let now = try? Data(contentsOf: file) else { return false }
        return now != onDisk
    }

    /// Adds changes made to the file elsewhere to the ones made here. False if both changed the same thing.
    private func catchUp() -> Bool {
        guard isConflicted else { return true }
        guard let data = try? Data(contentsOf: file), let theirs = try? JSONDecoder().decode(Project.self, from: data),
              let both = project.merged(with: theirs, from: synced) else { return false }
        show(both, onDisk: data, theirs)
        return true
    }

    private func show(_ new: Project, onDisk data: Data, _ theirs: Project) {
        loading = true
        project = new
        loading = false
        onDisk = data
        synced = theirs
        if let s = selection, project.job(s) == nil { selection = nil }
    }

    /// Shows a newer version of the file if there is one, along with any changes here not saved yet.
    func checkDisk() {
        guard isConflicted else { return }
        if pending == nil { useFile() } else { save() }
    }

    func useFile() {
        // A file caught half copied is left for the next look.
        guard let data = try? Data(contentsOf: file), let new = try? JSONDecoder().decode(Project.self, from: data) else {
            notice = .info("The file was changed outside the app and can\u{2019}t be read right now.")
            return
        }
        pending?.cancel()
        pending = nil
        show(new, onDisk: data, new)
        notice = nil
    }

    func keepMine() {
        onDisk = nil
        notice = nil
        save()
    }

    func moved(to new: URL) throws {
        pending?.cancel()
        pending = nil
        onDisk = try Data(contentsOf: new)
        synced = project
        file = new
        notice = nil
    }

    // MARK: Lists

    func count(_ f: Filter) -> Int { project.jobs.filter { matches($0, f) }.count }

    private func matches(_ job: Job, _ f: Filter) -> Bool {
        switch f {
        case .all: true
        case .ready: project.status(job) == .ready
        case .working: project.status(job) == .working
        case .blocked: project.status(job) == .blocked
        case .done: job.done
        }
    }

    private func found(_ job: Job) -> Bool {
        search.isEmpty || ([job.title, job.notes, job.place] + job.parts.flatMap { [$0.name, $0.source] })
            .contains { $0.localizedCaseInsensitiveContains(search) }
    }

    /// True when the list is the full outline. A filtered list is flat, since parents may be missing.
    var isOutline: Bool { filter == .all && search.isEmpty }

    func rows(in section: String) -> [Row] {
        let all = project.outline(section: section, by: sort, completedLast: prefs.completedLast, plan: sort == .date ? plan : nil)
        if isOutline { return all }
        let hits = all.map(\.job).filter { matches($0, filter) && found($0) }
        return project.sorted(hits, by: sort, completedLast: prefs.completedLast, plan: sort == .date ? plan : nil).map { Row(job: $0, depth: 0) }
    }

    /// A filter or search leaves out sections with nothing to show. Otherwise empty ones are listed too.
    /// A section also shows when only its subsections have something.
    var visibleSections: [String] {
        if isOutline { return project.sections }
        let hits = project.sections.filter { !rows(in: $0).isEmpty }
        return project.sections.filter { s in hits.contains { SectionPath.isIn($0, s) } }
    }
    var visibleJobs: [Job] { project.sections.flatMap { rows(in: $0) }.map(\.job) }

    /// Places used so far, for quick picking.
    func knownPlaces(besides job: Job) -> [String] {
        var seen: Set<String> = [job.place.lowercased(), ""]
        return ([home] + project.jobs.map(\.place))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { seen.insert($0.lowercased()).inserted }
    }

    // MARK: Actions

    func select(_ id: UUID?) {
        selection = id
        notice = nil
    }

    /// Selects a job from a link, making sure it is on screen in the list.
    func jump(to id: UUID) {
        if !visibleJobs.contains(where: { $0.id == id }) { filter = .all; search = "" }
        select(id)
    }

    func step(_ by: Int) {
        let jobs = visibleJobs
        guard !jobs.isEmpty else { return }
        let i = jobs.firstIndex { $0.id == selection }
        select(jobs[min(max((i ?? (by > 0 ? -1 : jobs.count)) + by, 0), jobs.count - 1)].id)
    }

    /// The checkbox: completes a job, or reopens a completed one.
    func toggle(_ id: UUID) {
        guard let job = project.job(id) else { return }
        set(id, to: job.done ? .notStarted : .completed)
    }

    func set(_ id: UUID, to progress: Progress) {
        guard let job = project.job(id), job.progress != progress else { return }
        notice = nil
        if job.done {
            let n = project.doneDependents(of: id).count
            if n == 0 { project.reopen(id, as: progress) } else { selection = id; notice = .confirmReopen(id, progress, count: n) }
            return
        }
        if progress == .notStarted { project.reopen(id); return }
        let blockers = project.blockers(of: job)
        let open = project.openChildren(of: id)
        if !blockers.isEmpty {
            selection = id
            notice = .info("Finish first: " + names(blockers) + ".")
        } else if progress == .completed && !open.isEmpty {
            selection = id
            notice = .info("Finish its sub jobs first: " + names(open) + ".")
        } else if progress == .completed {
            project.complete(id)
        } else {
            project.start(id)
        }
    }

    private func names(_ jobs: [Job]) -> String {
        let shown = jobs.prefix(4).map(\.displayTitle).joined(separator: ", ")
        return jobs.count > 4 ? shown + " and \(jobs.count - 4) more" : shown
    }

    func add(_ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if filter != .all && filter != .ready { filter = .all }
        search = ""
        select(project.addJob(title: t, section: addSection, place: home, priority: prefs.newPriority))
    }

    func addSubJob(_ title: String, to id: UUID) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        guard let new = project.addSubJob(title: t, to: id), !prefs.inherit else { return }
        edit(new) { $0.place = self.home; $0.priority = self.prefs.newPriority }
    }

    /// New jobs land in the section picked for them, or the selected job's.
    var addSection: String {
        addTo.flatMap { project.sections.contains($0) ? $0 : nil } ?? selection.flatMap { project.job($0)?.section }
            ?? project.jobs.last?.section ?? project.sections.first ?? "General"
    }

    /// Makes a section, ready for its first job.
    func newSection(_ name: String) {
        if let s = project.addSection(name) { addTo = s }
    }

    /// Makes one inside the section picked for it.
    func newSubsection(_ name: String) {
        guard let parent = subsectionIn, let s = project.addSection(name, in: parent) else { return }
        subsectionIn = nil
        addTo = s
    }

    /// Shows the whole list, with a box for the name at the end of the section.
    func askSubsection(in section: String) {
        filter = .all
        search = ""
        subsectionIn = section
    }

    /// Shows the whole list, with the cursor in the box for a new job.
    func askJob(in section: String) {
        filter = .all
        search = ""
        addTo = section
        focusAdd += 1
    }

    /// Shows the whole list, with the cursor in the box for a new section.
    func askSection() {
        filter = .all
        search = ""
        DispatchQueue.main.async { self.focusSection += 1 }
    }

    func delete(_ id: UUID) {
        let list = visibleJobs
        let i = list.firstIndex { $0.id == id }
        guard let record = project.delete(id) else { return }
        let rest = visibleJobs
        selection = record.root.parent ?? i.flatMap { rest.isEmpty ? nil : rest[min($0, rest.count - 1)].id }
        notice = .deleted(record)
    }

    func confirm(_ r: Removal) {
        switch r {
        case .job(let id): delete(id)
        case .part(let part, let job): edit(job) { $0.parts.removeAll { $0.id == part } }
        case .prerequisite(let p, let job): project.remove(prereq: p, from: job)
        case .section(let s): project.delete(section: s)
        case .daysOff(let days): project.daysOff.removeAll { days.contains($0) }
        case .baseline(let replace): if replace { savePlan() } else { project.baseline = nil }
        }
    }

    func question(_ r: Removal) -> (title: String, message: String, button: String) {
        func title(_ id: UUID) -> String { project.job(id)?.displayTitle ?? "this job" }
        switch r {
        case .job(let id):
            let subs = project.descendants(of: id).count, waiting = project.dependents(of: id).count
            var out: [String] = []
            if subs > 0 { out.append("Its \(subs == 1 ? "sub job" : "\(subs) sub jobs") will be deleted too.") }
            if waiting > 0 { out.append("\(waiting == 1 ? "1 job lists" : "\(waiting) jobs list") it as a prerequisite and will no longer wait for it.") }
            if out.isEmpty { out.append("Its notes and parts list go with it.") }
            return ("Delete \u{201C}\(title(id))\u{201D}?", out.joined(separator: " "), "Delete")
        case .part(let part, let job):
            let name = project.job(job)?.parts.first { $0.id == part }?.name.trimmingCharacters(in: .whitespaces) ?? ""
            return (name.isEmpty ? "Remove this part?" : "Remove \u{201C}\(name)\u{201D}?",
                    "It will be taken off the parts list for \u{201C}\(title(job))\u{201D}. This can\u{2019}t be undone.", "Remove")
        case .prerequisite(let p, let job):
            return ("Remove \u{201C}\(title(p))\u{201D} as a prerequisite?",
                    "\u{201C}\(title(job))\u{201D} will no longer wait for it. The job itself is not deleted.", "Remove")
        case .section(let s):
            let n = project.sections.filter { SectionPath.isIn($0, s) }.count - 1
            return ("Delete the section \u{201C}\(s)\u{201D}?",
                    n == 0 ? "It has no jobs in it." : "It has no jobs in it. Its \(n == 1 ? "empty subsection" : "\(n) empty subsections") will be deleted too.", "Delete")
        case .daysOff(let d):
            let name = d.first.map { $0.short(to: d.last!, from: today) } ?? ""
            return ("Remove \(name) from the days off?", "Jobs can be planned on \(d.count == 1 ? "that day" : "those days") again.", "Remove")
        case .baseline(let replace):
            let old = project.baseline?.saved.short(from: today) ?? ""
            return replace ? ("Replace the saved plan?", "The dates saved \(old) will be replaced with today\u{2019}s. This can\u{2019}t be undone.", "Replace")
                : ("Delete the saved plan?", "The dates saved \(old) will be deleted. Your jobs don\u{2019}t change. This can\u{2019}t be undone.", "Delete")
        }
    }

    func undoDelete(_ record: Project.Deleted) {
        project.restore(record)
        jump(to: record.root.id)
    }

    // MARK: Moving jobs in the list

    /// Jobs only have an order of their own in the full list.
    var whyNoMoving: String? {
        sort != .list ? "Set Sort to Order to move jobs" : isOutline ? nil : "Show all jobs to move them"
    }

    func canShift(_ id: UUID, by step: Int) -> Bool {
        whyNoMoving == nil && project.neighbour(of: id, by: step, completedLast: prefs.completedLast) != nil
    }

    func shift(_ id: UUID, by step: Int) {
        if canShift(id, by: step) { project.shift(id, by: step, completedLast: prefs.completedLast) }
    }

    // MARK: Dates

    func savePlan() { project.baseline = Baseline(plan) }

    /// At least one day a week has to be a working day.
    func toggleWorkday(_ n: Int) {
        let new = project.workdays.symmetricDifference([n])
        if !new.isEmpty { project.workdays = new }
    }

    func addDaysOff(_ from: Day, _ to: Day) {
        // A year at a time is plenty, and keeps a mistyped year from filling the file.
        let last = min(to, from.advanced(by: 365))
        guard from <= last else { return }
        project.daysOff = Set(project.daysOff).union(from...last).sorted()
    }

    func canMove(_ job: Job) -> Bool { job.progress == .notStarted && project.children(of: job.id).isEmpty }
    func canResize(_ job: Job) -> Bool { !job.done && job.days > 0 && project.children(of: job.id).isEmpty }

    /// Holds a job until this day, or lets it start as soon as it can if that is no earlier. Moving it back onto the day its
    /// prerequisites finish lets it share that day.
    func move(_ id: UUID, to day: Day) {
        guard let job = project.job(id), canMove(job) else { return }
        var free = project
        let i = free.index(id)!
        free.jobs[i].startAfter = nil
        var soonest = Plan(free, today: today).spans[id]!.start, share = job.sameDay
        if !share, plan.calendar.next(day) < soonest {
            free.jobs[i].sameDay = true
            let sooner = Plan(free, today: today).spans[id]!.start
            if sooner < soonest { soonest = sooner; share = true }
        }
        change(job) { $0.sameDay = share; $0.startAfter = day <= soonest ? nil : day }
        if day < soonest, notice == nil {
            notice = .info("\u{201C}\(job.displayTitle)\u{201D} can\u{2019}t start before \(soonest.short(from: today)).")
        }
    }

    /// Changes the estimate so the job ends by this morning.
    func resize(_ id: UUID, end: Day) {
        guard let job = project.job(id), canResize(job), let s = plan.spans[id] else { return }
        change(job) { $0.days = min(max(plan.calendar.count(s.start, end), 1), Job.maxDays) }
    }

    private func change(_ job: Job, _ edits: (inout Job) -> Void) {
        select(job.id)
        edit(job.id, edits)
        if project.job(job.id) != job {
            notice = .moved("\u{201C}\(job.displayTitle)\u{201D} is now \(plan.label(job.id)).", before: job)
        }
    }

    func undoMove(_ before: Job) {
        edit(before.id) { $0.startAfter = before.startAfter; $0.sameDay = before.sameDay; $0.days = before.days }
        notice = nil
    }

    /// Where most of this project's work is done.
    var home: String { project.place ?? prefs.homePlace }

    /// The usual place as it is being typed in Settings. It is kept here so closing the project can't leave it behind.
    var typedHome: String?

    func commitHome() {
        guard let s = typedHome else { return }
        typedHome = nil
        setHome(s)
    }

    /// Changes it, on every job done there. Blank goes back to the shop named in Settings.
    func setHome(_ new: String) {
        let old = home
        project.place = Project.ownPlace(new, shop: prefs.homePlace)
        if home != old { project.renamePlace(old, to: home) }
    }

    func isHome(_ place: String) -> Bool {
        place.trimmingCharacters(in: .whitespaces).lowercased() == home.lowercased()
    }

    // MARK: Editing

    func edit(_ id: UUID, _ change: (inout Job) -> Void) {
        guard let i = project.index(id) else { return }
        var job = project.jobs[i]
        change(&job)
        if job != project.jobs[i] { project.jobs[i] = job }
    }

    func text(_ id: UUID, _ path: WritableKeyPath<Job, String>) -> Binding<String> {
        Binding(get: { self.project.job(id)?[keyPath: path] ?? "" },
                set: { new in self.edit(id) { $0[keyPath: path] = new } })
    }

    func partText(_ id: UUID, _ part: UUID, _ path: WritableKeyPath<Part, String>) -> Binding<String> {
        Binding(get: { self.project.job(id)?.parts.first { $0.id == part }?[keyPath: path] ?? "" },
                set: { new in self.editPart(id, part) { $0[keyPath: path] = new } })
    }

    func editPart(_ id: UUID, _ part: UUID, _ change: (inout Part) -> Void) {
        edit(id) { job in
            if let i = job.parts.firstIndex(where: { $0.id == part }) { change(&job.parts[i]) }
        }
    }
}

extension Job {
    var displayTitle: String { title.trimmingCharacters(in: .whitespaces).isEmpty ? "Untitled job" : title }
}

extension Progress {
    var label: String {
        switch self { case .notStarted: "Not started"; case .working: "Working"; case .completed: "Completed" }
    }
}

extension Priority {
    var label: String { switch self { case .high: "High"; case .normal: "Normal"; case .low: "Low" } }
}

extension PartStatus {
    var label: String {
        switch self { case .notOrdered: "Not ordered"; case .ordered: "Ordered / in transit"; case .arrived: "Arrived" }
    }
}

extension Status {
    var label: String {
        switch self { case .ready: "Not started"; case .working: "Working"; case .blocked: "Blocked"; case .done: "Completed" }
    }
}
