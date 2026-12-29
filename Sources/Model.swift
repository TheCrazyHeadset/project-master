import Foundation

enum Progress: String, Codable, CaseIterable { case notStarted, working, completed }

enum Priority: Int, Codable, CaseIterable { case high = 1, normal, low }

enum PartStatus: String, Codable, CaseIterable { case notOrdered, ordered, arrived }

struct Part: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var source = ""
    var status = PartStatus.notOrdered
}

struct Job: Identifiable, Codable, Equatable {
    static let homePlace = "My shop"

    var id = UUID()
    var title: String
    var section: String
    var parent: UUID?
    var notes = ""
    var progress = Progress.notStarted
    var doneAt: Date?
    var priority = Priority.normal
    var place = Job.homePlace
    var parts: [Part] = []
    var prereqs: [UUID] = []
    /// Estimate in working days. None makes it a milestone.
    var days = 1
    /// Days to leave after it before anything that needs it can start, such as paint drying.
    var wait = 0
    var startAfter: Day?
    var due: Day?
    var startedAt: Day?

    static let maxDays = 999

    var done: Bool { progress == .completed }

    /// Where the parts stand, such as "Part ordered" or "3 parts: 1 arrived, 2 ordered".
    var partsLine: String {
        func count(_ s: PartStatus) -> Int { parts.filter { $0.status == s }.count }
        let stands = [(count(.arrived), "arrived"), (count(.ordered), "ordered"), (count(.notOrdered), "not ordered")].filter { $0.0 > 0 }
        guard let only = stands.first else { return "" }
        if parts.count == 1 { return "Part \(only.1)" }
        if stands.count == 1 { return "\(parts.count) parts \(only.1)" }
        return "\(parts.count) parts: " + stands.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
    }

    init(id: UUID = UUID(), title: String, section: String, parent: UUID? = nil,
         place: String = Job.homePlace, prereqs: [UUID] = []) {
        self.id = id
        self.title = title
        self.section = section
        self.parent = parent
        self.place = place
        self.prereqs = prereqs
    }

    private enum Old: String, CodingKey { case done }

    /// Anything missing gets its default, so files from version 1.0 still open.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        section = try c.decode(String.self, forKey: .section)
        parent = try c.decodeIfPresent(UUID.self, forKey: .parent)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        doneAt = try c.decodeIfPresent(Date.self, forKey: .doneAt)
        priority = Priority(rawValue: try c.decodeIfPresent(Int.self, forKey: .priority) ?? 2) ?? .normal
        place = try c.decodeIfPresent(String.self, forKey: .place) ?? Job.homePlace
        parts = try c.decodeIfPresent([Part].self, forKey: .parts) ?? []
        prereqs = try c.decodeIfPresent([UUID].self, forKey: .prereqs) ?? []
        days = min(max(try c.decodeIfPresent(Int.self, forKey: .days) ?? 1, 0), Self.maxDays)
        wait = min(max(try c.decodeIfPresent(Int.self, forKey: .wait) ?? 0, 0), Self.maxDays)
        startAfter = try c.decodeIfPresent(Day.self, forKey: .startAfter)
        due = try c.decodeIfPresent(Day.self, forKey: .due)
        startedAt = try c.decodeIfPresent(Day.self, forKey: .startedAt)
        if let p = try c.decodeIfPresent(Progress.self, forKey: .progress) {
            progress = p
        } else {
            let old = try decoder.container(keyedBy: Old.self)
            progress = try old.decodeIfPresent(Bool.self, forKey: .done) == true ? .completed : .notStarted
        }
    }
}

/// What a job looks like right now. Blocked is worked out from prerequisites, never set by hand.
enum Status { case ready, working, blocked, done }

enum SortOrder: String, CaseIterable { case list = "Order", priority = "Priority", status = "Status", date = "Date" }

struct Row: Identifiable, Equatable {
    var job: Job
    var depth: Int
    var id: UUID { job.id }
}

