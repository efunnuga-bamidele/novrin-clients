import Foundation

/// An exact amount: a whole number of ten-thousandths. Never a binary fraction.
/// `Limits` keep the sum of all work below 64 bits.
public struct Money: Hashable, Comparable, Sendable {
    public let units: Int
    static let scale = 10_000
    public static let zero = Money(units: 0)
    public init(units: Int) { self.units = units }
    /// `Money(1250, places: 2)` is 12.50.
    public init(_ n: Int, places: Int = 0) { units = n * Self.ten(4 - places) }
    static func ten(_ n: Int) -> Int { [1, 10, 100, 1_000, 10_000][min(max(n, 0), 4)] }

    /// Only the plain form of the file: `-12.50`. Nil also above the limit or with more than 4 decimals.
    public init?(plain s: some StringProtocol) {
        var u = Substring(s)
        let isNegative = u.first == "-"
        if isNegative { u = u.dropFirst() }
        let p = u.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(p.count), p.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        let whole = p[0].drop { $0 == "0" }, rest = p.count == 2 ? p[1].reversed().drop { $0 == "0" }.reversed().map(String.init).joined() : ""
        guard whole.count <= 12, rest.count <= 4, let w = Int("0" + whole), let r = Int("0" + rest) else { return nil }
        let n = w * Self.scale + r * Self.ten(4 - rest.count)
        units = isNegative ? -n : n
    }
    public var plain: String { plain(digits: 0) }
    /// With at least `digits` decimals: `12.50`. Never fewer than it has.
    public func plain(digits: Int) -> String {
        let m = units.magnitude, rest = m % 10_000
        var d = String(rest)
        d = String(repeating: "0", count: 4 - d.count) + d
        while d.count > digits, d.last == "0" { d.removeLast() }
        return (units < 0 ? "-" : "") + String(m / 10_000) + (d.isEmpty ? "" : "." + d)
    }
    /// How many decimals it has, without zeros at the end.
    public var places: Int { let p = plain.split(separator: "."); return p.count == 2 ? p[1].count : 0 }
    public var isZero: Bool { units == 0 }
    public var isNegative: Bool { units < 0 }
    public var magnitude: Money { Money(units: abs(units)) }

    public static func < (a: Money, b: Money) -> Bool { a.units < b.units }
    public static prefix func - (a: Money) -> Money { Money(units: -a.units) }
    public static func + (a: Money, b: Money) -> Money { Money(units: a.units + b.units) }
    public static func - (a: Money, b: Money) -> Money { Money(units: a.units - b.units) }
    /// Rounded once to so many decimals, halves away from zero. Nil when it is beyond everything.
    public init?(exact d: Decimal, digits: Int) {
        guard abs(d) < 400_000_000_000_000 else { return nil }
        var x = d, r = Decimal()
        NSDecimalRound(&r, &x, digits, .plain)
        // By way of its digits: `intValue` is wrong for some decimals with many digits
        guard let n = Int(NSDecimalNumber(decimal: r * 10_000).stringValue) else { return nil }
        self.init(units: n)
    }
    public var exact: Decimal { Decimal(units) / 10_000 }
    public static func += (a: inout Money, b: Money) { a = a + b }
}
extension Money: Codable {
    public init(from d: any Decoder) throws {
        let c = try d.singleValueContainer(), s = try c.decode(String.self)
        guard let n = Money(plain: s) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "not an amount") }
        self = n
    }
    public func encode(to e: any Encoder) throws { var c = e.singleValueContainer(); try c.encode(plain) }
}
extension Sequence<Money> {
    public func sum() -> Money { reduce(.zero, +) }
}

/// How numbers are written.
public enum NumberStyle: String, Codable, CaseIterable, Sendable {
    case commaPoint, pointComma, spaceComma, apostrophePoint, indian
    public var point: Character { self == .pointComma || self == .spaceComma ? "," : "." }
    public var group: Character { switch self { case .commaPoint, .indian: ","; case .pointComma: "."; case .spaceComma: "\u{a0}"; case .apostrophePoint: "’" } }
    public var example: String { write(Money(123_456_789, places: 2), digits: 2) }

