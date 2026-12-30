import Foundation

public typealias ID = Int

/// A telephone number, an e-mail or a web address, with what it is for.
public struct Reach: Hashable, Codable, Sendable { public var label: String, text: String; public init(_ label: String = "", _ text: String) { (self.label, self.text) = (label, text) } }
public struct Field: Hashable, Codable, Sendable { public var name: String, text: String; public init(_ name: String, _ text: String) { (self.name, self.text) = (name, text) } }
public struct Address: Hashable, Codable, Sendable {
    public var label = "", street = "", postcode = "", city = "", region = "", country = ""
    public init(label: String = "", street: String = "", postcode: String = "", city: String = "", region: String = "", country: String = "") { (self.label, self.street, self.postcode, self.city, self.region, self.country) = (label, street, postcode, city, region, country) }
    var parts: [String] { [street, postcode, city, region, country] }
    public var isEmpty: Bool { parts.allSatisfy(\.isEmpty) }
    /// As on a letter.
    public var lines: [String] { (street.split(whereSeparator: \.isNewline).map(String.init) + [[postcode, city].filter { !$0.isEmpty }.joined(separator: " "), region, country]).filter { !$0.isEmpty } }
}
/// A day that comes every year. The year in which it began may not be known.
public struct Yearly: Hashable, Codable, Sendable {
    public static let birthday = "Birthday"
    public var label: String, month: Int, day: Int, year: Int?
    public init(_ label: String, month: Int, day: Int, year: Int? = nil) { (self.label, self.month, self.day, self.year) = (label, month, day, year) }
    public init(_ label: String, _ d: Day) { self.init(label, month: d.month, day: d.day, year: d.year) }
    public var isRight: Bool { Day(year ?? 2000, month, day) != nil && (year.map { (1000...Limits.last.year).contains($0) } ?? true) }
    /// 29 February is on the 28th in years without it.
    public func day(in y: Int) -> Day { Day(y, month, min(day, Day.length(y, month))) ?? Day(y, 1, 1)! }
    /// Today or later. Nil when it began later still.
    public func next(from today: Day) -> Day { let d = day(in: today.year); return d >= today ? d : day(in: today.year + 1) }
    /// How many years it will be on that day.
    public func years(on d: Day) -> Int? { year.flatMap { d.year > $0 ? d.year - $0 : nil } }
}
/// A file that belongs to a customer. It lies in the folder of the app under its checksum; the name has its ending.
public struct Attachment: Hashable, Codable, Sendable {
    public var name: String, file: String, bytes: Int
    public init(name: String, file: String, bytes: Int) { (self.name, self.file, self.bytes) = (name, file, bytes) }
}

public struct Contact: Identifiable, Hashable, Codable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case person, company }
    public var id: ID
    /// Never changes and is never shown: older copies are searched by it.
    public var key: String
    /// The keys of those that were merged into this one.
    public var former: [String] = []
    public var kind: Kind
    /// Of a person: `Dr`, given names, family name.
    public var title = "", first = "", last = ""
    /// Of a company.
    public var name = ""
    public var phones: [Reach] = [], emails: [Reach] = [], webs: [Reach] = [], addresses: [Address] = [], dates: [Yearly] = [], fields: [Field] = [], tags: [String] = [], note = ""
    /// How they came to you.
    public var source = ""
    public var picture: Attachment?
    public var files: [Attachment] = []
    /// When they were added.
    public var since: Day
    /// Days without word before they are named; 0 is never, nil is as in the settings.
    public var quiet: Int?
    public init(id: ID = 0, _ kind: Kind, first: String = "", last: String = "", name: String = "", since: Day) {
        (self.id, self.kind, self.first, self.last, self.name, self.since) = (id, kind, first, last, name, since)
        key = Self.newKey()
    }
    public static func newKey() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }
    static func isKey(_ s: String) -> Bool { s.utf8.count == 32 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }

    public var display: String {
        if kind == .company { return name }
        return [title, first, last].filter { !$0.isEmpty }.joined(separator: " ")
    }
    /// For lists in order: the family name first, if wanted.
    public func sortText(byLast: Bool) -> String { kind == .company ? name : (byLast ? [last, first] : [first, last]).filter { !$0.isEmpty }.joined(separator: " ") + (first.isEmpty && last.isEmpty ? title : "") }
    public var initials: String {
        let w = kind == .company ? name.split(separator: " ").prefix(2).map(String.init) : [first, last].filter { !$0.isEmpty }
        return w.compactMap(\.first).map { String($0).uppercased() }.joined()
    }
    public var stored: [String] { (picture.map { [$0.file] } ?? []) + files.map(\.file) }
}

