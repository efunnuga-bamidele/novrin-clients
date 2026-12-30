import Foundation

/// What a document may hold. The same for a file and for each change, so that nothing gets in that could not be saved.
public enum Check {
    /// Everything, or only what is different from a state that was right.
    public static func document(_ d: Document, since old: Document? = nil) throws(Refusal) {
        for (n, most, what) in [(d.contacts.count, Limits.contacts, "customers"), (d.entries.count, Limits.entries, "entries in the history"), (d.followUps.count, Limits.followUps, "follow-ups"), (d.deals.count, Limits.deals, "pieces of work"), (d.links.count, Limits.links, "links"), (d.apart.count, Limits.apart, "pairs that are not the same")] where n > most {
            throw Refusal("There can be at most \(NumberStyle.commaPoint.write(Money(most))) \(what).")
        }
        guard d.next > 0, d.next < 1 << 50 else { throw Refusal("The next number is not right.") }
        try settings(d.settings)
        try steps(d)
        let empty = Rows<Contact>()
        let c = d.contacts.changes(from: old?.contacts ?? empty), l = d.links.changes(from: old?.links ?? Rows()), e = d.entries.changes(from: old?.entries ?? Rows()), f = d.followUps.changes(from: old?.followUps ?? Rows()), w = d.deals.changes(from: old?.deals ?? Rows())
        func number(_ id: ID) throws(Refusal) { guard id > 0, id < d.next else { throw Refusal("A number is not right.") } }
        for x in c.put { try number(x.id); try contact(x) }
        if old == nil {
            var keys: Set<String> = []
            for x in c.put { for k in [x.key] + x.former where !keys.insert(k).inserted { throw Refusal("Two customers have the same key.") } }
        }
        // When somebody is gone, everything is looked at again: nothing may speak of them
        let isWhole = old == nil || !c.gone.isEmpty
        func there(_ id: ID) throws(Refusal) { guard d.contacts[id: id] != nil else { throw Refusal("Something belongs to a customer that is not there.") } }
        for x in isWhole ? Array(d.links) : l.put {
            try number(x.id); try there(x.from); try there(x.to); try text(x.role, "role")
            guard x.from != x.to else { throw Refusal("A customer cannot be linked with itself.") }
        }
        if isWhole {
            var known: Set<ID> = []
            d.contacts.forEach { known.insert($0.id) }
            var isRight = true
            d.entries.forEach { if !known.contains($0.contact) { isRight = false } }
            d.followUps.forEach { if !known.contains($0.contact) { isRight = false } }
            d.deals.forEach { if !known.contains($0.contact) { isRight = false } }
            guard isRight else { throw Refusal("Something belongs to a customer that is not there.") }
            var pairs: Set<Apart> = []
            for p in d.apart { guard p.a < p.b, known.contains(p.a), known.contains(p.b), pairs.insert(p).inserted else { throw Refusal("A pair that is not the same makes no sense.") } }
        } else {
            for x in e.put { try there(x.contact) }
            for x in f.put { try there(x.contact) }
            for x in w.put { try there(x.contact) }
            if d.apart != old?.apart { for p in d.apart { guard p.a < p.b else { throw Refusal("A pair that is not the same makes no sense.") }; try there(p.a); try there(p.b) } }
        }
        for x in e.put { try number(x.id); try entry(x) }
        for x in f.put { try number(x.id); try followUp(x) }
        for x in w.put { try number(x.id); try deal(x) }
        let known = Set(d.steps.map(\.id))
        if old == nil || d.steps.map(\.id) != old?.steps.map(\.id) {
            var isRight = true
            d.deals.forEach { if !known.contains($0.step) { isRight = false } }
            guard isRight else { throw Refusal("Work is on a step that is not there.") }
        } else { for x in w.put where !known.contains(x.step) { throw Refusal("Work is on a step that is not there.") } }
    }

