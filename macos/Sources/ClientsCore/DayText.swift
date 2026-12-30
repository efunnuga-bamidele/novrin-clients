import Foundation

/// Several ways to read the same cells. A way is used only when it is the only one that fits all of them.
enum Settled: Equatable {
    /// Nothing to read, or all ways give the same.
    case any, one(Int)
    /// These ways give different results.
    case ask([Int])
    /// `cells[way]` holds what that way makes of each cell.
    static func look<T: Equatable>(_ cells: [[T?]]) -> Settled {
        let n = cells.first?.count ?? 0
        var reads = [Int](repeating: 0, count: cells.count), all = 0, isSame = true
        for i in 0..<n {
            var seen: T?, count = 0, differs = false
            for w in cells.indices { if let x = cells[w][i] { reads[w] += 1; count += 1; if let s = seen { if s != x { differs = true } } else { seen = x } } }
            if count > 0 { all += 1 }
            if differs || count > 0 && count < cells.count { isSame = false }
        }
        if all == 0 || isSame { return .any }
        let fits = cells.indices.filter { reads[$0] == all }
        if fits.count == 1 { return .one(fits[0]) }
        if fits.isEmpty { return .ask(cells.indices.filter { reads[$0] > 0 }) }
        // Both read every cell, and at least once in another way?
        let a = cells[fits[0]]
        return fits.dropFirst().allSatisfy({ cells[$0] == a }) ? .one(fits[0]) : .ask(fits)
    }
}

public enum DayOrder: String, Codable, CaseIterable, Sendable {
    case dayFirst, monthFirst, yearFirst
    public var title: String { switch self { case .dayFirst: "Day, month, year"; case .monthFirst: "Month, day, year"; case .yearFirst: "Year, month, day" } }
}
enum DayText {
    private static let months: [String: Int] = {
        var d: [String: Int] = [:]
        // English, German, French, Spanish, Italian, Portuguese, Dutch; the first letters without accents
        for (n, names) in ["JAN GEN ENE", "FEB FEV", "MAR MAA MRT", "APR AVR ABR", "MAY MAI MAG MEI", "JUN GIU JUIN", "JUL LUG JUIL", "AUG AOU AGO", "SEP SET", "OCT OKT OTT OUT", "NOV", "DEC DEZ DIC DES"].enumerated() { for m in names.split(separator: " ") { d[String(m)] = n + 1 } }
        return d
    }()
    private static let weekdays: Set<String> = ["MON", "TUE", "TUES", "WED", "THU", "THUR", "THURS", "FRI", "SAT", "SUN", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY", "SUNDAY", "MO", "DI", "MI", "DO", "FR", "SA", "SO"]
    static func month(_ w: String) -> Int? { w.count < 3 ? nil : (w.count >= 4 ? months[String(w.prefix(4))] : nil) ?? months[String(w.prefix(3))] }

    private struct Token { var number: Int?, count: Int, word: String, before: String }
    private static func tokens(_ s: String) -> [Token]? {
        var out: [Token] = [], gap = "", text = "", isDigit = false
        func flush() { if !text.isEmpty { out.append(Token(number: isDigit ? Int(text) : nil, count: text.count, word: text, before: gap)); text = ""; gap = "" } }
        guard s.utf8.count <= 60 else { return nil }
        for c in s {
            let d = c.isASCII && c.isNumber, l = c.isLetter
            if d || l { if !text.isEmpty, d != isDigit { flush() }; isDigit = d; text.append(c) } else { flush(); gap.append(c) }
        }
        flush()
        return out
    }
    /// The day in each order: day first, month first, year first. Nil where it is none, or not possible.
    static func read(_ s: String, today: Day, from: Int = 1850) -> [Day?] {
        let none: [Day?] = [nil, nil, nil]
        guard var t = tokens(s), let f = t.first, f.before.allSatisfy(\.isWhitespace) else { return none }
        let limit = today
        func make(_ y: Int, _ m: Int, _ d: Int) -> Day? { y < from ? nil : Day(y, m, d).flatMap { $0 <= limit ? $0 : nil } }
        func isTime(_ rest: ArraySlice<Token>) -> Bool {
            rest.allSatisfy { $0.number != nil || ["T", "Z", "AM", "PM", "UTC", "GMT", "UHR", "H", "CET", "CEST", "EST", "EDT", "PST", "PDT", "BST"].contains($0.word.uppercased()) } && (rest.isEmpty || rest.contains { $0.before.contains(":") || $0.count == 6 || $0.count == 4 && $0.number != nil })
        }
        if t[0].number == nil, weekdays.contains(Words.fold(t[0].word)), t.count > 1 { t.removeFirst(); t[0].before = "" }
        // Without signs: 20261229, 29122026, also with the time right behind
        if t[0].number != nil, t[0].count == 8 || t[0].count == 14 || t[0].count == 6 && t.count == 1 {
            guard isTime(t.dropFirst()) || t.count == 1 || t[0].count == 14 else { return none }
            let c = Array(t[0].word)
            func n(_ a: Int, _ b: Int) -> Int { Int(String(c[a..<b])) ?? 0 }
            if t[0].count == 6 { return [make(Self.year(n(4, 6), today), n(2, 4), n(0, 2)), make(Self.year(n(4, 6), today), n(0, 2), n(2, 4)), make(Self.year(n(0, 2), today), n(2, 4), n(4, 6))] }
            return [t[0].count == 14 ? nil : make(n(4, 8), n(2, 4), n(0, 2)), t[0].count == 14 ? nil : make(n(4, 8), n(0, 2), n(2, 4)), make(n(0, 4), n(4, 6), n(6, 8))]
        }
        guard t.count >= 3, isTime(t.dropFirst(3)) else { return none }
        let (a, b, c) = (t[0], t[1], t[2])
        for x in [b, c] { guard x.before.count <= 3, x.before.allSatisfy({ " /-.,'’\u{a0}".contains($0) }) else { return none } }
        /// A year of 4 digits, or of 2, or of one behind an apostrophe, as QIF has it.
        func year(_ x: Token) -> Int? {
            guard let n = x.number else { return nil }
            if x.before.contains(where: { "'’".contains($0) }), x.count <= 2 { return 2000 + n }
            return x.count == 4 ? n : x.count == 2 ? Self.year(n, today) : nil
        }
        func small(_ x: Token) -> Int? { x.count <= 2 ? x.number : nil }
        // A month with its name leaves no doubt about the month
        if let m = b.number == nil ? month(Words.fold(b.word)) : nil {
            let d = a.count == 4 ? small(c).flatMap { make(a.number ?? 0, m, $0) } : year(c).flatMap { y in small(a).flatMap { make(y, m, $0) } }
            return [d, d, d]
        }
        if let m = a.number == nil ? month(Words.fold(a.word)) : nil {
            let d = year(c).flatMap { y in small(b).flatMap { make(y, m, $0) } }
            return [d, d, d]
        }
        guard let x = a.number, let y = small(b), c.number != nil else { return none }
        if a.count == 4 { return [nil, nil, small(c).flatMap { make(x, y, $0) }] }
        guard a.count <= 2, let z = year(c) else { return none }
        let isPoint = b.before.contains(".")
        let short = a.count == 2 && c.count == 2 && !isPoint && !c.before.contains(where: { "'’".contains($0) }) ? make(Self.year(x, today), y, c.number!) : nil
        return [make(z, y, x), isPoint ? nil : make(z, x, y), short]
    }
    private static func year(_ n: Int, _ today: Day) -> Int { n <= today.year % 100 ? today.year / 100 * 100 + n : (today.year / 100 - 1) * 100 + n }
}
