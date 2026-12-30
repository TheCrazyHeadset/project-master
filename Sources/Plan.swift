import Foundation

/// When each job happens, worked out from estimates, prerequisites and what has actually been done.
/// - Finished work stays where it happened, and work in progress runs from the day it started.
/// - Anything not started begins as soon as it can: not before today, the project's start, its own earliest
///   date, or the end of what it waits for. That is the next morning, or the same day for a job that allows it.
/// - A job with sub jobs runs from the first of them to the last.
struct Plan {
    /// From the morning of `start` up to the morning of `end`. The two are the same for a milestone.
    struct Span: Equatable {
        var start: Day, end: Day
        /// The last day of work, or the day a milestone is reached.
        var last: Day
        var isMilestone: Bool { start == end }
    }

    let today: Day
    let calendar: WorkCalendar
    private(set) var spans: [UUID: Span] = [:]
    /// Working days each unfinished job can slip before the whole project finishes later.
    private(set) var slack: [UUID: Int] = [:]
    /// The last day of the project.
    private(set) var finish: Day?

    init(_ project: Project, today: Day = .today) {
        let cal = WorkCalendar(weekdays: project.workdays, off: project.daysOff)
        self.today = today
        calendar = cal
        let byID = Dictionary(project.jobs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let kids = Dictionary(grouping: project.jobs.filter { $0.parent != nil }, by: { $0.parent! })

        /// The job, then what it is part of, and so on up.
        func chain(_ job: Job) -> [Job] {
            var out = [job]
            while let p = out.last!.parent.flatMap({ byID[$0] }), out.count <= byID.count { out.append(p) }
            return out
        }

        var done: [UUID: Span] = [:], visiting: Set<UUID> = []
        func span(_ id: UUID) -> Span {
            if let s = done[id] { return s }
            // Only a damaged file could loop, and it should still open.
            guard let job = byID[id], visiting.insert(id).inserted else { return Span(start: today, end: today, last: today) }
            let out = kids[id].map { group($0.map { span($0.id) }) } ?? single(job)
            done[id] = out
            return out
        }

        func group(_ s: [Span]) -> Span {
            Span(start: s.map(\.start).min()!, end: s.map(\.end).max()!, last: s.map(\.last).max()!)
        }

        /// Whether a job can start on the day this prerequisite finishes. `through` is the job that lists it: this one, or one it
        /// is part of. A wait afterwards still counts in full, and a milestone is already reached that evening.
        func shares(_ job: Job, _ need: Job, through: Job) -> Bool {
            (job.sameDay || through.sameDay) && need.wait == 0 && job.days > 0
        }

        func single(_ job: Job) -> Span {
            if job.done {
                let last = job.doneAt.map { Day($0) } ?? today
                if job.days == 0 { return Span(start: last, end: last, last: last) }
                return Span(start: min(job.startedAt ?? last, last), end: last.advanced(by: 1), last: last)
            }
            let family = chain(job)
            var ready = Day.earliest
            for f in family {
                for p in f.prereqs {
                    guard let need = byID[p] else { continue }
                    let s = span(p)
                    // Something finished this morning frees up the rest of the day.
                    ready = max(ready, (need.done && need.wait == 0) || shares(job, need, through: f) ? s.last : s.end.advanced(by: need.wait))
                }
            }
            if job.progress == .working {
                let start = job.startedAt ?? max(ready, today)
                let end = cal.end(from: start, days: job.days)
                if job.days == 0 { return Span(start: max(start, today), end: max(start, today), last: max(start, today)) }
                // Past its estimate and still going, so it ends today at the earliest.
                let real = max(end, today.advanced(by: 1))
                return Span(start: min(start, real.advanced(by: -1)), end: real, last: real.advanced(by: -1))
            }
            let hold = max(today, project.start ?? today, family.compactMap(\.startAfter).max() ?? today), start = max(ready, hold)
            if job.days == 0 {
                // Reached the moment the work before it ends, which is the evening before.
                return Span(start: start, end: start, last: max(ready.advanced(by: -1), hold))
            }
            let first = cal.next(start), end = cal.end(from: first, days: job.days)
            return Span(start: first, end: end, last: end.advanced(by: -1))
        }
        for j in project.jobs { _ = span(j.id) }
        spans = done
        finish = done.values.map(\.last).max()

        // Backwards from the finish, to see how late each job could end.
        guard let close = done.values.map(\.end).max() else { return }
        let dependents = project.jobs.reduce(into: [UUID: [Job]]()) { d, j in for p in j.prereqs { d[p, default: []].append(j) } }
        var late: [UUID: Day] = [:], busy: Set<UUID> = []
        func leaves(_ id: UUID, _ depth: Int = 0) -> [UUID] {
            guard depth <= byID.count, let k = kids[id] else { return [id] }
            return k.flatMap { leaves($0.id, depth + 1) }
        }
        func latestEnd(_ job: Job) -> Day {
            if let d = late[job.id] { return d }
            guard busy.insert(job.id).inserted else { return close }
            let out = limit(job, evening: 1)
            late[job.id] = out
            return out
        }
        /// A job that shares its last day with the next one has until that evening, unless it is a milestone reached that morning.
        func limit(_ job: Job, evening: Int) -> Day {
            var out = close
            for c in chain(job) {
                for d in dependents[c.id] ?? [] {
                    for t in leaves(d.id) {
                        guard let next = byID[t], next.progress == .notStarted else { continue }
                        out = min(out, cal.start(by: latestEnd(next), days: next.days).advanced(by: shares(next, c, through: d) ? evening : -c.wait))
                    }
                }
            }
            return out
        }
        for j in project.jobs where kids[j.id] == nil && !j.done {
            let s = done[j.id]!
            slack[j.id] = cal.count(s.end, s.last == s.end ? limit(j, evening: 0) : latestEnd(j))
        }
        for j in project.jobs where kids[j.id] != nil && !j.done {
            slack[j.id] = leaves(j.id).compactMap { slack[$0] }.min()
        }
    }

    func isCritical(_ id: UUID) -> Bool { slack[id] == 0 }

    /// Days a job ends after its due date. Nothing if it is on time or has none.
    func daysLate(_ job: Job) -> Int? {
        guard let due = job.due, let s = spans[job.id], s.last > due else { return nil }
        return due.distance(to: s.last)
    }

    func daysPast(_ target: Day?) -> Int? {
        guard let target, let finish, finish > target else { return nil }
        return target.distance(to: finish)
    }

    func label(_ id: UUID) -> String {
        guard let s = spans[id] else { return "" }
        let first = s.isMilestone ? s.last : s.start
        return first.short(to: s.last, from: today)
    }
}

/// A saved copy of the plan, to compare against later.
struct Baseline: Codable, Equatable {
    struct Item: Codable, Equatable { var id: UUID; var start: Day; var end: Day; var last: Day }
    var saved: Day
    var items: [Item]

    init(_ plan: Plan) {
        saved = plan.today
        items = plan.spans.map { Item(id: $0.key, start: $0.value.start, end: $0.value.end, last: $0.value.last) }
            .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    func item(_ id: UUID) -> Item? { items.first { $0.id == id } }
}
