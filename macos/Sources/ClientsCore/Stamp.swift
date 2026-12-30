import Foundation

/// A day, and if known the clock on the wall of the place: `2026-03-01 18:30`.
public struct Stamp: Hashable, Comparable, Sendable, Codable {
    public var day: Day, minute: Int?
    public init(_ day: Day, _ minute: Int? = nil) { (self.day, self.minute) = (day, minute.map { min(max($0, 0), 1439) }) }
    /// Without a time: the start of the day.
    public var order: Int { day.number * 1440 + (minute ?? 0) }
    public static func < (a: Stamp, b: Stamp) -> Bool { a.order < b.order }
    public static func clock(_ m: Int) -> String { Day.pad(m / 60, 2) + ":" + Day.pad(m % 60, 2) }
    public var text: String { day.text + (minute.map { " " + Self.clock($0) } ?? "") }
    public init?(text: String) {
        guard let d = Day(text: String(text.prefix(10))) else { return nil }
        if text.count == 10 { self.init(d); return }
        guard text.count == 16, text.dropFirst(10).first == " ", let m = Self.minute(String(text.suffix(5))) else { return nil }
        self.init(d, m)
    }
    public static func minute(_ s: String) -> Int? {
        let p = s.split(separator: ":", omittingEmptySubsequences: false)
        guard p.count == 2, (1...2).contains(p[0].count), p[1].count == 2, let h = Day.digits(p[0]), let m = Day.digits(p[1]), h < 24, m < 60 else { return nil }
        return h * 60 + m
    }
    public init(from d: any Decoder) throws {
        let c = try d.singleValueContainer(), s = try c.decode(String.self)
        guard let x = Stamp(text: s) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "not a day with a time") }
        self = x
    }
    public func encode(to e: any Encoder) throws { var c = e.singleValueContainer(); try c.encode(text) }
}
