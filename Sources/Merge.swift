import Foundation

extension Project {
    /// Combines the changes made here with the ones in `theirs`, both having started from `base`.
    /// Nothing when both changed the same thing in different ways, which takes a person to settle.
    func merged(with theirs: Project, from base: Project) -> Project? {
        var out = theirs, clash = false

        func pick<T: Equatable>(_ mine: T, _ their: T, _ was: T) -> T {
            if mine == was || mine == their { return their }
            if their != was { clash = true }
            return mine
        }
        func take<T: Equatable>(_ path: WritableKeyPath<Project, T>) {
            out[keyPath: path] = pick(self[keyPath: path], theirs[keyPath: path], base[keyPath: path])
        }
        take(\.name); take(\.sections); take(\.start); take(\.target); take(\.workdays)
        take(\.daysOff); take(\.baseline); take(\.timed); take(\.place)

        func byID(_ p: Project) -> [UUID: Job] { Dictionary(p.jobs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
        let mine = byID(self), their = byID(theirs), was = byID(base)

        // The order comes from whichever side moved jobs. Jobs only the other side has go last.
        func order(_ p: Project) -> [UUID] { p.jobs.map(\.id).filter { mine[$0] != nil && their[$0] != nil && was[$0] != nil } }
        let moved = order(self) != order(base)
        _ = pick(order(self), order(theirs), order(base))
        let (first, second) = moved ? (self, theirs) : (theirs, self)
        var seen: Set<UUID> = []
        let ids = (first.jobs + second.jobs).map(\.id).filter { seen.insert($0).inserted }
        out.jobs = ids.compactMap { pick(mine[$0], their[$0], was[$0]) }

        let left = Set(out.jobs.map(\.id))
        for i in out.jobs.indices {
            // A sub job added here to a job deleted there, or the other way round.
            if let p = out.jobs[i].parent, !left.contains(p) { return nil }
            out.jobs[i].prereqs.removeAll { !left.contains($0) }
        }
        // Each side may be fine alone and still make a circle together.
        guard !clash, !left.contains(where: { out.descendants(of: $0).contains($0) || out.allDependents(of: $0).contains($0) }) else { return nil }
        for i in out.jobs.indices { if let top = out.ancestors(of: out.jobs[i]).last { out.jobs[i].section = top.section } }
        out.settle()
        out.tidySections()
        return out
    }
}
