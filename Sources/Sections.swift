import Foundation

/// A subsection is named by its path, such as "Brakes › Rear". Files stay readable, also by versions that know only sections.
enum SectionPath {
    static let mark = " \u{203A} "

    /// A name as typed, or nothing if it is blank. The mark is kept for paths.
    static func clean(_ typed: String) -> String? {
        let s = typed.replacingOccurrences(of: "\u{203A}", with: ">").trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }

    /// The section it is in, or nothing for a main one.
    static func parent(_ path: String) -> String? {
        guard let r = path.range(of: mark, options: .backwards) else { return nil }
        let p = String(path[..<r.lowerBound])
        return p.trimmingCharacters(in: .whitespaces).isEmpty ? nil : p
    }

    /// Its own name, without the sections it is in.
    static func name(_ path: String) -> String { parent(path).map { String(path.dropFirst($0.count + mark.count)) } ?? path }

    static func depth(_ path: String) -> Int {
        var n = 0, up = parent(path)
        while let p = up { n += 1; up = parent(p) }
        return n
    }

    static func join(_ parent: String?, _ name: String) -> String { parent.map { $0 + mark + name } ?? name }

    /// True for the section itself and everything inside it.
    static func isIn(_ path: String, _ section: String) -> Bool { path == section || path.hasPrefix(section + mark) }
}

extension Project {
    func subsections(of section: String?) -> [String] { sections.filter { SectionPath.parent($0) == section } }

    /// The jobs in a section and in all of its subsections.
    func jobs(inside section: String) -> [Job] { jobs.filter { SectionPath.isIn($0.section, section) } }

    /// Makes a section with nothing in it yet, inside another one if given. Gives back the one to use, which may already be there.
    @discardableResult
    mutating func addSection(_ name: String, in parent: String? = nil) -> String? {
        guard let s = SectionPath.clean(name) else { return nil }
        if let known = taken(s, in: parent) { return known }
        let path = SectionPath.join(parent, s)
        sections.append(path)
        tidySections()
        return path
    }

    private func taken(_ name: String, in parent: String?) -> String? {
        subsections(of: parent).first { SectionPath.name($0).caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Changes a section's own name. Given the name of one beside it, the two become one.
    mutating func rename(section: String, to new: String) {
        guard let s = SectionPath.clean(new) else { return }
        repath(section, to: SectionPath.join(SectionPath.parent(section), s))
    }

    /// Where a section can go: any that isn't inside it and has none of the same name. Nothing stands for the main list.
    func canMove(section: String, into parent: String?) -> Bool {
        guard parent != SectionPath.parent(section), parent.map({ sections.contains($0) && !SectionPath.isIn($0, section) }) ?? true else { return false }
        return taken(SectionPath.name(section), in: parent) == nil
    }

    /// Puts a section inside another, or out in the main list, with its jobs and subsections.
    mutating func move(section: String, into parent: String?) {
        if canMove(section: section, into: parent) { repath(section, to: SectionPath.join(parent, SectionPath.name(section))) }
    }

    private mutating func repath(_ old: String, to new: String) {
        guard new != old else { return }
        func moved(_ s: String) -> String { SectionPath.isIn(s, old) ? new + s.dropFirst(old.count) : s }
        for i in jobs.indices { jobs[i].section = moved(jobs[i].section) }
        if sections.contains(new) {
            let family = sections.filter { SectionPath.isIn($0, old) }
            sections.removeAll { SectionPath.isIn($0, old) }
            sections += family.map(moved)
        } else {
            sections = sections.map(moved)
        }
        tidySections()
    }

    /// The section that this one would trade places with, going up (-1) or down (1) through those on show beside it.
    func neighbour(ofSection s: String, by step: Int, among shown: [String]) -> String? {
        let beside = shown.filter { SectionPath.parent($0) == SectionPath.parent(s) }
        guard let i = beside.firstIndex(of: s), beside.indices.contains(i + step) else { return nil }
        return beside[i + step]
    }

    /// Moves a section, jobs, subsections and all, past the next one on show. Sections a filter is hiding keep their order.
    mutating func shift(section s: String, by step: Int, among shown: [String]) {
        guard let other = neighbour(ofSection: s, by: step, among: shown) else { return }
        let family = sections.filter { SectionPath.isIn($0, s) }
        sections.removeAll { SectionPath.isIn($0, s) }
        let at = step > 0 ? sections.lastIndex { SectionPath.isIn($0, other) }.map { $0 + 1 } : sections.firstIndex(of: other)
        sections.insert(contentsOf: family, at: at ?? sections.count)
    }

    /// Only a section with no jobs can be deleted. Subsections with none go with it.
    mutating func delete(section: String) {
        if jobs(inside: section).isEmpty { sections.removeAll { SectionPath.isIn($0, section) } }
    }

    /// Lists every section once, each followed by its subsections, adding any that only a job knows about.
    /// Empty ones stay until they are deleted.
    mutating func tidySections() {
        var names: [String] = [], seen: Set<String> = []
        func note(_ s: String) {
            guard !seen.contains(s) else { return }
            if let p = SectionPath.parent(s) { note(p) }
            seen.insert(s)
            names.append(s)
        }
        for s in sections { note(s) }
        for j in jobs { note(j.section) }
        let inside = Dictionary(grouping: names, by: SectionPath.parent)
        var out: [String] = []
        func add(_ parent: String?) {
            for s in inside[parent] ?? [] { out.append(s); add(s) }
        }
        add(nil)
        sections = out
    }
}
