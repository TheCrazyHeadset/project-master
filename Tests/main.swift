import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) {
    print((ok ? "ok    " : "FAIL  ") + what)
    if !ok { failures += 1 }
}
/// The rules every project must meet, whatever has been done to it.
func sound(_ p: Project) -> Bool {
    p.jobs.allSatisfy { j in
        (!j.done || (p.prerequisites(of: j).allSatisfy(\.done) && p.openChildren(of: j.id).isEmpty))
            && !p.allDependents(of: j.id).contains(j.id) && !p.allRequirements(of: j.id).contains(j.id)
            && j.prereqs.allSatisfy { p.job($0) != nil } && Set(j.prereqs).count == j.prereqs.count
            && p.sections.contains(j.section)
            && (j.parent == nil || p.job(j.parent!)?.section == j.section)
    } && p.sections.flatMap { p.outline(section: $0, by: .priority) }.count == p.jobs.count
}
/// Nothing starts before what it needs has ended, and a job with sub jobs covers them exactly.
func timed(_ p: Project) -> Bool {
    let s = Schedule(p)
    return s.spans.count == p.jobs.count && p.jobs.allSatisfy { j in
        let me = s.spans[j.id]!, kids = p.children(of: j.id).map { s.spans[$0.id]! }
        let needs = (p.prerequisites(of: j) + p.inheritedPrerequisites(of: j)).map { s.spans[$0.id]!.end }
        return me.start >= (needs.max() ?? 0) && me.end > me.start
            && (kids.isEmpty ? me.start == (needs.max() ?? 0) && me.end == me.start + 1
                : me.start == kids.map(\.start).min()! && me.end == kids.map(\.end).max()!)
    }
}

// Prerequisites
var p = Project()
let a = p.addJob(title: "A", section: "One")
let b = p.addJob(title: "B", section: "One")
let c = p.addJob(title: "C", section: "Two")
check(p.add(prereq: a, to: b) && p.add(prereq: b, to: c), "B needs A, C needs B")
check(!p.add(prereq: a, to: b) && !p.add(prereq: a, to: a) && !p.add(prereq: c, to: a), "duplicate, self and loop refused")
check(p.status(p.job(a)!) == .ready && p.status(p.job(b)!) == .blocked, "ready and blocked")
check(!p.complete(b) && !p.start(b), "blocked job cannot be started or completed")
check(p.start(a) && p.status(p.job(a)!) == .working, "start a job")
check(p.complete(a) && p.complete(b) && p.complete(c), "complete in order")
let d = p.addJob(title: "D", section: "Two")
check(!p.add(prereq: d, to: c), "unfinished prerequisite refused on a completed job")
p.reopen(a, as: .working)
check(p.job(a)!.progress == .working && p.job(b)!.progress == .notStarted && p.job(c)!.doneAt == nil, "reopening A reopens B and C")

// Sub jobs
var s = Project()
let brakes = s.addJob(title: "Brakes", section: "Chassis")
let wheels = s.addJob(title: "Wheels", section: "Chassis")
let front = s.addSubJob(title: "Front brake", to: brakes)!
let lever = s.addSubJob(title: "Brake lever", to: front)!
let pin = s.addSubJob(title: "Pivot pin", to: lever)!
check(s.outline(section: "Chassis", by: .list).map(\.depth) == [0, 1, 2, 3, 0], "sub job of a sub job of a sub job")
s.add(prereq: wheels, to: brakes)
check(s.status(s.job(pin)!) == .blocked, "sub jobs wait on the parent's prerequisites")
check(!s.canAdd(prereq: pin, to: wheels), "loop through a sub job refused")
check(!s.canAdd(prereq: brakes, to: lever) && !s.canAdd(prereq: lever, to: brakes), "own parent or sub job refused as prerequisite")
s.complete(wheels)
check(!s.complete(brakes) && !s.complete(front), "parent cannot complete before its sub jobs")
check(s.start(pin) && s.job(brakes)!.progress == .working && s.job(front)!.progress == .working, "starting a sub job starts its parents")
check(s.complete(pin) && s.complete(lever) && s.complete(front) && s.complete(brakes), "complete from the bottom up")
check(s.addSubJob(title: "x", to: brakes) == nil, "completed job takes no new sub jobs")
s.reopen(pin)
check(s.job(brakes)!.progress == .working && s.job(pin)!.progress == .notStarted && sound(s), "reopening a sub job reopens its parents")
s.move(brakes, toSection: "Brakes")
check(s.job(pin)!.section == "Brakes" && sound(s), "sub jobs follow the parent to a new section")
let whole = s
let cut = s.delete(brakes)!
check(cut.items.count == 4 && s.jobs.count == 1, "deleting a job deletes its sub jobs")
s.restore(cut)
check(s.jobs.count == whole.jobs.count && s.job(lever) == whole.job(lever) && s.job(brakes) == whole.job(brakes), "undo brings them all back")