/// Two customers that belong together: `from` is the `role` of `to`.
public struct Link: Identifiable, Hashable, Codable, Sendable {
    public var id: ID, from: ID, to: ID, role: String
    public init(id: ID = 0, from: ID, to: ID, role: String = "") { (self.id, self.from, self.to, self.role) = (id, from, to, role) }
    public func other(_ x: ID) -> ID { x == from ? to : from }
}

/// One line of the history.
public struct Entry: Identifiable, Hashable, Codable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case call, visit, message, letter, job, note
        /// Were they heard from? A note is only written down.
        public var isWord: Bool { self != .note }
    }
    public var id: ID, contact: ID, kind: Kind, at: Stamp, text: String, agreed: String
    public init(id: ID = 0, contact: ID, _ kind: Kind, at: Stamp, _ text: String, agreed: String = "") { (self.id, self.contact, self.kind, self.at, self.text, self.agreed) = (id, contact, kind, at, text, agreed) }
}

public struct FollowUp: Identifiable, Hashable, Codable, Sendable {
    public var id: ID, contact: ID, text: String
    /// When it is due; can be later than its place in the series.
    public var day: Day
    public var repeats: Repeats?
    /// The day on which it was done; then it never repeats.
    public var done: Day?
    public init(id: ID = 0, contact: ID, _ text: String, day: Day, repeats: Repeats? = nil, done: Day? = nil) { (self.id, self.contact, self.text, self.day, self.repeats, self.done) = (id, contact, text, day, repeats, done) }
}

public struct Step: Identifiable, Hashable, Codable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case open, won, lost }
    public var id: ID, name: String, kind: Kind
    public init(id: ID = 0, _ name: String, _ kind: Kind = .open) { (self.id, self.name, self.kind) = (id, name, kind) }
}
/// Possible, won or lost work.
public struct Deal: Identifiable, Hashable, Codable, Sendable {
    public var id: ID, contact: ID, title: String, step: ID, value: Money?, currency: String, expected: Day?, note = "", since: Day
    /// The day on which it was won or lost.
    public var closed: Day?
    public init(id: ID = 0, contact: ID, _ title: String, step: ID, value: Money? = nil, currency: String, expected: Day? = nil, since: Day) { (self.id, self.contact, self.title, self.step, self.value, self.currency, self.expected, self.since) = (id, contact, title, step, value, currency, expected, since) }
}
/// Looked alike, but are not the same. The smaller number first.
public struct Apart: Hashable, Codable, Sendable { public var a: ID, b: ID; public init(_ x: ID, _ y: ID) { (a, b) = (min(x, y), max(x, y)) } }
/// A safe copy that was saved somewhere: only its name and day.
public struct SavedCopy: Hashable, Codable, Sendable { public var name: String, day: Day; public init(_ name: String, _ day: Day) { (self.name, self.day) = (name, day) } }

public struct Settings: Hashable, Codable, Sendable {
    public var style = Style(), currency = "EUR", byLast = true, quiet = 90, notices = false
    public var saved: [SavedCopy] = []
    public init() {}
}

public struct Document: Equatable, Codable, Sendable {
    /// The next number for anything. It never goes back.
    public internal(set) var next: ID = 1
    public var settings = Settings()
    public internal(set) var steps: [Step] = [], apart: [Apart] = []
    public internal(set) var contacts = Rows<Contact>(), links = Rows<Link>(), entries = Rows<Entry>(), followUps = Rows<FollowUp>(), deals = Rows<Deal>()

    public init() { for s in [Step("Asked"), Step("Offered"), Step("Won", .won), Step("Lost", .lost)] { var s = s; s.id = number(); steps.append(s) } }
    mutating func number() -> ID { defer { next += 1 }; return next }
    public var isEmpty: Bool { contacts.isEmpty }
    public func name(_ id: ID) -> String { contacts[id: id]?.display ?? "" }
    public func step(_ id: ID) -> Step? { steps.first { $0.id == id } }
    /// Every file that a customer has.
    public var files: Set<String> { var all: Set<String> = []; contacts.forEach { all.formUnion($0.stored) }; return all }
}
