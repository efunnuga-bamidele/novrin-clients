import Foundation

/// Two customers as one: what comes out, before anything is done.
public struct Merge: Sendable {
    public let keep: Contact, other: Contact
    public private(set) var result: Contact
    /// Where the two differ, and where that of the other goes.
    public private(set) var notes: [String] = []
    /// To be looked at.
    public private(set) var warnings: [String] = []
    /// The links of the other, as they will be.
    public private(set) var links: [Link] = []
    /// What comes over.
    public private(set) var entries = 0, followUps = 0, deals = 0

    public init(_ keep: ID, _ other: ID, _ d: Document) throws {
        guard let a = d.contacts[id: keep], let b = d.contacts[id: other], keep != other else { throw Refusal("One of the two is not there any more.") }
        try self.init(a, b)
        d.entries.forEach { if $0.contact == other { entries += 1 } }
        d.followUps.forEach { if $0.contact == other { followUps += 1 } }
        d.deals.forEach { if $0.contact == other { deals += 1 } }
        struct Same: Hashable { var from: ID, to: ID, role: String }
        var seen: Set<Same> = [], between = 0
        d.links.forEach { l in if l.from == keep || l.to == keep { seen.insert(Same(from: l.from, to: l.to, role: Words.fold(l.role))) } }
        d.links.forEach { l in
            guard l.from == other || l.to == other else { return }
            var x = l
            if x.from == other { x.from = keep }; if x.to == other { x.to = keep }
            if x.from == x.to { between += 1; return }
            if seen.insert(Same(from: x.from, to: x.to, role: Words.fold(x.role))).inserted { links.append(x) }
        }
        if between > 0 { notes.append("The link between the two goes, because they are one then.") }
    }
    /// Only the cards. Also for adding a line of a file to somebody who is there.
    public init(_ a: Contact, _ b: Contact) throws {
        guard a.kind == b.kind else { throw Refusal("A person and a company cannot be one. Link them instead.") }
        (keep, other, result) = (a, b, a)
        var r = a
        name(&r)
        r.phones = Self.reaches(a.phones, b.phones, Self.number)
        r.emails = Self.reaches(a.emails, b.emails) { $0.lowercased() }
        r.webs = Self.reaches(a.webs, b.webs) { $0 }
        for x in b.addresses {
            if let n = r.addresses.firstIndex(where: { $0.parts.map(Words.fold) == x.parts.map(Words.fold) && (Words.fold($0.label) == Words.fold(x.label) || $0.label.isEmpty || x.label.isEmpty) }) { if r.addresses[n].label.isEmpty { r.addresses[n].label = x.label } } else { r.addresses.append(x) }
        }
        for x in b.dates {
            if let n = r.dates.firstIndex(where: { Words.fold($0.label) == Words.fold(x.label) && $0.month == x.month && $0.day == x.day && ($0.year == x.year || $0.year == nil || x.year == nil) }) { if r.dates[n].year == nil { r.dates[n].year = x.year } } else { r.dates.append(x) }
        }
        let births = r.dates.filter { Words.fold($0.label) == Words.fold(Yearly.birthday) }
        if births.count > 1 { warnings.append("They have different birthdays. Both stay. Perhaps they are not the same person?") }
        for x in b.fields where !r.fields.contains(x) { r.fields.append(x) }
        for x in b.tags where !r.tags.contains(where: { Words.fold($0) == Words.fold(x) }) { r.tags.append(x) }
        if a.note.isEmpty { r.note = b.note } else if !b.note.isEmpty, !Self.holds(a.note, b.note) { r.note = Self.holds(b.note, a.note) ? b.note : a.note + "\n\n" + b.note; if r.note != b.note { notes.append("Both notes stay, one below the other.") } }
        if a.source.isEmpty { r.source = b.source } else if !b.source.isEmpty, a.source != b.source { r.fields.append(Field("Also came by", b.source)); notes.append("“\(b.source)” goes into the field “Also came by”.") }
        if a.picture == nil { r.picture = b.picture } else if let p = b.picture, p.file != a.picture?.file {
            r.files.append(Attachment(name: "Picture of \(Words.clean(b.display, most: 150)).jpg", file: p.file, bytes: p.bytes))
            notes.append("The second picture goes to the files.")
        }
        for x in b.files where !r.files.contains(x) { r.files.append(x) }
        r.since = min(a.since, b.since)
        if let q = b.quiet, q != a.quiet { if a.quiet == nil { r.quiet = q } else { notes.append("The number of days without word stays as it is for the one that is kept.") } }
        r.former = a.former + [b.key] + b.former
        do throws(Refusal) { try Check.contact(r) } catch { throw Refusal("Nothing is merged: \(error.text)") }
        result = r
    }
    private mutating func name(_ r: inout Contact) {
        guard keep.display != other.display else { return }
        let a = [keep.title, keep.first, keep.last, keep.name], b = [other.title, other.first, other.last, other.name]
        // A title alone says nothing. Filled up only when nothing contradicts: Anna and Anna Berg, but not Anna and Bob Berg
        if zip(a, b).allSatisfy({ $0 == $1 || $0.isEmpty || $1.isEmpty }), zip(a, b).dropFirst().contains(where: { $0 == $1 && !$0.isEmpty }) {
            func full(_ n: Int) -> String { a[n].isEmpty ? b[n] : a[n] }
            (r.title, r.first, r.last, r.name) = (full(0), full(1), full(2), full(3))
            return
        }
        r.fields.append(Field("Also called", other.display))
        notes.append("“\(other.display)” goes into the field “Also called”.")
        if Words.fold(keep.display) != Words.fold(other.display) { warnings.append("Their names are different. Are you sure that they are the same?") }
    }
    /// As whole lines. “Call before 9” is not in “Do not call before 9”.
    static func holds(_ a: String, _ b: String) -> Bool { ("\n" + a + "\n").contains("\n" + b + "\n") }
    /// Same digits, same letters behind them.
    static func number(_ s: String) -> String {
        let k = String(String.UnicodeScalarView(s.unicodeScalars.filter { $0 == "+" || $0.properties.isAlphabetic || $0.properties.numericType != nil })).lowercased()
        return k.isEmpty ? s : k
    }
    private static func reaches(_ a: [Reach], _ b: [Reach], _ key: (String) -> String) -> [Reach] {
        var out = a
        for x in b {
            if let n = out.firstIndex(where: { key($0.text) == key(x.text) && (Words.fold($0.label) == Words.fold(x.label) || $0.label.isEmpty || x.label.isEmpty) }) { if out[n].label.isEmpty { out[n].label = x.label } } else { out.append(x) }
        }
        return out
    }
}