// Sorting
var o = Project()
let ids = (0..<5).map { o.addJob(title: "\($0)", section: "S") }
o.jobs[0].priority = .low; o.jobs[3].priority = .high; o.jobs[4].priority = .high
o.add(prereq: ids[0], to: ids[1])
o.start(ids[2]); o.complete(ids[4])
func titles(_ by: SortOrder) -> String { o.outline(section: "S", by: by).map(\.job.title).joined() }
check(titles(.list) == "01234" , "completed job at the bottom, list order")
o.reopen(ids[4]); o.complete(ids[0])
check(titles(.list) == "12340", "completing the first job moves it to the bottom")
check(titles(.priority) == "34120", "sort by priority")
check(o.outline(section: "S", by: .list, completedLast: false).map(\.job.title).joined() == "01234", "completed jobs stay put when that setting is off")
o.reopen(ids[0])
check(titles(.status) == "20341", "sort by status: working, ready, blocked")
check(o.neighbour(of: ids[0], by: -1) == nil && o.neighbour(of: ids[0], by: 1) == 1, "move up and down limits")

// Version 1.0 file
let old = """
{"name":"Old project","sections":["Engine"],"jobs":[
{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"Strip","section":"Engine","notes":"n","done":true,"doneAt":788000000,"prereqs":[]},
{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FE","title":"Build","section":"Engine","notes":"","done":false,"prereqs":["6F9619FF-8B86-D011-B42D-00C04FC964FF"]}]}
"""
let up = try JSONDecoder().decode(Project.self, from: Data(old.utf8))
check(up.jobs[0].done && up.jobs[0].doneAt != nil && up.jobs[0].notes == "n" && up.jobs[1].prereqs.count == 1
    && up.jobs[1].priority == .normal && up.jobs[1].place == "My shop" && sound(up), "version 1.0 file opens with nothing lost")
let v11 = #"{"name":"B","sections":["E"],"jobs":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"T","section":"E","priority":3,"progress":"working","place":"Bobs","parts":[],"prereqs":[]}]}"#
let up11 = try JSONDecoder().decode(Project.self, from: Data(v11.utf8))
check(up11.jobs[0].priority == .low && up11.jobs[0].progress == .working && up11.jobs[0].place == "Bobs", "version 1.1 priorities 1, 2, 3 become High, Normal, Low")
var full = whole
full.jobs[0].parts = [Part(name: "Lever", source: "eBay", status: .ordered)]
full.jobs[0].place = "Bobs Hardware"
check(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(full)) == full, "save and load round trip")

// The sample project and its map
var st = Project()
Sample.fill(&st)
let keys = Sample.plan.flatMap { $0.rows.map(\.key) }
check(Set(keys).count == keys.count && sound(st), "sample project is valid (\(st.jobs.count) jobs)")
check(timed(st), "sample schedule: \(Schedule(st).steps) steps, nothing starts early")
var steps = 0
while let next = st.jobs.first(where: { st.canComplete($0) }) { st.complete(next.id); steps += 1 }
check(steps == st.jobs.count, "sample project can be finished start to end")

// Random edits
var okRules = true, okMaps = true, okFinish = true, edits = 0
for _ in 0..<50 {
    var r = Project()
    var bin: [Project.Deleted] = []
    for i in 0..<9 { _ = r.addJob(title: "\(i)", section: "\(i % 3)") }
    for _ in 0..<160 {
        guard let x = r.jobs.randomElement()?.id, let y = r.jobs.randomElement()?.id else { break }
        switch Int.random(in: 0..<11) {
        case 0...2: r.add(prereq: x, to: y)
        case 3, 4: r.complete(x)
        case 5: r.start(x)
        case 6: r.reopen(x, as: Bool.random() ? .working : .notStarted)
        case 7, 8: if r.jobs.count < 18 { _ = r.addSubJob(title: "s", to: x) }
        case 9: if r.jobs.count > 5, let g = r.delete(x) { bin.append(g) }
        default: if let g = bin.popLast() { r.restore(g) }
        }
        edits += 1
        if !sound(r) { okRules = false }
    }
    if !timed(r) { okMaps = false }
    while let next = r.jobs.first(where: { r.canComplete($0) }) { r.complete(next.id) }
    if !r.jobs.allSatisfy(\.done) { okFinish = false }
}
check(okRules, "\(edits) random edits never break the rules")
check(okFinish, "every random project can still be finished")
check(okMaps, "every random schedule is right")

