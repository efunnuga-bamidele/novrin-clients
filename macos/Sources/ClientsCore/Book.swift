import Foundation

/// What belongs to whom, and the texts for the search. It follows each change and looks only at what is different.
public struct Book: Sendable {
    public private(set) var document = Document()
    /// The newest first.
    private var entries: [ID: [ID]] = [:], followUps: [ID: [ID]] = [:], deals: [ID: [ID]] = [:], links: [ID: [ID]] = [:]
    /// The last day on which they themselves were heard from.
    private var heard: [ID: Day] = [:]
    private var cards: [ID: [UInt8]] = [:], logs: [ID: [UInt8]] = [:], numbers: [ID: [UInt8]] = [:]
    private var names: [ID: [UInt8]] = [:]
    /// Everybody, by name.
    private var order: [ID] = []
    /// Not done yet, the earliest first.
    public private(set) var open: [FollowUp] = []

    public init() {}
    public init(_ d: Document) { update(d) }

    public mutating func update(_ d: Document) {
        let old = document
        document = d
        let c = d.contacts.changes(from: old.contacts), l = d.links.changes(from: old.links), e = d.entries.changes(from: old.entries), f = d.followUps.changes(from: old.followUps), w = d.deals.changes(from: old.deals)
        let sorting = d.settings.byLast != old.settings.byLast

        // Whose lists change
        var log: Set<ID> = [], work: Set<ID> = [], tie: Set<ID> = [], todo: Set<ID> = []
        func place<T: Identifiable>(_ x: (put: [T], gone: [T]), _ before: Rows<T>, _ lists: inout [ID: [ID]], _ touched: inout Set<ID>, _ owners: (T) -> [ID]) where T.ID == ID {
            var away: [ID: Set<ID>] = [:], here: [ID: [ID]] = [:]
            for y in x.gone { for o in owners(y) { away[o, default: []].insert(y.id) } }
            for y in x.put {
                if let b = before[id: y.id] { for o in owners(b) { away[o, default: []].insert(b.id) } }
                for o in owners(y) { here[o, default: []].append(y.id) }
            }
            for (o, ids) in away { lists[o]?.removeAll(where: ids.contains); touched.insert(o) }
            for (o, ids) in here { lists[o, default: []] += ids; touched.insert(o) }
        }
        place(e, old.entries, &entries, &log) { [$0.contact] }
        place(f, old.followUps, &followUps, &todo) { [$0.contact] }
        place(w, old.deals, &deals, &work) { [$0.contact] }
        place(l, old.links, &links, &tie) { [$0.from, $0.to] }

        for x in c.gone { (entries[x.id], followUps[x.id], deals[x.id], links[x.id], heard[x.id], cards[x.id], logs[x.id], numbers[x.id], names[x.id]) = (nil, nil, nil, nil, nil, nil, nil, nil, nil) }
        for o in log where d.contacts[id: o] != nil {
            var all = (entries[o] ?? []).compactMap { d.entries[id: $0] }
            all.sort { $0.at.order == $1.at.order ? $0.id > $1.id : $0.at.order > $1.at.order }
            entries[o] = all.map(\.id)
            heard[o] = all.first { $0.kind.isWord }?.at.day
        }
        for o in todo { followUps[o]?.sort { a, b in guard let x = d.followUps[id: a], let y = d.followUps[id: b] else { return false }; return (x.day, x.id) < (y.day, y.id) } }

        // The card also has the names of those who are linked
        var near = tie
        for x in c.put { near.insert(x.id); for n in links[x.id] ?? [] { if let k = d.links[id: n] { near.insert(k.other(x.id)) } } }
        for o in near {
            guard let x = d.contacts[id: o] else { continue }
            var t = [x.display, x.note, x.source, x.title]
            t += x.phones.flatMap { [$0.text, $0.label] } + x.emails.flatMap { [$0.text, $0.label] } + x.webs.map(\.text) + x.tags + x.files.map(\.name)
            t += x.addresses.flatMap { [$0.label] + $0.parts } + x.fields.flatMap { [$0.name, $0.text] } + x.dates.map(\.label)
            for n in links[o] ?? [] { if let k = d.links[id: n] { t += [k.role, d.name(k.other(o))] } }
            cards[o] = Self.bytes(t)
            numbers[o] = Array(x.phones.map { $0.text.replacingOccurrences(of: "(0)", with: "").filter { $0.isASCII && $0.isNumber } }.filter { !$0.isEmpty }.joined(separator: " ").utf8)
        }
        for o in log.union(todo).union(work) where d.contacts[id: o] != nil {
            var t: [String] = []
            for n in entries[o] ?? [] { if let y = d.entries[id: n] { t += [y.text, y.agreed] } }
            for n in followUps[o] ?? [] { if let y = d.followUps[id: n] { t.append(y.text) } }
            for n in deals[o] ?? [] { if let y = d.deals[id: n] { t += [y.title, y.note] } }
            logs[o] = Self.bytes(t)
        }
        if sorting { d.contacts.forEach { names[$0.id] = Array(Words.fold($0.sortText(byLast: d.settings.byLast)).utf8) } } else { for x in c.put { names[x.id] = Array(Words.fold(x.sortText(byLast: d.settings.byLast)).utf8) } }
        if sorting || !c.put.isEmpty || !c.gone.isEmpty {
            let all = d.contacts.map { ($0.id, names[$0.id] ?? []) }
            order = all.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1.lexicographicallyPrecedes($1.1) }.map(\.0)
        }
        if !f.put.isEmpty || !f.gone.isEmpty {
            open = []
            d.followUps.forEach { if $0.done == nil { open.append($0) } }
            open.sort { ($0.day, $0.id) < ($1.day, $1.id) }
        }
    }
    private static func bytes(_ t: [String]) -> [UInt8] { Array(Words.fold(t.lazy.filter { !$0.isEmpty }.joined(separator: "\u{1}")).utf8) }

    // MARK: Lists

    public func entries(_ id: ID) -> [Entry] { (entries[id] ?? []).compactMap { document.entries[id: $0] } }
    public func followUps(_ id: ID) -> [FollowUp] { (followUps[id] ?? []).compactMap { document.followUps[id: $0] } }
    public func deals(_ id: ID) -> [Deal] { (deals[id] ?? []).compactMap { document.deals[id: $0] } }
    public func links(_ id: ID) -> [Link] { (links[id] ?? []).compactMap { document.links[id: $0] } }
    public func count(_ id: ID) -> (entries: Int, followUps: Int, deals: Int, links: Int) { (entries[id]?.count ?? 0, followUps[id]?.count ?? 0, deals[id]?.count ?? 0, links[id]?.count ?? 0) }
    public func nextFollowUp(_ id: ID) -> FollowUp? { (followUps[id] ?? []).lazy.compactMap { document.followUps[id: $0] }.first { $0.done == nil } }
    /// The people of a company.
    public func people(_ id: ID) -> [ID] {
        guard document.contacts[id: id]?.kind == .company else { return [] }
        return links(id).map { $0.other(id) }.filter { document.contacts[id: $0]?.kind == .person }
    }
    /// The first company that they are linked with, and as what.
    public func company(_ id: ID) -> (name: String, role: String)? {
        for l in links(id) { if let c = document.contacts[id: l.other(id)], c.kind == .company { return (c.name, l.role) } }
        return nil
    }
    /// For a company also through its people.
    public func lastHeard(_ id: ID) -> Day? { ([heard[id]] + people(id).map { heard[$0] }).compactMap { $0 }.max() }

    // MARK: Not heard from, and yearly days

    public struct Quiet: Identifiable, Equatable, Sendable { public var id: ID, last: Day?, days: Int }
    /// The longest first.
    public func quiet(today: Day) -> [Quiet] {
        var out: [Quiet] = []
        document.contacts.forEach { c in
            let most = c.quiet ?? document.settings.quiet
            guard most > 0 else { return }
            let last = lastHeard(c.id), days = today.number - (last ?? c.since).number
            if days >= most { out.append(Quiet(id: c.id, last: last, days: days)) }
        }
        return out.sorted { ($1.days, $0.id) < ($0.days, $1.id) }
    }
    public struct Coming: Identifiable, Equatable, Sendable { public var id: String, contact: ID, what: Yearly, day: Day }
    public func yearly(today: Day, days: Int) -> [Coming] {
        var out: [Coming] = []
        document.contacts.forEach { c in
            for (n, y) in c.dates.enumerated() {
                let d = y.next(from: today)
                if d.number - today.number <= days { out.append(Coming(id: "\(c.id) \(n)", contact: c.id, what: y, day: d)) }
            }
        }
        return out.sorted { ($0.day, $0.contact, $0.id) < ($1.day, $1.contact, $1.id) }
    }

    // MARK: Search

    public enum Sorting: String, CaseIterable, Sendable { case name, heard, next, added }
    public struct Hit: Identifiable, Equatable, Sendable { public var id: ID; /// Only the history has it.
        public var inHistory: Bool }
    /// Every word has to be somewhere, in the card or in the history. Those where the card has all come first.
    public func find(_ query: String, kind: Contact.Kind? = nil, tag: String = "") -> [Hit] {
        let q = String(query.prefix(300)), words = q.split(whereSeparator: \.isWhitespace).prefix(12).map { Array(Words.fold(String($0)).utf8) }.filter { !$0.isEmpty }
        let digits = Self.digits(q), t = Words.fold(tag)
        var some: [Hit] = [], more: [Hit] = []
        for id in order {
            if kind != nil || !t.isEmpty {
                guard let c = document.contacts[id: id], kind == nil || c.kind == kind, t.isEmpty || c.tags.contains(where: { Words.fold($0) == t }) else { continue }
            }
            if words.isEmpty { some.append(Hit(id: id, inHistory: false)); continue }
            if let n = digits, let has = numbers[id], Self.holds(has, n) || n.count >= 7 && has.split(separator: 32).contains(where: { Self.ends($0, n) }) { some.append(Hit(id: id, inHistory: false)); continue }
            let card = cards[id] ?? [], left = words.filter { !Self.holds(card, $0) }
            if left.isEmpty { some.append(Hit(id: id, inHistory: false)) } else if let l = logs[id], left.allSatisfy({ Self.holds(l, $0) }) { more.append(Hit(id: id, inHistory: true)) }
        }
        return some + more
    }
    public func sorted(_ all: [Hit], by s: Sorting, up: Bool) -> [Hit] {
        func by(_ key: (ID) -> Int?) -> [Hit] {
            let k = all.map { ($0, key($0.id)) }
            // Those without come last, whichever way it goes
            return k.filter { $0.1 != nil }.enumerated().sorted { a, b in a.element.1! == b.element.1! ? a.offset < b.offset : (a.element.1! < b.element.1!) == up }.map(\.element.0) + k.filter { $0.1 == nil }.map(\.0)
        }
        switch s {
        case .name: return up ? all : all.reversed()
        case .heard: return by { lastHeard($0)?.number }
        case .next: return by { nextFollowUp($0)?.day.number }
        case .added: return by { document.contacts[id: $0]?.since.number }
        }
    }
    /// A telephone number, however it is written: without spaces, and without what differs at home and abroad.
    static func digits(_ q: String) -> [UInt8]? {
        guard q.unicodeScalars.allSatisfy({ $0.value < 128 && ($0.properties.numericType != nil) || " +()-/.\u{a0}".unicodeScalars.contains($0) }) else { return nil }
        let t = q.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "(0)", with: "")
        var d = t.filter { $0.isASCII && $0.isNumber }
        while d.first == "0" { d.removeFirst() }
        return d.count >= 3 ? Array(d.utf8) : nil
    }
    /// `+49 30 5550101` finds `030 5550101`.
    private static func ends(_ has: ArraySlice<UInt8>, _ n: [UInt8]) -> Bool { let h = has.drop { $0 == 48 }; return h.count >= 7 && n.count > h.count && n.count - h.count <= 4 && n.suffix(h.count) == h }
    private static func holds(_ text: [UInt8], _ w: [UInt8]) -> Bool {
        guard text.count >= w.count else { return false }
        return text.withUnsafeBytes { t in w.withUnsafeBytes { memmem(t.baseAddress!, t.count, $0.baseAddress!, $0.count) != nil } }
    }
    /// The entries of a customer that have at least one of the words; all when there is none.
    public func entries(_ id: ID, matching query: String) -> [Entry] {
        let words = query.split(whereSeparator: \.isWhitespace).map { Words.fold(String($0)) }.filter { !$0.isEmpty }, all = entries(id)
        guard !words.isEmpty else { return all }
        return all.filter { e in let t = Words.fold(e.text + " " + e.agreed); return words.contains(where: t.contains) }
    }
    public var tags: [String] {
        var seen: [String: String] = [:]
        document.contacts.forEach { for t in $0.tags { let f = Words.fold(t); if seen[f] == nil { seen[f] = t } } }
        return seen.sorted { $0.key < $1.key }.map(\.value)
    }

    // MARK: Work

    /// The sum for each currency. Nil when it is too large.
    public struct Total: Equatable, Sendable { public var sums: [(currency: String, sum: Money)], without: Int
        public static func == (a: Total, b: Total) -> Bool { a.without == b.without && a.sums.map(\.currency) == b.sums.map(\.currency) && a.sums.map(\.sum) == b.sums.map(\.sum) }
    }
    public static func total(_ all: [Deal]) -> Total {
        var s: [String: Money] = [:], n = 0
        for x in all { if let v = x.value { s[x.currency, default: .zero] += v } else { n += 1 } }
        return Total(sums: s.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }, without: n)
    }
    /// The board: open work by its day, closed work by when it was closed.
    public func board() -> [ID: [Deal]] {
        var out: [ID: [Deal]] = [:]
        document.deals.forEach { out[$0.step, default: []].append($0) }
        for s in document.steps { out[s.id]?.sort { a, b in s.kind == .open ? (a.expected ?? Limits.last, a.id) < (b.expected ?? Limits.last, b.id) : (b.closed ?? b.since, b.id) < (a.closed ?? a.since, a.id) } }
        return out
    }
}
