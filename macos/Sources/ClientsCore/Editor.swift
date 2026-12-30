import Foundation

/// Every change goes through here, is checked, and can be undone. Only a complete removal cannot.
public struct Editor: Sendable {
    public private(set) var document: Document
    /// Goes up with every change, also with undo and with another file.
    public private(set) var revision: Int
    private struct Past { var title: String, before: Document }
    private var past: [Past] = [], future: [Past] = []

    public init(_ d: Document, revision: Int = 0) throws(Refusal) { try Check.document(d); (document, self.revision) = (d, revision) }
    /// Empty, written as this Mac writes.
    public init(fresh s: Style, currency: String, revision: Int = 0) {
        var d = Document()
        (d.settings.style, d.settings.currency) = (s, Currency(currency, digits: 2).isRight ? currency : "EUR")
        (document, self.revision) = (d, revision)
    }

    // MARK: Undo

    public var undoTitle: String? { past.last?.title }
    public var redoTitle: String? { future.last?.title }
    /// What cannot be right is refused, and nothing has changed then.
    public mutating func change(_ title: String, _ body: (inout Document) throws -> Void) throws {
        var d = document
        try body(&d)
        guard d != document else { return }
        try Check.document(d, since: document)
        past.append(Past(title: title, before: document))
        if past.count > 200 { past.removeFirst(past.count - 200) }
        future = []
        document = d
        revision += 1
    }
    public mutating func undo() -> String? { step(\.past, \.future) }
    public mutating func redo() -> String? { step(\.future, \.past) }
    private mutating func step(_ from: WritableKeyPath<Editor, [Past]>, _ to: WritableKeyPath<Editor, [Past]>) -> String? {
        guard var s = self[keyPath: from].popLast() else { return nil }
        self[keyPath: to].append(Past(title: s.title, before: document))
        s.before.next = max(s.before.next, document.next)
        // Switching notices on or off is between the user and macOS, not a step back; the list of safe copies tells what is out there
        (s.before.settings.notices, s.before.settings.saved) = (document.settings.notices, document.settings.saved)
        document = s.before
        revision += 1
        return s.title
    }
    /// Without a step for undo: what only notes a fact.
    public mutating func note(_ body: (inout Settings) -> Void) throws {
        var d = document
        body(&d.settings)
        guard d != document else { return }
        try Check.document(d, since: document)
        document = d
        revision += 1
    }

    // MARK: Customers