// MARK: Dates and the timeline

let utc = { () -> Calendar in var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
check((0..<84000).allSatisfy { n in
    let d = Day(n), c = utc.dateComponents([.year, .month, .day, .weekday], from: Date(timeIntervalSince1970: Double(n) * 86400))
    return d.parts == (c.year!, c.month!, c.day!) && d.weekday == c.weekday! && Day(year: c.year!, month: c.month!, day: c.day!) == d
}, "every date from 1970 to 2199 matches the system calendar")
check(Day(iso: "2027-02-29") == nil && Day(iso: "2028-02-29")?.iso == "2028-02-29" && Day(iso: "9999-01-01") == nil && Day(iso: "x") == nil, "impossible dates are refused")
check((0..<800).allSatisfy { Day(Day($0 + 20000).date) == Day($0 + 20000) }, "dates survive the date picker, clock changes included")

let mon = Day(year: 2027, month: 1, day: 4)   // a Monday
func plan(_ p: Project) -> Plan { Plan(p, today: mon) }
var w = Project()
w.workdays = Set(2...6)
func addW(_ t: String, _ days: Int, after: [UUID] = [], parent: UUID? = nil) -> UUID {
    var j = Job(title: t, section: "S", parent: parent, prereqs: after); j.days = days
    w.jobs.append(j); w.tidySections(); return j.id
}
let strip = addW("Strip", 3), paint = addW("Paint", 2, after: [strip]), wire = addW("Wire", 1), fit = addW("Fit", 1, after: [paint, wire]), ride = addW("Ride", 0, after: [fit])
func span(_ id: UUID, _ p: Project) -> String { let s = plan(p).spans[id]!; return "\(s.start.iso) \(s.last.iso)" }
check(span(strip, w) == "2027-01-04 2027-01-06" && span(paint, w) == "2027-01-07 2027-01-08", "jobs follow their prerequisites")
check(span(fit, w) == "2027-01-11 2027-01-11", "work skips the weekend")
check(span(ride, w) == "2027-01-12 2027-01-11" && plan(w).spans[ride]!.isMilestone, "a milestone falls on the day the work before it ends")
check(plan(w).slack[strip] == 0 && plan(w).slack[wire] == 4 && plan(w).isCritical(fit) && !plan(w).isCritical(wire), "critical path and slack")
var v = w; v.jobs[1].wait = 3
check(span(fit, v) == "2027-01-12 2027-01-12", "drying time holds up what comes next, weekends count")
v = w; v.jobs[1].sameDay = true; v.jobs[3].sameDay = true
check(span(paint, v) == "2027-01-06 2027-01-07" && span(fit, v) == "2027-01-07 2027-01-07" && span(ride, v) == "2027-01-08 2027-01-07", "jobs can share the day their prerequisites finish")
check(plan(v).slack[strip] == 0 && plan(v).slack[paint] == 0 && plan(v).slack[wire] == 3, "and the critical path allows for it")
v.jobs[0].days = 5; check(span(paint, v) == "2027-01-08 2027-01-11", "even when that day is a Friday")
v.jobs[0].wait = 1; check(span(paint, v).hasPrefix("2027-01-11"), "a wait afterwards still counts in full")
v = w; v.jobs[4].sameDay = true; check(span(ride, v) == span(ride, w), "a milestone is reached that evening either way")
v = w; v.jobs[2].prereqs = [ride]; v.jobs[2].sameDay = true; check(span(wire, v) == "2027-01-11 2027-01-11", "work after a milestone can share its day")
v.jobs[4].startAfter = Day(year: 2027, month: 1, day: 12); check(span(ride, v) == "2027-01-12 2027-01-12" && span(wire, v) == "2027-01-12 2027-01-12", "a milestone is never reached before its earliest date")
v = w; v.jobs[1].sameDay = true; let coat = v.addSubJob(title: "Coat", to: paint)!
check(span(coat, v).hasPrefix("2027-01-06") && v.status(v.job(coat)!) == .blocked, "sub jobs follow the job they are part of, and stay blocked until it is their turn")
v = w; v.daysOff = [Day(year: 2027, month: 1, day: 5)]
check(span(strip, v) == "2027-01-04 2027-01-07", "days off are skipped")
v = w; v.jobs[2].startAfter = Day(year: 2027, month: 1, day: 13)
check(span(wire, v) == "2027-01-13 2027-01-13" && span(fit, v) == "2027-01-14 2027-01-14", "an earliest start date is kept")
v = w; v.start = Day(year: 2027, month: 2, day: 1); check(span(strip, v).hasPrefix("2027-02-01"), "nothing starts before the project does")
v = w; v.jobs[3].due = Day(year: 2027, month: 1, day: 8); v.target = Day(year: 2027, month: 1, day: 9)
check(plan(v).daysLate(v.jobs[3]) == 3 && plan(v).daysPast(v.target) == 2 && plan(w).daysLate(w.jobs[3]) == nil, "late jobs and a missed target are counted")
v = w; v.start(strip, on: Day(year: 2026, month: 12, day: 28))
check(span(strip, v) == "2026-12-28 2027-01-04" && span(paint, v).hasPrefix("2027-01-05"), "work past its estimate runs to today and pushes the rest")
v.complete(strip, on: mon.date)
check(span(strip, v) == "2026-12-28 2027-01-04" && span(paint, v).hasPrefix("2027-01-04"), "finished work stays put and frees up the same day")
v.reopen(strip); check(v.jobs[0].startedAt == nil && v.jobs[0].doneAt == nil, "reopening clears the actual dates")
v = w; v.baseline = Baseline(plan(w)); v.jobs[0].days = 5
check(plan(v).spans[fit]!.last > v.baseline!.item(fit)!.last && plan(w).spans[fit]!.last == v.baseline!.item(fit)!.last, "a baseline keeps the old dates")
v.start = mon; v.target = mon; v.daysOff = [mon]; v.jobs[0].due = mon; v.jobs[0].startAfter = mon; v.jobs[0].startedAt = mon; v.jobs[1].sameDay = true
check(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(v)) == v, "everything about dates is saved")
check(!Project().timed && !up11.timed, "time tools start off")
let dated10 = String(decoding: try JSONEncoder().encode(w), as: UTF8.self).replacingOccurrences(of: #","timed":false"#, with: "").replacingOccurrences(of: #""timed":false,"#, with: "")
check(try !dated10.contains("timed") && JSONDecoder().decode(Project.self, from: Data(dated10.utf8)).timed, "a 1.0 project already using dates keeps its timeline")
check(up11.jobs[0].days == 1 && up11.workdays.count == 7 && up11.start == nil, "files from before the timeline open")
let silly = #"{"name":"B","sections":["E"],"jobs":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"T","section":"E","days":99999999,"wait":-5}],"workdays":[0,9]}"#
let tame = try JSONDecoder().decode(Project.self, from: Data(silly.utf8))
check(tame.jobs[0].days == Job.maxDays && tame.jobs[0].wait == 0 && Plan(tame, today: mon).finish != nil, "silly numbers in a file are reined in")

/// Slack has to mean what it says: use it all and the finish holds, one more day and it moves.
var okPlan = true, okSlack = true, shared = 0
for _ in 0..<150 {
    var r = Project()
    r.workdays = Set((1...7).filter { _ in Int.random(in: 0..<4) > 0 })
    r.daysOff = (0..<Int.random(in: 0...4)).map { _ in mon.advanced(by: Int.random(in: 0...20)) }
    for i in 0..<12 {
        let parent = i > 3 && Int.random(in: 0..<4) == 0 ? r.jobs.filter { $0.prereqs.isEmpty }.randomElement()?.id : nil
        var j = Job(title: "\(i)", section: "S", parent: parent); j.days = Int.random(in: 0...5); j.wait = Int.random(in: 0..<4) == 0 ? 2 : 0; j.sameDay = Int.random(in: 0..<3) == 0
        if Int.random(in: 0..<6) == 0 { j.startAfter = mon.advanced(by: Int.random(in: 0...15)) }
        r.jobs.append(j)
        for _ in 0..<2 { if let p = r.jobs.randomElement() { r.add(prereq: p.id, to: j.id) } }
    }
    r.tidySections()
    for j in r.jobs.shuffled().prefix(3) { if Bool.random() { r.complete(j.id, on: mon.date) } else { r.start(j.id, on: mon) } }
    let pl = plan(r), cal = pl.calendar
    for j in r.jobs where j.progress == .notStarted && r.children(of: j.id).isEmpty {
        let s = pl.spans[j.id]!
        for p in r.prerequisites(of: j) + r.inheritedPrerequisites(of: j) where !p.done {
            let lists = r.jobs.filter { $0.prereqs.contains(p.id) && ($0.id == j.id || r.descendants(of: $0.id).contains(j.id)) }
            let share = j.days > 0 && p.wait == 0 && (j.sameDay || lists.allSatisfy(\.sameDay)), need = pl.spans[p.id]!
            if share { shared += s.start == need.last ? 1 : 0 }
            if s.start < (share ? need.last : need.end.advanced(by: p.wait)) { okPlan = false }
        }
        if s.start < mon || (j.days > 0 && (!cal.works(s.start) || cal.count(s.start, s.end) != j.days)) { okPlan = false }
        func stretched(_ by: Int) -> Day { var q = r; q.jobs[q.index(j.id)!].days += by; return plan(q).spans.values.map(\.end).max()! }
        let close = pl.spans.values.map(\.end).max()!, n = pl.slack[j.id]!
        if j.days > 0 && (stretched(n) != close || stretched(n + 1) <= close) { okSlack = false }
    }
}
check(shared > 20, "\(shared) jobs in them share a day with a prerequisite")
check(okPlan, "150 random plans: nothing starts early, estimates add up")
check(okSlack, "150 random plans: slack is exact")

// MARK: Damaged files

func opens(_ jobs: String) -> Project? {
    try? JSONDecoder().decode(Project.self, from: Data(#"{"name":"D","sections":["E"],"jobs":[\#(jobs)]}"#.utf8))
}
func raw(_ n: Int, _ more: String = "") -> String { #"{"id":"00000000-0000-0000-0000-00000000000\#(n)","title":"J","section":"E"\#(more)}"# }
func to(_ n: Int) -> String { #""00000000-0000-0000-0000-00000000000\#(n)""# }
check(opens(raw(1) + "," + raw(1)) == nil, "two jobs with one ID are refused")
check(opens(raw(1, #","parent":\#(to(2))"#) + "," + raw(2, #","parent":\#(to(1))"#)) == nil, "jobs inside each other are refused")
let loose = opens(raw(1, #","parent":\#(to(9)),"prereqs":[\#(to(8))]"#))
check(loose?.jobs[0].parent == nil && loose?.jobs[0].prereqs == [], "links to missing jobs are dropped")

/// Whatever a file says, it is either refused or safe to show.
var survived = 0
for _ in 0..<1500 {
    let n = Int.random(in: 1...7)
    let list = (1...n).map { i -> String in
        func any() -> String { to(Int.random(in: 1...n)) }
        var more = #","prereqs":[\#((0..<Int.random(in: 0...3)).map { _ in any() }.joined(separator: ","))]"#
        if Int.random(in: 0..<3) == 0 { more += #","parent":\#(any())"# }
        if Bool.random() { more += #","sameDay":\#(Bool.random()),"days":\#(Int.random(in: -5...2000)),"wait":\#(Int.random(in: -5...2000))"# }
        if Bool.random() { more += #","progress":"\#(["notStarted", "working", "completed"].randomElement()!)""# }
        for k in ["startAfter", "due", "startedAt"] where Int.random(in: 0..<4) == 0 { more += #","\#(k)":"\#(["1970-01-01", "2199-12-31", "2027-01-20"].randomElement()!)""# }
        return raw(i, more)
    }
    guard let p = opens(list.joined(separator: ",")) else { continue }
    survived += 1
    _ = plan(p); _ = Schedule(p); _ = Baseline(plan(p))
    for j in p.jobs { _ = p.status(j); _ = p.allRequirements(of: j.id); _ = p.allDependents(of: j.id); _ = p.validPrerequisites(for: j.id) }
    for s in p.sections { _ = p.outline(section: s, by: .date, plan: plan(p)) }
}
check(survived > 200, "\(survived) scrambled files opened without a crash or a hang")
let bytes = Array(try JSONEncoder().encode(v))
for _ in 0..<3000 {
    var b = bytes
    for _ in 0..<Int.random(in: 1...4) { b[Int.random(in: 0..<b.count)] = UInt8.random(in: 32...126) }
    if let p = try? JSONDecoder().decode(Project.self, from: Data(b)) { _ = plan(p); _ = Schedule(p) }
}
check(true, "3000 files with random damage")

// MARK: Moving sections

var q = Project()
for s in ["A", "B", "C", "D"] { q.jobs.append(Job(title: s + "1", section: s)); q.jobs.append(Job(title: s + "2", section: s)) }
q.tidySections()
let wasJobs = q.jobs
func shifted(_ s: String, _ by: Int, _ shown: [String]? = nil) -> String { var r = q; r.shift(section: s, by: by, among: shown ?? r.sections); return r.sections.joined() }
check(shifted("C", -1) == "ACBD" && shifted("B", 1) == "ACBD", "sections move up and down one place")
check(shifted("A", -1) == "ABCD" && shifted("D", 1) == "ABCD" && shifted("X", 1) == "ABCD", "not past either end")
check(shifted("D", -1, ["A", "D"]) == "DABC" && shifted("A", 1, ["A", "C"]) == "BCAD", "moves past the next section on show when a filter hides some")
q.shift(section: "D", by: -1, among: q.sections); q.tidySections()
check(q.sections == ["A", "B", "D", "C"] && q.jobs == wasJobs, "jobs are untouched and the order holds")
check(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(q)).sections == q.sections, "the order is saved")

// MARK: Sections with no jobs

var e = Project()
check(e.addSection(" Paint ") == "Paint" && e.addSection("Trim") == "Trim" && e.sections == ["Paint", "Trim"] && e.jobs.isEmpty, "sections can be made before any job")
check(e.addSection("paint") == "Paint" && e.addSection("  ") == nil && e.sections.count == 2, "no blank or repeated sections")
let only = e.addJob(title: "Sand", section: "Paint")
_ = e.delete(only)
check(e.sections == ["Paint", "Trim"], "a section stays when its last job goes")
check(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(e)) == e, "empty sections are saved")
_ = e.addJob(title: "Sand", section: "Paint")
e.delete(section: "Paint"); check(e.sections.contains("Paint") && e.jobs.count == 1, "a section with jobs can't be deleted")
e.delete(section: "Trim"); check(e.sections == ["Paint"], "an empty one can")
let odd = #"{"name":"B","sections":["E","E","F"],"jobs":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"T","section":"G"}]}"#
check(try JSONDecoder().decode(Project.self, from: Data(odd.utf8)).sections == ["E", "F", "G"], "repeated and missing sections in a file are put right")
e.place = "Home"; check(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(e)).place == "Home", "a project's own place is saved")

// MARK: Subsections

var u = Project()
for n in ["Brakes", "Wheels"] { u.addSection(n) }
check(u.addSection(" Front ", in: "Brakes") == "Brakes \u{203A} Front" && u.addSection("Rear", in: "Brakes") == "Brakes \u{203A} Rear" && u.addSection("Front", in: "Wheels") == "Wheels \u{203A} Front", "subsections are made inside a section, and names can repeat in different ones")
let tree = ["Brakes", "Brakes \u{203A} Front", "Brakes \u{203A} Rear", "Wheels", "Wheels \u{203A} Front"]
check(u.sections == tree, "each section is followed by its subsections")
check(u.addSection("front", in: "Brakes") == "Brakes \u{203A} Front" && u.addSection(" ", in: "Brakes") == nil && u.sections == tree, "no blank or repeated ones")
check(u.addSection("Calipers", in: "Brakes \u{203A} Rear") == "Brakes \u{203A} Rear \u{203A} Calipers" && SectionPath.depth("Brakes \u{203A} Rear \u{203A} Calipers") == 2, "they can go inside each other")
check(u.addSection("A \u{203A} B") == "A > B" && SectionPath.parent("A > B") == nil && SectionPath.parent(" \u{203A} X") == nil, "a typed mark doesn't make one by accident")
u.delete(section: "A > B")
let pads = u.addJob(title: "Pads", section: "Brakes \u{203A} Rear"), hub = u.addJob(title: "Hub", section: "Wheels"), piston = u.addJob(title: "Piston", section: "Brakes \u{203A} Rear \u{203A} Calipers")
check(u.jobs(inside: "Brakes").map(\.id) == [pads, piston] && u.jobs(inside: "Wheels").map(\.id) == [hub], "a section counts the jobs in its subsections")
check(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(u)) == u, "subsections are saved")
var u2 = u; u2.delete(section: "Brakes"); check(u2 == u, "a section with jobs in a subsection can't be deleted")
u2.delete(section: "Wheels \u{203A} Front"); check(u2.sections.count == u.sections.count - 1, "an empty subsection can")
u2 = u; _ = u2.delete(hub); u2.delete(section: "Wheels"); check(!u2.sections.contains { $0.hasPrefix("Wheels") }, "an empty section takes its empty subsections along")
u2 = u; u2.rename(section: "Brakes", to: "Stopping")
check(u2.sections == u.sections.map { $0.replacingOccurrences(of: "Brakes", with: "Stopping") } && u2.job(piston)!.section == "Stopping \u{203A} Rear \u{203A} Calipers", "renaming a section takes its subsections and jobs along")
u2 = u; u2.rename(section: "Brakes \u{203A} Rear", to: "Back"); check(u2.job(pads)!.section == "Brakes \u{203A} Back" && u2.job(piston)!.section == "Brakes \u{203A} Back \u{203A} Calipers", "so does renaming a subsection")
u2 = u; u2.rename(section: "Brakes \u{203A} Rear", to: "Front"); check(u2.job(pads)!.section == "Brakes \u{203A} Front" && u2.sections.contains("Brakes \u{203A} Front \u{203A} Calipers") && !u2.sections.contains { $0.contains("Rear") }, "two of the same name become one")
u2 = u; u2.shift(section: "Brakes", by: 1, among: u2.sections); check(u2.sections == ["Wheels", "Wheels \u{203A} Front", "Brakes", "Brakes \u{203A} Front", "Brakes \u{203A} Rear", "Brakes \u{203A} Rear \u{203A} Calipers"] && u2.jobs == u.jobs, "a section moves down with all of its subsections")
u2.shift(section: "Brakes", by: -1, among: u2.sections); check(u2.sections == u.sections, "and back up")
u2.shift(section: "Brakes \u{203A} Rear", by: -1, among: u2.sections); check(Array(u2.sections.prefix(4)) == ["Brakes", "Brakes \u{203A} Rear", "Brakes \u{203A} Rear \u{203A} Calipers", "Brakes \u{203A} Front"], "a subsection moves within its section")
let wasU2 = u2; u2.shift(section: "Brakes \u{203A} Front", by: 1, among: u2.sections); check(u2 == wasU2, "and not out of it")
var dash = Project(); for n in ["Brakes", "Tank", "Brakes - Rear"] { dash.addSection(n) }
let kit = dash.addJob(title: "Kit", section: "Brakes - Rear"); _ = dash.addSubJob(title: "Order it", to: kit)
dash.move(section: "Brakes - Rear", into: "Brakes"); check(dash.sections == ["Brakes", "Brakes \u{203A} Brakes - Rear", "Tank"] && dash.jobs.allSatisfy { $0.section == "Brakes \u{203A} Brakes - Rear" }, "a section can be moved into another, jobs and all")
dash.rename(section: "Brakes \u{203A} Brakes - Rear", to: "Rear"); dash.move(section: "Brakes \u{203A} Rear", into: nil); check(dash.sections == ["Brakes", "Rear", "Tank"] && dash.job(kit)!.section == "Rear", "and back out")
check(!u.canMove(section: "Brakes", into: "Brakes \u{203A} Rear") && !u.canMove(section: "Brakes", into: "Brakes") && !u.canMove(section: "Brakes", into: nil) && !u.canMove(section: "Brakes \u{203A} Front", into: "Wheels") && !u.canMove(section: "Brakes", into: "Nowhere"), "not into itself, or where the name is taken")
let mixed = #"{"name":"B","sections":["X › Y","Z","X","X › W"],"jobs":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"T","section":"Z › Q › R"}]}"#
check(try JSONDecoder().decode(Project.self, from: Data(mixed.utf8)).sections == ["X", "X \u{203A} Y", "X \u{203A} W", "Z", "Z \u{203A} Q", "Z \u{203A} Q \u{203A} R"], "a file in any order is put right, missing sections and all")
var um = u, ut = u; um.rename(section: "Brakes", to: "Stopping"); ut.jobs[ut.index(hub)!].title = "Hubs"
check(um.merged(with: ut, from: u).map { $0.job(hub)!.title == "Hubs" && $0.sections == um.sections } == true, "and they survive changes in two places")

// MARK: Where the parts stand

func parts(_ s: PartStatus...) -> String { var j = Job(title: "J", section: "A"); j.parts = s.map { var p = Part(); p.status = $0; return p }; return j.partsLine }
check(parts(.notOrdered) == "Part not ordered" && parts(.ordered) == "Part ordered" && parts(.arrived) == "Part arrived" && parts() == "", "one part says where it is")
check(parts(.ordered, .ordered) == "2 parts ordered" && parts(.arrived, .arrived, .arrived) == "3 parts arrived", "so do several at the same point")
check(parts(.notOrdered, .arrived, .ordered, .ordered) == "4 parts: 1 arrived, 2 ordered, 1 not ordered", "a mix is counted")

// MARK: The same project changed in two places

var base = Project()
let ja = base.addJob(title: "A", section: "One"), jb = base.addJob(title: "B", section: "One"), jc = base.addJob(title: "C", section: "Two")
func both(_ mine: (inout Project) -> Void, _ theirs: (inout Project) -> Void) -> Project? {
    var m = base, t = base; mine(&m); theirs(&t); return m.merged(with: t, from: base)
}
func title(_ id: UUID, _ s: String) -> (inout Project) -> Void { { $0.jobs[$0.index(id)!].title = s } }
check(both({ _ in }, { _ in }) == base, "nothing changed, nothing to do")
check(both(title(ja, "X"), { _ in })?.jobs.map(\.title) == ["X", "B", "C"] && both({ _ in }, title(ja, "X"))?.jobs.map(\.title) == ["X", "B", "C"], "one side's change is kept, whichever side")
check(both(title(ja, "X"), title(jb, "Y"))?.jobs.map(\.title) == ["X", "Y", "C"], "changes to different jobs are both kept")
check(both(title(ja, "X"), title(ja, "X"))?.jobs.map(\.title) == ["X", "B", "C"], "the same change twice is no clash")
check(both(title(ja, "X"), title(ja, "Y")) == nil && both({ $0.name = "P" }, { $0.name = "Q" }) == nil, "different changes to the same thing are for a person to settle")
check(both({ $0.name = "P" }, { $0.place = "Home"; $0.timed = true }).map { $0.name == "P" && $0.place == "Home" && $0.timed } == true, "project settings are kept from both")
check(both({ _ = $0.addJob(title: "N", section: "New") }, { _ = $0.addJob(title: "M", section: "Two") }).map { Set($0.jobs.map(\.title)) == ["A", "B", "C", "N", "M"] && $0.sections == ["One", "Two", "New"] } == true, "jobs added on both sides are all there")
check(both({ _ = $0.delete(ja) }, title(jb, "Y"))?.jobs.map(\.title) == ["Y", "C"], "a deleted job stays deleted")
check(both({ _ = $0.delete(ja) }, title(ja, "Y")) == nil && both(title(ja, "Y"), { _ = $0.delete(ja) }) == nil, "unless the other side changed it")
check(both({ _ = $0.addSubJob(title: "S", to: ja) }, { _ = $0.delete(ja) }) == nil, "or added a sub job to it")
check(both({ _ = $0.delete(ja) }, { $0.add(prereq: ja, to: jc) }).map { $0.jobs.allSatisfy { $0.prereqs.isEmpty } } == true, "no links to jobs that are gone")
check(both({ $0.add(prereq: ja, to: jb) }, { $0.add(prereq: jb, to: ja) }) == nil, "two halves of a circle are caught")
check(both({ $0.jobs.swapAt(0, 1) }, title(jc, "Z"))?.jobs.map(\.title) == ["B", "A", "Z"] && both(title(jc, "Z"), { $0.jobs.swapAt(0, 1) })?.jobs.map(\.title) == ["B", "A", "Z"], "a new order is kept")
check(both({ $0.jobs.swapAt(0, 1) }, { $0.jobs.swapAt(1, 2) }) == nil, "two new orders are for a person to settle")
check(both({ _ = $0.addSubJob(title: "S", to: ja) }, { $0.move(ja, toSection: "Two") }).map { m in m.jobs.first { $0.title == "S" }?.section == "Two" } == true, "a new sub job follows its job to another section")

// MARK: Version numbers

func newer(_ a: String, _ b: String) -> Bool { Version(a)! > Version(b)! }
check(newer("v1.10", "1.9") && newer("2", "1.9.9") && newer("1.4.1", "v1.4") && !newer("1.4.0", "1.4") && !newer("1.3", "1.4"), "versions compare by number, not by spelling")
check(newer("v1.2.5.1", "1.2.5") && newer("1.2.6", "1.2.5.1") && !newer("1.2.5", "1.2.5.1"), "a small fix such as 1.2.5.1 is newer than 1.2.5 and older than 1.2.6")
check(["", "v", "latest", "1.", ".1", "1..2", "1.4-beta", "1.4/../../x", "1.2.3.4.5", "9999999", "-1", "\u{0661}.2", " 1.4"].allSatisfy { Version($0) == nil }, "anything that isn't a version is refused")

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
