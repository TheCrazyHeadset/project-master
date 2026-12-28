import Foundation

/// Which steps each job takes up when everything starts as early as its prerequisites allow.
/// A plain job takes one step. A job with sub jobs runs from its first sub job to its last.
struct Schedule {
    struct Span: Equatable { var start: Int; var end: Int }

    private(set) var spans: [UUID: Span] = [:]
    var steps: Int { spans.values.map(\.end).max() ?? 0 }

    init(_ project: Project) {
        let byID = Dictionary(uniqueKeysWithValues: project.jobs.map { ($0.id, $0) })
        let children = Dictionary(grouping: project.jobs.filter { $0.parent != nil }, by: { $0.parent! })
        var done: [UUID: Span] = [:]
        var visiting: Set<UUID> = []

        func span(_ id: UUID) -> Span {
            if let s = done[id] { return s }
            // Only a damaged file could loop, and it should still open.
            guard let job = byID[id], visiting.insert(id).inserted else { return Span(start: 0, end: 1) }
            var out: Span
            if let kids = children[id] {
                let s = kids.map { span($0.id) }
                out = Span(start: s.map(\.start).min()!, end: s.map(\.end).max()!)
            } else {
                var start = 0
                for p in project.prerequisites(of: job) + project.inheritedPrerequisites(of: job) {
                    start = max(start, span(p.id).end)
                }
                out = Span(start: start, end: start + 1)
            }
            done[id] = out
            return out
        }
        for j in project.jobs { _ = span(j.id) }
        spans = done
    }
}
