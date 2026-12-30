import Foundation

/// When something comes again. Every date is worked out from the first day, so that 31 January does not become the 28th for good.
public struct Repeats: Hashable, Codable, Sendable {
    public enum Unit: String, Codable, CaseIterable, Sendable { case day, week, month, year }
    public var every: Int, unit: Unit
    /// The first day of the series.
    public var anchor: Day
    /// The date of the series that is waiting now; the follow-up itself may have been put off to a later day.
    public var turn: Day
    /// Counted from the day on which it was done, instead of on fixed days.
    public var fromDone: Bool
    public init(every: Int, _ unit: Unit, from d: Day, fromDone: Bool = false) { (self.every, self.unit, anchor, turn, self.fromDone) = (every, unit, d, d, fromDone) }

    /// The nth date, from 0. Nil after the last day that the app knows.
    public func date(_ n: Int) -> Day? {
        let k = n * every
        guard n >= 0, k < 200_000 else { return nil }
        let d: Day = switch unit { case .day: anchor.adding(days: k); case .week: anchor.adding(days: k * 7); case .month: anchor.adding(months: k); case .year: anchor.adding(months: k * 12) }
        return d <= Limits.last && (n == 0 || d > anchor) ? d : nil
    }
    /// The first date after this day, and how many come before it. Found by halving, because the dates only go up.
    func first(after d: Day) -> (date: Day, number: Int)? {
        var (a, z) = (0, 200_000 / every + 1)
        while a < z { let m = (a + z) / 2; if let x = date(m), x <= d { a = m + 1 } else { z = m } }
        return date(a).map { ($0, a) }
    }
    /// After it was done: the next one, and how many dates were passed over without being done.
    public func next(done today: Day) -> (repeats: Repeats, missed: Int)? {
        var r = self
        if fromDone {
            r.anchor = today
            guard let d = r.date(1) else { return nil }
            (r.anchor, r.turn) = (d, d)
            return (r, 0)
        }
        guard let n = first(after: max(turn, today)) else { return nil }
        let before = first(after: turn)?.number ?? n.number
        r.turn = n.date
        return (r, max(0, n.number - before))
    }
    public var words: String {
        let u = every == 1 ? unit.rawValue : "\(every) \(unit.rawValue)s"
        return fromDone ? "\(every == 1 ? "a" : "") \(u) after it is done".trimmingCharacters(in: .whitespaces) : "every \(u)"
    }
}

/// The day as it is typed in a hurry: `3d`, `in 2 weeks`, `tomorrow`, `fri`, `12 Jan`, `31.1.`, `2027-01-31`. Never a day that has passed.
public enum When {
    private static let days = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
    public static func read(_ s: String, today: Day, _ look: DayLook) -> Day? {
        guard s.utf8.count <= 40 else { return nil }
        var t = Words.fold(s)
        for p in ["IN ", "ON ", "NEXT "] where t.hasPrefix(p) { t = String(t.dropFirst(p.count)) }
        switch t { case "": return nil; case "TODAY": return today; case "TOMORROW", "TMR": return today.adding(days: 1); case "WEEK": return today.adding(days: 7); case "MONTH": return today.adding(months: 1); case "YEAR": return today.adding(months: 12); default: break }
        if t.count >= 3, let n = days.firstIndex(where: { t.hasPrefix($0) }), "MONDAY TUESDAY WEDNESDAY THURSDAY FRIDAY SATURDAY SUNDAY".split(separator: " ")[n].hasPrefix(t) {
            // 1 January 1970 was a Thursday
            let now = ((today.number + 3) % 7 + 7) % 7, ahead = (n - now + 7) % 7
            return today.adding(days: ahead == 0 ? 7 : ahead)
        }
        // A number and a unit
        let digits = t.prefix { $0.isASCII && $0.isNumber }, rest = t.dropFirst(digits.count).trimmingCharacters(in: .whitespaces)
        let d: Day?
        if let n = Int(digits), n > 0, n <= 9_999, !rest.isEmpty, let unit = ["D": 1, "DAY": 1, "DAYS": 1, "W": 7, "WEEK": 7, "WEEKS": 7][rest] { d = today.adding(days: n * unit) } else if let n = Int(digits), n > 0, n <= 2_000, let unit = ["M": 1, "MO": 1, "MONTH": 1, "MONTHS": 1, "Y": 12, "YEAR": 12, "YEARS": 12][rest] { d = today.adding(months: n * unit) } else { d = date(t, today, look) }
        return d.flatMap { $0 >= today && $0 <= Limits.last ? $0 : nil }
    }
    /// Any day that is written whole, also one that has passed. Without a year it is this year, or the last one when that is still to come.
    public static func day(_ s: String, today: Day, _ look: DayLook) -> Day? {
        guard s.utf8.count <= 40 else { return nil }
        let t = Words.fold(s)
        guard let d = date(t, today, look) else { return nil }
        let isWhole = t.split(whereSeparator: { " ./-,".contains($0) }).count == 3
        return isWhole || d == today ? d : (0...8).lazy.compactMap { Day(today.year - $0, d.month, d.day) }.first { $0 <= today }
    }
    private static func date(_ t: String, _ today: Day, _ look: DayLook) -> Day? {
        if let d = Day(text: t) { return d }
        let p = t.split(whereSeparator: { " ./-,".contains($0) }).map(String.init)
        guard (2...3).contains(p.count) else { return nil }
        let m: Int, x: Int
        if let n = DayText.month(p[0]), Int(p[0]) == nil, let a = Int(p[1]) { (m, x) = (n, a) } else if let n = DayText.month(p[1]), Int(p[1]) == nil, let a = Int(p[0]) { (m, x) = (n, a) } else if let a = Int(p[0]), let b = Int(p[1]) { (m, x) = look == .monthFirst ? (a, b) : (b, a) } else { return nil }
        if p.count == 3 { guard let y = Int(p[2]), p[2].count == 4 || p[2].count == 2 else { return nil }; return Day(p[2].count == 2 ? 2000 + y : y, m, x) }
        // Without a year: the next time this day comes; 29 February waits for a leap year
        return (0...8).lazy.compactMap { Day(today.year + $0, m, x) }.first { $0 >= today }
    }
}