    public static var usual: NumberStyle {
        let l = Locale.current
        if l.decimalSeparator == "," { return l.groupingSeparator == "." ? .pointComma : .spaceComma }
        return ["’", "'"].contains(l.groupingSeparator) ? .apostrophePoint : l.region?.identifier == "IN" ? .indian : .commaPoint
    }
    /// At least `digits` decimals, never fewer than the number has.
    public func write(_ n: Money, digits: Int = 0) -> String {
        let p = n.magnitude.plain(digits: digits).split(separator: ".")
        return (n.isNegative ? "−" : "") + grouped(String(p[0])) + (p.count == 2 ? String(point) + p[1] : "")
    }
    func grouped(_ s: String) -> String {
        let whole = Array(s)
        var out = ""
        for (i, c) in whole.enumerated() {
            let left = whole.count - i
            if i > 0, self == .indian ? (left == 3 || left > 3 && (left - 3) % 2 == 0) : left % 3 == 0 { out.append(group) }
            out.append(c)
        }
        return out
    }
    /// For a field: without groups.
    public func field(_ n: Money, digits: Int = 0) -> String { (n.isNegative ? "-" : "") + n.magnitude.plain(digits: digits).replacingOccurrences(of: ".", with: String(point)) }

    /// What was typed, or nil when it does not fit this way of writing. Nothing is guessed.
    public func read(_ s: String, places: Int, mayBeNegative: Bool = false) -> Money? {
        guard let t = plain(s, mayBeNegative: mayBeNegative), let n = Money(plain: t), n.places <= places, n.magnitude <= Limits.amount else { return nil }
        return n
    }
    private func plain(_ s: String, mayBeNegative: Bool) -> String? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "'", with: "’")
        for space in ["\u{202f}", "\u{2009}", " "] { t = t.replacingOccurrences(of: space, with: "\u{a0}") }
        let isNegative = t.hasPrefix("-")
        if isNegative { t = t.dropFirst().trimmingCharacters(in: .whitespaces) }
        // Many type a point for the decimals here, but some for the thousands: 12.500 could be both
        if self == .spaceComma, let dot = t.lastIndex(of: "."), t.distance(from: dot, to: t.endIndex) == 4 { return nil }
        if self == .spaceComma { t = t.replacingOccurrences(of: ".", with: ",") }
        let p = t.split(separator: point, omittingEmptySubsequences: false)
        guard (1...2).contains(p.count), !isNegative || mayBeNegative, !t.contains("-") else { return nil }
        let groups = p[0].split(separator: group, omittingEmptySubsequences: false)
        if groups.count > 1 {
            let isRight = (1...3).contains(groups[0].count) && groups.last!.count == 3 && groups.dropFirst().dropLast().allSatisfy { $0.count == (self == .indian ? 2 : 3) }
            guard isRight, self != .indian || groups[0].count <= 2 else { return nil }
        }
        let whole = groups.joined(), rest = p.count == 2 ? String(p[1]) : ""
        guard !(whole.isEmpty && rest.isEmpty), p.count == 1 || !rest.isEmpty else { return nil }
        return (isNegative ? "-" : "") + (whole.isEmpty ? "0" : whole) + (rest.isEmpty ? "" : "." + rest)
    }
}

/// Three letters and the number of decimals.
public struct Currency: Hashable, Codable, Sendable {
    public var code: String, digits: Int
    public init(_ code: String, digits: Int? = nil) {
        self.code = code.uppercased()
        self.digits = digits ?? Self.usualDigits(self.code)
    }
    static func usualDigits(_ code: String) -> Int {
        switch code {
        case "BIF", "CLP", "DJF", "GNF", "ISK", "JPY", "KMF", "KRW", "PYG", "RWF", "UGX", "UYI", "VND", "VUV", "XAF", "XOF", "XPF": 0
        case "BHD", "IQD", "JOD", "KWD", "LYD", "OMR", "TND": 3
        case "CLF", "UYW": 4
        default: 2
        }
    }
    public var isRight: Bool { code.utf8.count == 3 && code.utf8.allSatisfy { (65...90).contains($0) } && (0...4).contains(digits) }
    public var symbol: String {
        ["EUR": "€", "USD": "$", "GBP": "£", "JPY": "¥", "CNY": "¥", "INR": "₹", "NGN": "₦", "KRW": "₩", "UAH": "₴", "TRY": "₺", "PLN": "zł", "CZK": "Kč", "SEK": "kr", "NOK": "kr", "DKK": "kr", "BRL": "R$", "ILS": "₪", "VND": "₫", "GHS": "₵", "PHP": "₱", "CAD": "CA$", "AUD": "A$", "NZD": "NZ$", "ZAR": "R"][code] ?? code
    }
    public static let common = ["EUR", "USD", "GBP", "CHF", "AUD", "BRL", "CAD", "CNY", "CZK", "DKK", "GHS", "HUF", "INR", "JPY", "KES", "KWD", "MXN", "NGN", "NOK", "NZD", "PLN", "RON", "SEK", "SGD", "TRY", "UAH", "ZAR"]
    static let known = Set(Locale.commonISOCurrencyCodes).union(common)
}