    static func text(_ s: String, _ what: String, most: Int = Limits.text, needed: Bool = false) throws(Refusal) {
        guard s.utf8.count <= most * 4 else { throw Refusal("The \(what) is too long.") }
        if needed, s.isEmpty { throw Refusal("The \(what) is missing.") }
    }
    static func currency(_ s: String) throws(Refusal) { guard Currency(s, digits: 2).isRight, s == s.uppercased() else { throw Refusal("“\(s.prefix(10))” is no currency. It has three letters, such as EUR.") } }
    static func day(_ d: Day) throws(Refusal) { guard d >= Limits.first, d <= Limits.last else { throw Refusal("A day has to be between the years 1900 and 2200.") } }
    private static func settings(_ s: Settings) throws(Refusal) {
        try currency(s.currency)
        guard (0...3_650).contains(s.quiet), s.saved.count <= 50 else { throw Refusal("A setting is not right.") }
        for x in s.saved { try text(x.name, "name of a safe copy") }
    }
    private static func steps(_ d: Document) throws(Refusal) {
        guard d.steps.count <= Limits.steps else { throw Refusal("The board can have at most \(Limits.steps) steps.") }
        guard Set(d.steps.map(\.id)).count == d.steps.count, d.steps.allSatisfy({ $0.id > 0 && $0.id < d.next }) else { throw Refusal("The number of a step is not right.") }
        for s in d.steps { try text(s.name, "name of a step", needed: true) }
        for k in Step.Kind.allCases where !d.steps.contains(where: { $0.kind == k }) { throw Refusal("One step for \(k.rawValue) work has to stay.") }
    }
    private static func attachment(_ a: Attachment) throws(Refusal) {
        try text(a.name, "name of a file", needed: true)
        guard Attachments.isName(a.file), (0...Limits.sheet).contains(a.bytes) else { throw Refusal("The name of a file is not right.") }
    }
    static func contact(_ c: Contact) throws(Refusal) {
        guard Contact.isKey(c.key), c.former.count <= 1_000, c.former.allSatisfy(Contact.isKey) else { throw Refusal("The key of a customer is not right.") }
        guard !c.display.isEmpty else { throw Refusal(c.kind == .company ? "A company needs a name." : "A person needs a name.") }
        guard c.kind == .company ? c.title.isEmpty && c.first.isEmpty && c.last.isEmpty : c.name.isEmpty else { throw Refusal("A customer is a person or a company, not both.") }
        for x in [c.title, c.first, c.last, c.name] { try text(x, "name") }
        try text(c.source, "text"); try text(c.note, "note", most: Limits.note)
        for (n, what) in [(c.phones.count, "telephone numbers"), (c.emails.count, "e-mail addresses"), (c.webs.count, "web addresses"), (c.addresses.count, "addresses"), (c.dates.count, "yearly days"), (c.fields.count, "own fields"), (c.tags.count, "tags")] where n > Limits.many { throw Refusal("“\(c.display)” would have more than \(Limits.many) \(what).") }
        guard c.files.count <= Limits.attachments else { throw Refusal("“\(c.display)” would have more than \(Limits.attachments) files.") }
        for r in c.phones + c.emails + c.webs { try text(r.label, "label"); try text(r.text, "number or address", needed: true) }
        for a in c.addresses { try text(a.label, "label"); try text(a.street, "street", most: 400); for x in [a.postcode, a.city, a.region, a.country] { try text(x, "address") }; if a.isEmpty { throw Refusal("An address is empty.") } }
        for y in c.dates { try text(y.label, "name of a yearly day", needed: true); guard y.isRight else { throw Refusal("A yearly day of “\(c.display)” is not on the calendar.") } }
        for f in c.fields { try text(f.name, "name of a field", needed: true); try text(f.text, "text of a field", most: 1_000) }
        for t in c.tags { try text(t, "tag", needed: true) }
        if let p = c.picture { try attachment(p) }
        for f in c.files { try attachment(f) }
        try day(c.since)
        if let q = c.quiet, !(0...3_650).contains(q) { throw Refusal("A number of days is not right.") }
    }
    private static func entry(_ e: Entry) throws(Refusal) {
        try day(e.at.day)
        try text(e.text, "text of an entry", most: Limits.note); try text(e.agreed, "text of what was agreed", most: Limits.note)
        guard !e.text.isEmpty || !e.agreed.isEmpty else { throw Refusal("An entry needs a text.") }
    }
    private static func followUp(_ f: FollowUp) throws(Refusal) {
        try text(f.text, "text of a follow-up", most: 1_000, needed: true)
        try day(f.day)
        if let d = f.done { try day(d); guard f.repeats == nil else { throw Refusal("A follow-up that is done cannot repeat.") } }
        if let r = f.repeats {
            guard (1...999).contains(r.every) else { throw Refusal("It can come again after 1 to 999 days, weeks, months or years.") }
            try day(r.anchor); try day(r.turn)
            guard r.turn >= r.anchor else { throw Refusal("The days of a follow-up make no sense.") }
        }
    }
    private static func deal(_ x: Deal) throws(Refusal) {
        try text(x.title, "name of the work", needed: true); try text(x.note, "note", most: Limits.note); try currency(x.currency); try day(x.since)
        if let v = x.value, v < .zero || v > Limits.amount { throw Refusal("A value can be from 0 to 9,999,999,999.") }
        for d in [x.expected, x.closed] { if let d { try day(d) } }
    }
}

/// Only what a browser can open, and nothing that runs.
public struct WebAddress: Sendable {
    public let url: URL
    public init?(_ s: String) {
        guard s.utf8.count <= 2_000, !s.contains(where: { $0.isWhitespace || $0.isNewline }), let u = URL(string: s.contains("://") ? s : "https://" + s), ["http", "https"].contains(u.scheme?.lowercased()), let h = u.host(), h.contains("."), u.user() == nil, u.password() == nil else { return nil }
        url = u
    }
}
/// What is handed to the user's own programs, only after a click: the address or number alone.
public enum Outside {
    public static func isEmail(_ s: String) -> Bool {
        let p = s.split(separator: "@", omittingEmptySubsequences: false)
        return p.count == 2 && !p[0].isEmpty && p[1].contains(".") && !p[1].hasPrefix(".") && !p[1].hasSuffix(".") && s.utf8.count <= 320 && !s.unicodeScalars.contains { $0.properties.isWhitespace || $0.value < 33 || "<>()[],;:\\\"?&#%/".unicodeScalars.contains($0) }
    }
    public static func mail(_ s: String) -> URL? {
        guard isEmail(s), let t = s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_~@+!$'*=")) else { return nil }
        return URL(string: "mailto:" + t)
    }
    /// Digits, with a plus in front if there is one. What follows the number, such as “ext 12”, is not dialled.
    public static func dial(_ s: String) -> String? {
        let head = s.prefix { !$0.isLetter && $0 != "," && $0 != ";" && $0 != "#" }.replacingOccurrences(of: "(0)", with: "")
        let digits = head.filter { $0.isASCII && $0.isNumber }
        guard digits.count >= 3, digits.count <= 20 else { return nil }
        return (head.trimmingCharacters(in: CharacterSet(charactersIn: " (\u{a0}")).hasPrefix("+") ? "+" : "") + digits
    }
    public static func call(_ s: String) -> URL? { dial(s).flatMap { URL(string: "tel:" + $0) } }
}
