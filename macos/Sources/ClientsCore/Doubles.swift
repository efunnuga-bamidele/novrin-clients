import Foundation

/// Customers that may be there twice. Only proposed.
public struct Doubles: Sendable, Equatable {
    public struct Pair: Identifiable, Equatable, Sendable {
        public var a: ID, b: ID, name = false, emails: [String] = [], phones: [String] = []
        public var id: Apart { Apart(a, b) }
        var weight: Int { (name ? 4 : 0) + (emails.isEmpty ? 0 : 3) + (phones.isEmpty ? 0 : 2) }
    }
    public private(set) var pairs: [Pair] = []
    /// What too many share to be a reason: a switchboard, `info@…`.
    public private(set) var shared: [(text: String, count: Int)] = []
    public static func == (a: Doubles, b: Doubles) -> Bool { a.pairs == b.pairs && a.shared.map(\.text) == b.shared.map(\.text) }
    static let most = 20

    /// The digits of a number without what differs at home and abroad. Nil when it is too short to say anything. What follows, such as “ext 12”, makes it another number.
    static func number(_ s: String) -> (digits: String, tail: String)? {
        let head = s.replacingOccurrences(of: "(0)", with: "").prefix { !$0.isLetter && $0 != "," && $0 != ";" && $0 != "#" }, d = head.filter { $0.isASCII && $0.isNumber }.drop { $0 == "0" }
        guard d.count >= 7 else { return nil }
        return (String(d), s.replacingOccurrences(of: "(0)", with: "").dropFirst(head.count).filter { $0.isASCII && $0.isNumber })
    }
    /// `+49 30 5550101` and `030 5550101`: one ends like the other.
    static func isSame(_ a: String, _ b: String) -> Bool { a == b || a.count != b.count && abs(a.count - b.count) <= 4 && (a.hasSuffix(b) || b.hasSuffix(a)) }
    static func isSameNumber(_ a: String, _ b: String) -> Bool { guard let x = number(a), let y = number(b) else { return false }; return x.tail == y.tail && isSame(x.digits, y.digits) }
    static func name(_ c: Contact) -> String {
        if c.kind == .company { return Words.fold(c.name) }
        return Words.fold([c.first, c.last].joined(separator: " ")).split(whereSeparator: { " ,.-".contains($0) }).sorted().joined(separator: " ")
    }
    public init(_ d: Document, halt: Halt = Halt()) throws(Refusal) {
        struct Key: Hashable { var isPerson: Bool, what: Int, text: String }
        var groups: [Key: [(id: ID, more: String)]] = [:], written: [Key: String] = [:]
        d.contacts.forEach { c in
            let p = c.kind == .person
            var all: Set<Key> = []
            func add(_ what: Int, _ key: String, _ text: String, _ more: String = "") { let k = Key(isPerson: p, what: what, text: key); if !key.isEmpty, all.insert(k).inserted { groups[k, default: []].append((c.id, more)); if written[k] == nil { written[k] = text } } }
            add(0, Self.name(c), c.display)
            for r in c.emails { add(1, r.text.lowercased(), r.text) }
            for r in c.phones { if let n = Self.number(r.text) { add(2, n.digits.suffix(7) + "x" + n.tail, r.text, n.digits) } }
        }
        let apart = Set(d.apart)
        var found: [Apart: Pair] = [:]
        for (k, ids) in groups where ids.count > 1 {
            try halt.check()
            let text = written[k] ?? k.text
            if ids.count > Self.most { shared.append((text, ids.count)); continue }
            for i in ids.indices { for j in ids.indices where j > i {
                let p = Apart(ids[i].id, ids[j].id)
                guard !apart.contains(p), k.what != 2 || Self.isSame(ids[i].more, ids[j].more) else { continue }
                var x = found[p] ?? Pair(a: p.a, b: p.b)
                switch k.what { case 0: x.name = true; case 1: x.emails.append(text); default: x.phones.append(text) }
                found[p] = x
            } }
        }
        pairs = found.values.map { var x = $0; x.emails.sort(); x.phones.sort(); return x }.sorted { ($1.weight, $0.a, $0.b) < ($0.weight, $1.a, $1.b) }
        shared.sort { ($1.count, $0.text) < ($0.count, $1.text) }
    }
}

/// Stops long work from outside.
public final class Halt: @unchecked Sendable {
    private let lock = NSLock()
    private var isOver = false
    public init() {}
    public func stop() { lock.withLock { isOver = true } }
    public var isStopped: Bool { lock.withLock { isOver } }
    public func check() throws(Refusal) { if isStopped { throw Refusal("Stopped. Nothing was changed.") } }
}