public enum MoneyLook: String, Codable, CaseIterable, Sendable { case codeAfter, codeBefore, symbolAfter, symbolBefore }
public enum DayLook: String, Codable, CaseIterable, Sendable { case words, points, slashes, monthFirst, plain }

/// How numbers, money and days are written in the window.
public struct Style: Hashable, Codable, Sendable {
    public var numbers: NumberStyle, money: MoneyLook, days: DayLook
    public init(_ numbers: NumberStyle = .commaPoint, _ money: MoneyLook = .codeAfter, _ days: DayLook = .words) { (self.numbers, self.money, self.days) = (numbers, money, days) }

    public func amount(_ n: Money, _ c: Currency) -> String { numbers.write(n, digits: c.digits) }
    /// `plus`: money in gets a plus.
    public func money(_ n: Money, _ c: Currency, plus: Bool = false) -> String {
        let a = amount(n.magnitude, c), sign = n.isNegative ? "−" : plus && !n.isZero ? "+" : ""
        switch money {
        case .codeAfter: return "\(sign)\(a)\u{a0}\(c.code)"
        case .codeBefore: return "\(sign)\(c.code)\u{a0}\(a)"
        case .symbolAfter: return "\(sign)\(a)\u{a0}\(c.symbol)"
        case .symbolBefore: return "\(sign)\(c.symbol)\(c.symbol.last?.isLetter == true ? "\u{a0}" : "")\(a)"
        }
    }
    public static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    public func month(_ m: Month) -> String { "\(Self.months[m.month - 1]) \(m.year)" }
    public static func words(_ d: Day) -> String { "\(d.day) \(months[d.month - 1]) \(d.year)" }
    public func day(_ d: Day) -> String {
        let (y, m, x) = (Day.pad(d.year, 4), Day.pad(d.month, 2), Day.pad(d.day, 2))
        switch days {
        case .words: return Self.words(d)
        case .points: return "\(x).\(m).\(y)"
        case .slashes: return "\(x)/\(m)/\(y)"
        case .monthFirst: return "\(m)/\(x)/\(y)"
        case .plain: return d.text
        }
    }
}

/// Whole numbers written with decimals: 1234500 Wh is `1234.5` kWh with 3 places.
public enum Fixed {
    /// Only the plain form `-12.5`.
    public static func read(_ s: String, places: Int) -> Int? {
        var u = Substring(s)
        let isNegative = u.first == "-"
        if isNegative { u = u.dropFirst() }
        let p = u.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(p.count), p.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        var rest = p.count == 2 ? String(p[1]) : ""
        while rest.last == "0" { rest.removeLast() }
        let whole = p[0].drop { $0 == "0" }
        guard rest.count <= places, whole.count + places <= 18, let n = Int(String(whole) + rest + String(repeating: "0", count: places - rest.count)) ?? (whole.isEmpty && places == 0 ? 0 : nil) else { return nil }
        return isNegative ? -n : n
    }
    /// At least `digits` decimals, never fewer than the number has.
    public static func write(_ n: Int, places: Int, digits: Int = 0) -> String {
        var d = Array(String(n.magnitude))
        if d.count <= places { d = Array(repeating: "0", count: places + 1 - d.count) + d }
        var rest = d.suffix(places)
        while rest.count > digits, rest.last == "0" { rest.removeLast() }
        return (n < 0 ? "-" : "") + String(d.dropLast(places)) + (rest.isEmpty ? "" : "." + String(rest))
    }
}