    private static let gone = Refusal("This customer is not there any more.")
    /// New with number 0, otherwise instead of the old one. Gives back its number. A new one can come with links.
    @discardableResult public mutating func put(_ c: Contact, links: [Link] = []) throws -> ID {
        var c = c
        try change(c.id == 0 ? "New Customer" : "Change Customer") { d in
            if c.id == 0 { c.id = d.number() } else {
                guard let old = d.contacts[id: c.id] else { throw Self.gone }
                guard old.kind == c.kind else { throw Refusal("A person stays a person, and a company a company.") }
                (c.key, c.former) = (old.key, old.former)
            }
            d.contacts.put(c)
            for l in links { var l = l; if l.from == 0 { l.from = c.id }; if l.to == 0 { l.to = c.id }; try d.put(l) }
        }
        return c.id
    }
    public mutating func edit(_ id: ID, _ title: String, _ body: (inout Contact) throws -> Void) throws {
        try change(title) { d in
            guard var c = d.contacts[id: id] else { throw Self.gone }
            try body(&c)
            d.contacts.put(c)
        }
    }
    /// With everything that belongs to it.
    public mutating func remove(contact id: ID) throws { try change("Remove Customer") { d in guard d.contacts[id: id] != nil else { throw Self.gone }; d.cut([id]) } }
    /// For good: also out of every step for undo.
    public mutating func erase(contact id: ID) throws {
        guard document.contacts[id: id] != nil else { throw Self.gone }
        var d = document
        d.cut([id])
        try Check.document(d, since: document)
        (past, future, document) = ([], [], d)
        revision += 1
    }
    public mutating func put(_ l: Link) throws { try change(l.id == 0 ? "Link" : "Change Link") { try $0.put(l) } }
    public mutating func remove(link id: ID) throws { try change("Remove Link") { $0.links.remove(id) } }
    /// `other` becomes part of `keep`.
    public mutating func merge(_ keep: ID, _ other: ID) throws {
        try change("Merge") { d in
            let m = try Merge(keep, other, d)
            d.contacts.put(m.result)
            d.entries.update { if $0.contact == other { $0.contact = keep } }
            d.followUps.update { if $0.contact == other { $0.contact = keep } }
            d.deals.update { if $0.contact == other { $0.contact = keep } }
            for l in d.links where l.from == other || l.to == other { d.links.remove(l.id) }
            for l in m.links { d.links.put(l) }
            var pairs: [Apart] = []
            for p in d.apart {
                let x = Apart(p.a == other ? keep : p.a, p.b == other ? keep : p.b)
                if x.a != x.b, !pairs.contains(x) || (p.a != other && p.b != other) { pairs.append(x) }
            }
            var seen: Set<Apart> = []
            d.apart = pairs.filter { seen.insert($0).inserted }
            d.contacts.remove(other)
        }
    }
    public mutating func apart(_ a: ID, _ b: ID) throws { try change("Not the Same") { d in let p = Apart(a, b); if !d.apart.contains(p) { d.apart.append(p) } } }

    // MARK: History

    private static func check(_ at: Stamp, _ today: Day) throws { guard at.day <= today else { throw Refusal("This day has not come yet. For later, make a follow-up.") } }
    @discardableResult public mutating func put(_ e: Entry, today: Day, followUp f: FollowUp? = nil) throws -> ID {
        try Self.check(e.at, today)
        var e = e
        try change(e.id == 0 ? "New Entry" : "Change Entry") { d in
            if e.id == 0 { e.id = d.number() } else if d.entries[id: e.id] == nil { throw Refusal("This entry is not there any more.") }
            d.entries.put(e)
            if var f { f.id = d.number(); d.followUps.put(f) }
        }
        return e.id
    }
    public mutating func remove(entry id: ID) throws { try change("Remove Entry") { $0.entries.remove(id) } }

    // MARK: Follow-ups

    @discardableResult public mutating func put(_ f: FollowUp) throws -> ID {
        var f = f
        try change(f.id == 0 ? "New Follow-Up" : "Change Follow-Up") { d in
            if f.id == 0 { f.id = d.number() } else if d.followUps[id: f.id] == nil { throw Refusal("This follow-up is not there any more.") }
            d.followUps.put(f)
        }
        return f.id
    }
    public mutating func remove(followUp id: ID) throws { try change("Remove Follow-Up") { $0.followUps.remove(id) } }
    public struct Finished: Equatable, Sendable { public init() {}; public var next: Day?, missed = 0, isOver = false }
    /// Done: it goes into the history. A repeating one waits for its next date then, unless it is to stop.
    @discardableResult public mutating func finish(followUp id: ID, today: Day, stop: Bool = false) throws -> Finished {
        var out = Finished()
        try change("Follow-Up Done") { d in
            guard var f = d.followUps[id: id], f.done == nil else { throw Refusal("This follow-up is not there any more, or it is done already.") }
            guard let r = f.repeats, !stop else { (f.repeats, f.done) = (nil, today); d.followUps.put(f); return }
            var past = f
            (past.id, past.repeats, past.done) = (d.number(), nil, today)
            guard let n = r.next(done: today) else { out.isOver = true; (f.repeats, f.done) = (nil, today); d.followUps.put(f); return }
            d.followUps.put(past)
            (f.repeats, f.day) = (n.repeats, n.repeats.turn)
            out.next = f.day; out.missed = n.missed
            d.followUps.put(f)
        }
        return out
    }
    /// Only this date; the series stays.
    public mutating func postpone(followUp id: ID, to day: Day) throws {
        try change("Later") { d in
            guard var f = d.followUps[id: id], f.done == nil else { throw Refusal("This follow-up is not there any more, or it is done already.") }
            f.day = day
            d.followUps.put(f)
        }
    }
    public mutating func reopen(followUp id: ID) throws {
        try change("Not Done Yet") { d in guard var f = d.followUps[id: id] else { return }; f.done = nil; d.followUps.put(f) }
    }