/// One project. The rules:
/// - A job waits on its own prerequisites and on those of the jobs it is part of.
/// - A job cannot be completed until all of its sub jobs are.
/// - Nothing may end up waiting on itself.
struct Project: Codable, Equatable {
    var name = "New project"
    var sections: [String] = []
    var jobs: [Job] = []
    /// Nothing is planned before this day.
    var start: Day?
    var target: Day?
    /// 1 is Sunday, 7 is Saturday.
    var workdays = Set(1...7)
    var daysOff: [Day] = []
    var baseline: Baseline?
    /// Time management tools: the timeline in place of the map, and a schedule on each job.
    var timed = false
    /// Where most of the work is done, when that isn’t the shop named in Settings.
    var place: String?

    init() {}

    /// Anything missing gets its default, so files from before the timeline still open.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        sections = try c.decode([String].self, forKey: .sections)
        jobs = try c.decode([Job].self, forKey: .jobs)
        start = try c.decodeIfPresent(Day.self, forKey: .start)
        target = try c.decodeIfPresent(Day.self, forKey: .target)
        workdays = try c.decodeIfPresent(Set<Int>.self, forKey: .workdays) ?? Set(1...7)
        daysOff = try c.decodeIfPresent([Day].self, forKey: .daysOff) ?? []
        baseline = try c.decodeIfPresent(Baseline.self, forKey: .baseline)
        // Files from 1.0 have no such setting, so it is on where dates were already in use.
        timed = try c.decodeIfPresent(Bool.self, forKey: .timed) ?? usesDates
        place = try c.decodeIfPresent(String.self, forKey: .place)
        try validate(decoder)
        tidySections()
    }

    /// Refuses a damaged file, which the app then shows but never overwrites. Links to jobs that are gone are dropped.
    private mutating func validate(_ decoder: Decoder) throws {
        func damaged(_ why: String) -> Error {
            DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: why))
        }
        let ids = Set(jobs.map(\.id))
        guard ids.count == jobs.count else { throw damaged("Two jobs share an ID") }
        for i in jobs.indices {
            if let p = jobs[i].parent, !ids.contains(p) { jobs[i].parent = nil }
            if !jobs[i].prereqs.allSatisfy(ids.contains) { jobs[i].prereqs.removeAll { !ids.contains($0) } }
        }
        let parent = Dictionary(uniqueKeysWithValues: jobs.map { ($0.id, $0.parent) })
        for job in jobs {
            var up = job.parent, steps = 0
            while let p = up {
                steps += 1
                guard steps <= jobs.count else { throw damaged("A job is inside itself") }
                up = parent[p] ?? nil
            }
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(sections, forKey: .sections)
        try c.encode(jobs, forKey: .jobs)
        try c.encodeIfPresent(start, forKey: .start)
        try c.encodeIfPresent(target, forKey: .target)
        try c.encode(workdays.sorted(), forKey: .workdays)
        try c.encode(daysOff, forKey: .daysOff)
        try c.encodeIfPresent(baseline, forKey: .baseline)
        try c.encode(timed, forKey: .timed)
        try c.encodeIfPresent(place, forKey: .place)
    }

    private var usesDates: Bool {
        start != nil || target != nil || baseline != nil || !daysOff.isEmpty || workdays.count < 7
            || jobs.contains { $0.days != 1 || $0.wait > 0 || $0.due != nil || $0.startAfter != nil }
    }

    private enum CodingKeys: String, CodingKey { case name, sections, jobs, start, target, workdays, daysOff, baseline, timed, place }

    func job(_ id: UUID) -> Job? { jobs.first { $0.id == id } }
    func index(_ id: UUID) -> Int? { jobs.firstIndex { $0.id == id } }

    // MARK: Family

    func children(of id: UUID) -> [Job] { jobs.filter { $0.parent == id } }

    /// Parent first, then its parent, and so on.
    func ancestors(of job: Job) -> [Job] {
        var out: [Job] = []
        var next = job.parent
        while let id = next, let j = self.job(id), out.count < jobs.count {
            out.append(j)
            next = j.parent
        }
        return out
    }

    func descendants(of id: UUID) -> Set<UUID> {
        var seen: Set<UUID> = []
        var queue = [id]
        while let next = queue.popLast() {
            for c in children(of: next) where seen.insert(c.id).inserted { queue.append(c.id) }
        }
        return seen
    }

    func openChildren(of id: UUID) -> [Job] { children(of: id).filter { !$0.done } }

    // MARK: Dependencies

    func prerequisites(of job: Job) -> [Job] { job.prereqs.compactMap { self.job($0) } }

    /// Prerequisites that come from the jobs this one is part of.
    func inheritedPrerequisites(of job: Job) -> [Job] {
        var seen = Set(job.prereqs)
        return ancestors(of: job).flatMap(\.prereqs).filter { seen.insert($0).inserted }.compactMap { self.job($0) }
    }

    func blockers(of job: Job) -> [Job] {
        (prerequisites(of: job) + inheritedPrerequisites(of: job)).filter { !$0.done }
    }

    func status(_ job: Job) -> Status {
        if job.done { return .done }
        if !blockers(of: job).isEmpty { return .blocked }
        return job.progress == .working ? .working : .ready
    }

    func canComplete(_ job: Job) -> Bool {
        let s = status(job)
        return (s == .ready || s == .working) && openChildren(of: job.id).isEmpty
    }

    func dependents(of id: UUID) -> [Job] { jobs.filter { $0.prereqs.contains(id) } }

    /// Everything that cannot finish until this job does.
    func allDependents(of id: UUID) -> Set<UUID> {
        var seen: Set<UUID> = []
        var queue = [id]
        while let next = queue.popLast() {
            var direct: Set<UUID> = []
            if let p = job(next)?.parent { direct.insert(p) }
            for d in dependents(of: next) { direct.insert(d.id); direct.formUnion(descendants(of: d.id)) }
            for d in direct where seen.insert(d).inserted { queue.append(d) }
        }
        return seen
    }

    /// Everything this job is waiting for, or was.
    func allRequirements(of id: UUID) -> Set<UUID> {
        var seen: Set<UUID> = []
        var queue = [id]
        while let next = queue.popLast() {
            guard let j = job(next) else { continue }
            let direct = prerequisites(of: j) + inheritedPrerequisites(of: j) + children(of: next)
            for d in direct where seen.insert(d.id).inserted { queue.append(d.id) }
        }
        return seen
    }

    func doneDependents(of id: UUID) -> [Job] {
        let all = allDependents(of: id)
        return jobs.filter { $0.done && all.contains($0.id) }
    }

    /// Jobs that would make this one wait on itself if added as a prerequisite.
    private func loops(for id: UUID) -> Set<UUID> {
        let family = descendants(of: id).union([id])
        return family.reduce(into: family) { $0.formUnion(allDependents(of: $1)) }
    }

    func validPrerequisites(for id: UUID) -> [Job] {
        guard let target = job(id) else { return [] }
        let bad = loops(for: id).union(target.prereqs)
        return jobs.filter { !bad.contains($0.id) && (!target.done || $0.done) }
    }

    func canAdd(prereq: UUID, to id: UUID) -> Bool {
        validPrerequisites(for: id).contains { $0.id == prereq }
    }

    @discardableResult
    mutating func add(prereq: UUID, to id: UUID) -> Bool {
        guard canAdd(prereq: prereq, to: id), let i = index(id) else { return false }
        jobs[i].prereqs.append(prereq)
        return true
    }

    mutating func remove(prereq: UUID, from id: UUID) {
        guard let i = index(id) else { return }
        jobs[i].prereqs.removeAll { $0 == prereq }
    }

    // MARK: Progress

    @discardableResult
    mutating func complete(_ id: UUID, on date: Date = Date()) -> Bool {
        guard let i = index(id), canComplete(jobs[i]) else { return false }
        jobs[i].progress = .completed
        jobs[i].doneAt = date
        startAncestors(of: id, on: Day(date))
        return true
    }

    @discardableResult
    mutating func start(_ id: UUID, on day: Day = .today) -> Bool {
        guard let i = index(id), status(jobs[i]) == .ready else { return false }
        jobs[i].progress = .working
        jobs[i].startedAt = day
        startAncestors(of: id, on: day)
        return true
    }

    /// Working on a sub job means the job it is part of is under way too.
    private mutating func startAncestors(of id: UUID, on day: Day) {
        guard let job = job(id) else { return }
        for a in ancestors(of: job) where a.progress == .notStarted {
            let i = index(a.id)!
            jobs[i].progress = .working
            jobs[i].startedAt = day
        }
    }

    /// Takes a job back to not started or working, along with every finished job that relies on it.
    mutating func reopen(_ id: UUID, as progress: Progress = .notStarted) {
        guard let job = job(id), progress != .completed else { return }
        let parents = Set(ancestors(of: job).map(\.id))
        for d in doneDependents(of: id) {
            let i = index(d.id)!
            jobs[i].progress = parents.contains(d.id) ? .working : .notStarted
            jobs[i].doneAt = nil
            if jobs[i].progress == .notStarted { jobs[i].startedAt = nil }
        }
        let i = index(id)!
        jobs[i].progress = progress
        jobs[i].doneAt = nil
        jobs[i].startedAt = progress == .working ? job.startedAt ?? .today : nil
    }

    /// Reopens any completed job that has unfinished prerequisites or sub jobs.
    mutating func settle() {
        var changed = true
        while changed {
            changed = false
            for i in jobs.indices where jobs[i].done {
                if prerequisites(of: jobs[i]).contains(where: { !$0.done }) || !openChildren(of: jobs[i].id).isEmpty {
                    jobs[i].progress = .working
                    jobs[i].doneAt = nil
                    changed = true
                }
            }
        }
    }

    // MARK: Adding, deleting, moving

    mutating func addJob(title: String, section: String, place: String = Job.homePlace, priority: Priority = .normal) -> UUID {
        var job = Job(title: title, section: section, place: place)
        job.priority = priority
        jobs.append(job)
        tidySections()
        return job.id
    }

    /// A completed job takes no new sub jobs until it is reopened.
    mutating func addSubJob(title: String, to id: UUID) -> UUID? {
        guard let p = job(id), !p.done else { return nil }
        var job = Job(title: title, section: p.section, parent: id, place: p.place)
        job.priority = p.priority
        jobs.append(job)
        return job.id
    }

    struct Deleted: Equatable {
        struct Item: Equatable { var job: Job; var index: Int }
        struct Link: Equatable { var prereq: UUID; var job: UUID }
        var root: Job
        var items: [Item]
        var links: [Link]
    }

    /// Deletes a job and its sub jobs.
    mutating func delete(_ id: UUID) -> Deleted? {
        guard let root = job(id) else { return nil }
        let gone = descendants(of: id).union([id])
        let record = Deleted(
            root: root,
            items: jobs.enumerated().filter { gone.contains($0.element.id) }.map { .init(job: $0.element, index: $0.offset) },
            links: jobs.filter { !gone.contains($0.id) }.flatMap { j in
                j.prereqs.filter(gone.contains).map { .init(prereq: $0, job: j.id) }
            })
        jobs.removeAll { gone.contains($0.id) }
        for i in jobs.indices { jobs[i].prereqs.removeAll(where: gone.contains) }
        tidySections()
        return record
    }

    /// Puts deleted jobs back, skipping any link that would no longer be valid.
    mutating func restore(_ d: Deleted) {
        guard index(d.root.id) == nil else { return }
        for item in d.items {
            var job = item.job
            job.prereqs = []
            jobs.insert(job, at: min(item.index, jobs.count))
        }
        if let p = d.root.parent, self.job(p) == nil { jobs[index(d.root.id)!].parent = nil }
        for item in d.items {
            for p in item.job.prereqs where self.job(p) != nil && !loops(for: item.job.id).contains(p) {
                jobs[index(item.job.id)!].prereqs.append(p)
            }
        }
        for link in d.links { add(prereq: link.prereq, to: link.job) }
        settle()
        tidySections()
    }

    /// Sub jobs always sit in the same section as the job they belong to.
    mutating func move(_ id: UUID, toSection section: String) {
        let s = section.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        let family = descendants(of: id).union([id])
        for i in jobs.indices where family.contains(jobs[i].id) { jobs[i].section = s }
        tidySections()
    }

    mutating func rename(section: String, to new: String) {
        let s = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s != section else { return }
        for i in jobs.indices where jobs[i].section == section { jobs[i].section = s }
        if let i = sections.firstIndex(of: section) {
            if sections.contains(s) { sections.remove(at: i) } else { sections[i] = s }
        }
        tidySections()
    }

    /// The job this one would swap with when moved up or down.
    func neighbour(of id: UUID, by step: Int, completedLast: Bool = true) -> Int? {
        guard let i = index(id) else { return nil }
        var j = i + step
        while jobs.indices.contains(j) {
            if jobs[j].section == jobs[i].section, jobs[j].parent == jobs[i].parent,
               !completedLast || jobs[j].done == jobs[i].done { return j }
            j += step
        }
        return nil
    }

    mutating func shift(_ id: UUID, by step: Int, completedLast: Bool = true) {
        guard let i = index(id), let j = neighbour(of: id, by: step, completedLast: completedLast) else { return }
        jobs.swapAt(i, j)
    }

    /// The section that this one would trade places with, going up (-1) or down (1) through those on show.
    func neighbour(ofSection s: String, by step: Int, among shown: [String]) -> String? {
        guard let i = shown.firstIndex(of: s), shown.indices.contains(i + step) else { return nil }
        return shown[i + step]
    }

    /// Moves a section, jobs and all, past the next one on show. Sections a filter is hiding keep their order.
    mutating func shift(section s: String, by step: Int, among shown: [String]) {
        guard let other = neighbour(ofSection: s, by: step, among: shown), let i = sections.firstIndex(of: s) else { return }
        sections.remove(at: i)
        sections.insert(s, at: sections.firstIndex(of: other)! + (step > 0 ? 1 : 0))
    }

    /// Makes a section with nothing in it yet. Gives back the one to use, which may already be there.
    @discardableResult
    mutating func addSection(_ name: String) -> String? {
        let s = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if let known = sections.first(where: { $0.caseInsensitiveCompare(s) == .orderedSame }) { return known }
        sections.append(s)
        return s
    }

    /// Only a section with no jobs can be deleted.
    mutating func delete(section: String) {
        if !jobs.contains(where: { $0.section == section }) { sections.removeAll { $0 == section } }
    }

    /// Lists every section once, adding any that only a job knows about. Empty ones stay until they are deleted.
    mutating func tidySections() {
        var seen: Set<String> = []
        sections.removeAll { !seen.insert($0).inserted }
        for job in jobs where seen.insert(job.section).inserted { sections.append(job.section) }
    }

    // MARK: Display order

    /// Completed jobs go last whatever the sort, unless that is turned off in Settings.
    func sorted(_ list: [Job], by order: SortOrder, completedLast: Bool = true, plan: Plan? = nil) -> [Job] {
        func rank(_ j: Job) -> Int {
            let s = status(j)
            if s == .done && completedLast { return .max }
            switch order {
            case .list: return 0
            case .date: return plan?.spans[j.id]?.start.n ?? 0
            case .priority: return j.priority.rawValue
            case .status: return s == .working ? 0 : s == .ready ? 1 : s == .blocked ? 2 : 3
            }
        }
        return list.enumerated().map { (rank($0.element), $0.offset, $0.element) }
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }

    /// A section as an indented outline, sub jobs under the job they belong to.
    func outline(section: String, by order: SortOrder, completedLast: Bool = true, plan: Plan? = nil) -> [Row] {
        var out: [Row] = []
        func add(_ list: [Job], _ depth: Int) {
            for j in sorted(list, by: order, completedLast: completedLast, plan: plan) {
                out.append(Row(job: j, depth: depth))
                add(children(of: j.id), depth + 1)
            }
        }
        add(jobs.filter { $0.section == section && $0.parent == nil }, 0)
        return out
    }
}
