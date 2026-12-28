import Foundation

/// A calendar date with no time or time zone, so plans never shift when the clocks change or the Mac travels.
struct Day: Hashable, Comparable, Codable, Strideable {
    /// Days since January 1, 1970.
    var n: Int

    static let earliest = Day(year: 1970, month: 1, day: 1), latest = Day(year: 2199, month: 12, day: 31)

    init(_ n: Int) { self.n = n }

    init(year: Int, month: Int, day: Int) {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400, yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        n = era * 146097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719468
    }

    /// The date on the wall right now, or at the given moment, where this Mac is.
    init(_ date: Date, calendar: Calendar = Day.local) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year!, month: c.month!, day: c.day!)
        self = min(max(self, .earliest), .latest)
    }

    static var local: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }
    static var today: Day { Day(Date()) }

    var parts: (year: Int, month: Int, day: Int) {
        let z = n + 719468, era = (z >= 0 ? z : z - 146096) / 146097, doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153
        let month = mp + (mp < 10 ? 3 : -9)
        return (yoe + era * 400 + (month <= 2 ? 1 : 0), month, doy - (153 * mp + 2) / 5 + 1)
    }

    /// 1 is Sunday, 7 is Saturday.
    var weekday: Int { ((n + 4) % 7 + 7) % 7 + 1 }

    /// Noon on this date, for date pickers and formatting.
    var date: Date {
        let p = parts
        return Day.local.date(from: DateComponents(year: p.year, month: p.month, day: p.day, hour: 12)) ?? Date()
    }

    func advanced(by days: Int) -> Day { Day(n + days) }
    func distance(to other: Day) -> Int { other.n - n }
    static func < (a: Day, b: Day) -> Bool { a.n < b.n }

    var iso: String { let p = parts; return String(format: "%04d-%02d-%02d", p.year, p.month, p.day) }

    /// Nothing if it is not a real date between 1970 and 2199.
    init?(iso: String) {
        let p = iso.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard p.count == 3, let y = p[0], let m = p[1], let d = p[2],
              (1970...2199).contains(y), (1...12).contains(m), (1...31).contains(d) else { return nil }
        self.init(year: y, month: m, day: d)
        guard parts == (y, m, d) else { return nil }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        guard let d = Day(iso: try c.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a date")
        }
        self = d
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(iso)
    }

    /// "Jan 5", with the year when it is not this year.
    func short(from today: Day = .today) -> String {
        parts.year == today.parts.year ? date.formatted(.dateTime.month(.abbreviated).day())
            : date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// "Jan 5 to Jan 8", with the year only where it helps.
    func short(to last: Day, from today: Day = .today) -> String {
        self == last ? short(from: today)
            : "\(short(from: parts.year == last.parts.year ? self : today)) to \(last.short(from: today))"
    }
}

/// Which days work happens on.
struct WorkCalendar {
    let weekdays: Set<Int>
    let off: Set<Day>

    init(weekdays: Set<Int>, off: [Day]) {
        let valid = weekdays.intersection(1...7)
        self.weekdays = valid.isEmpty ? Set(1...7) : valid
        self.off = Set(off)
    }

    func works(_ d: Day) -> Bool { weekdays.contains(d.weekday) && !off.contains(d) }

    /// This day if it is a working day, or the next one that is.
    func next(_ d: Day) -> Day {
        var x = d
        for _ in 0...(off.count + 7) * 7 { if works(x) { return x }; x = x.advanced(by: 1) }
        return d
    }

    /// The morning after the last of so many working days.
    func end(from start: Day, days: Int) -> Day {
        guard days > 0 else { return start }
        var d = next(start)
        for _ in 1..<max(days, 1) { d = next(d.advanced(by: 1)) }
        return d.advanced(by: 1)
    }

    /// The latest start that still finishes so many working days by this morning.
    func start(by end: Day, days: Int) -> Day {
        var d = end, left = days, tries = (days + off.count + 7) * 8
        while left > 0 && tries > 0 { d = d.advanced(by: -1); tries -= 1; if works(d) { left -= 1 } }
        return d
    }

    func count(_ a: Day, _ b: Day) -> Int { a < b ? (a..<b).reduce(0) { $0 + (works($1) ? 1 : 0) } : 0 }
}