    // MARK: Work

    @discardableResult public mutating func put(_ x: Deal, today: Day) throws -> ID {
        var x = x
        try change(x.id == 0 ? "New Work" : "Change Work") { d in
            if x.id == 0 { x.id = d.number() } else if d.deals[id: x.id] == nil { throw Refusal("This work is not there any more.") }
            x.closed = d.step(x.step)?.kind == .open ? nil : x.closed ?? today
            d.deals.put(x)
        }
        return x.id
    }
    public mutating func move(deal id: ID, to step: ID, today: Day) throws {
        try change("Move Work") { d in
            guard var x = d.deals[id: id], let s = d.step(step) else { throw Refusal("This work is not there any more.") }
            let was = d.step(x.step)?.kind
            x.step = step
            x.closed = s.kind == .open ? nil : was == s.kind ? x.closed ?? today : today
            d.deals.put(x)
        }
    }
    public mutating func remove(deal id: ID) throws { try change("Remove Work") { $0.deals.remove(id) } }
    /// The steps as they are now to be; new ones have number 0. One with work on it cannot go.
    public mutating func put(steps new: [Step], today: Day) throws {
        try change("Change the Board") { d in
            var all = new
            for n in all.indices where all[n].id == 0 { all[n].id = d.number() }
            let kinds = Dictionary(all.map { ($0.id, $0.kind) }, uniquingKeysWith: { a, _ in a })
            for s in d.steps where kinds[s.id] == nil { let n = d.deals.count { $0.step == s.id }; if n > 0 { throw Refusal("“\(s.name)” still has \(n) \(n == 1 ? "piece" : "pieces") of work. Move them first.") } }
            d.steps = all
            d.deals.update { x in if let k = kinds[x.step] { x.closed = k == .open ? nil : x.closed ?? today } }
        }
    }

    // MARK: All

    /// A safe copy takes the place of everything. This too can be undone. Notices stay as the user has them here: no file switches them on.
    public mutating func replaceAll(with new: Document) throws {
        try change("Bring Back a Copy") { d in
            let old = d
            d = new
            (d.next, d.settings.notices) = (max(old.next, new.next), old.settings.notices)
            var seen: Set<SavedCopy> = []
            d.settings.saved = Array((new.settings.saved + old.settings.saved).filter { seen.insert($0).inserted }.suffix(50))
        }
    }
}

extension Document {
    /// A link that says the same as another is not kept twice.
    mutating func put(_ l: Link) throws {
        guard contacts[id: l.from] != nil, contacts[id: l.to] != nil else { throw Refusal("This customer is not there any more.") }
        var l = l
        if links.contains(where: { $0.id != l.id && $0.from == l.from && $0.to == l.to && Words.fold($0.role) == Words.fold(l.role) }) { if l.id != 0 { links.remove(l.id) }; return }
        if l.id == 0 { l.id = number() }
        links.put(l)
    }
    /// Customers with everything that belongs to them.
    mutating func cut(_ ids: Set<ID>) {
        for x in ids { contacts.remove(x) }
        links.removeAll { ids.contains($0.from) || ids.contains($0.to) }
        entries.removeAll { ids.contains($0.contact) }
        followUps.removeAll { ids.contains($0.contact) }
        deals.removeAll { ids.contains($0.contact) }
        apart.removeAll { ids.contains($0.a) || ids.contains($0.b) }
    }
}
