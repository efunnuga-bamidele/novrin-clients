import Foundation

/// Tables for other programs: everything, a file for each kind of thing.
public enum Export {
    private static let signs = Set("=+-@\t\r\n＝＋－＠".unicodeScalars)
    /// Would a table program take it for a formula? Marks in front that this app put there do not count.
    private static func isRisky(_ s: Substring) -> Bool {
        guard let c = s.drop(while: { $0 == "'" }).unicodeScalars.first(where: { !$0.properties.isWhitespace || signs.contains($0) }) else { return false }
        return signs.contains(c)
    }
    public static func safe(_ s: String) -> String { isRisky(s[...]) ? "'" + s : s }
    /// The other way, so that a text comes back as it was.
    static func unsafed(_ s: String) -> String { s.first == "'" && isRisky(s.dropFirst()) ? String(s.dropFirst()) : s }
    private static func cell(_ s: String) -> String { s.contains { "\",;|\n\r\t".contains($0) || $0 == "\r\n" } ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s }
    static func file(_ rows: [[String]], _ style: Style) -> Data {
        let sep = style.numbers.point == "," ? ";" : ","
        return Data([0xEF, 0xBB, 0xBF]) + Data((rows.map { $0.map { cell(safe($0)) }.joined(separator: sep) }.joined(separator: "\r\n") + "\r\n").utf8)
    }
    /// Can be read again: as many columns as the customer with the most numbers needs, up to nine.
    static func customers(_ all: [Contact], _ book: Book) -> [[String]] {
        func most(_ n: (Contact) -> Int) -> Int { min(9, max(1, all.map(n).max() ?? 1)) }
        let phones = most(\.phones.count), mails = most(\.emails.count)
        func names(_ s: String, _ n: Int) -> [String] { (1...n).map { $0 == 1 ? s : "\(s) \($0)" } }
        func some(_ r: [Reach], _ n: Int) -> [String] { (0..<n).map { $0 < r.count ? r[$0].text : "" } }
        var out = [["Kind", "Title prefix", "First name", "Family name", "Name of the company", "Company", "Role"] + names("E-mail", mails) + names("Phone", phones) + ["Web", "Street", "Postcode", "City", "Region", "Country", "Birthday", "Tags", "How they came", "Added on", "Note"]]
        for c in all {
            let k = c.kind == .person ? book.company(c.id) : nil, a = c.addresses.first ?? Address()
            let b = c.dates.first { $0.label == Yearly.birthday }.map { y in (y.year.map { Day.pad($0, 4) + "-" } ?? "--") + Day.pad(y.month, 2) + "-" + Day.pad(y.day, 2) } ?? ""
            out.append([c.kind.rawValue, c.title, c.first, c.last, c.name, k?.name ?? "", k?.role ?? ""] + some(c.emails, mails) + some(c.phones, phones) + [c.webs.map(\.text).joined(separator: " "), a.street, a.postcode, a.city, a.region, a.country, b, c.tags.joined(separator: ", "), c.source, c.since.text, c.note])
        }
        return out
    }
    public static func all(_ d: Document, _ book: Book) -> [(name: String, data: Data)] {
        let style = d.settings.style
        func who(_ id: ID) -> [String] { [String(id), d.name(id)] }
        let all = Array(d.contacts)
        var details = [["Number", "Customer", "What", "Label", "Text"]]
        for c in all {
            func add(_ what: String, _ label: String, _ text: String) { details.append(who(c.id) + [what, label, text]) }
            for x in c.phones { add("Telephone", x.label, x.text) }; for x in c.emails { add("E-mail", x.label, x.text) }; for x in c.webs { add("Web", x.label, x.text) }
            for a in c.addresses { add("Address", a.label, a.lines.joined(separator: ", ")) }
            for y in c.dates { add("Yearly day", y.label, (y.year.map { Day.pad($0, 4) + "-" } ?? "--") + Day.pad(y.month, 2) + "-" + Day.pad(y.day, 2)) }
            for f in c.fields { add("Own field", f.name, f.text) }; for t in c.tags { add("Tag", "", t) }; for f in c.files { add("File", "", f.name) }
        }
        var links = [["Number", "Customer", "Role", "Number of the other", "The other"]], history = [["Number", "Customer", "Day", "Time", "Kind", "Text", "Agreed"]], follow = [["Number", "Customer", "Day", "Text", "Repeats", "Done on"]], work = [["Number", "Customer", "Work", "Step", "Value", "Currency", "Expected", "Since", "Won or lost on", "Note"]]
        d.links.forEach { links.append(who($0.from) + [$0.role] + who($0.to)) }
        d.entries.forEach { e in history.append(who(e.contact) + [e.at.day.text, e.at.minute.map(Stamp.clock) ?? "", e.kind.rawValue, e.text, e.agreed]) }
        d.followUps.forEach { f in follow.append(who(f.contact) + [f.day.text, f.text, f.repeats?.words ?? "", f.done?.text ?? ""]) }
        d.deals.forEach { w in work.append(who(w.contact) + [w.title, d.step(w.step)?.name ?? "", w.value.map { style.numbers.field($0, digits: Currency(w.currency).digits) } ?? "", w.currency, w.expected?.text ?? "", w.since.text, w.closed?.text ?? "", w.note]) }
        let steps = [["Step", "Kind"]] + d.steps.map { [$0.name, $0.kind.rawValue] }
        return [("Customers", customers(all, book)), ("Details", details), ("Links", links), ("History", history), ("Follow-ups", follow), ("Work", work), ("Steps", steps)].map { ($0.0 + ".csv", file($0.1, style)) }
    }
}

/// Everything about one person, to be handed over.
public struct Dossier: Codable, Sendable {
    public struct Tie: Codable, Sendable { var name: String, role: String }
    var madeOn: Day, contact: Contact, linkedWith: [Tie], history: [Entry], followUps: [FollowUp], work: [Deal], steps: [Step]
    public init(_ id: ID, _ d: Document, _ book: Book, today: Day) throws {
        guard let c = d.contacts[id: id] else { throw Refusal("This customer is not there any more.") }
        (madeOn, contact, history, followUps, work, steps) = (today, c, book.entries(id), book.followUps(id), book.deals(id), d.steps)
        linkedWith = book.links(id).map { Tie(name: d.name($0.other(id)), role: $0.role) }
    }
    /// One ZIP file. Gives back the names of files that were gone.
    public func write(sheet: Data, card: Data, files: (String) -> Data?, to u: URL) throws -> [String] {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes, .prettyPrinted]
        var gone: [String] = []
        try Archive.pack(to: u) { add in
            try add("About.pdf", sheet)
            try add("data.json", e.encode(self))
            try add("Card.vcf", card)
            var used: Set<String> = []
            for a in contact.files + (contact.picture.map { [Attachment(name: "Picture.jpg", file: $0.file, bytes: $0.bytes)] } ?? []) {
                let full = Attachments.fileName(a.name, 150) as NSString, ending = full.pathExtension
                var name = full as String, n = 2
                while !used.insert(name.lowercased()).inserted { name = "\(full.deletingPathExtension) \(n)" + (ending.isEmpty ? "" : "." + ending); n += 1 }
                try autoreleasepool { if let d = files(a.file) { try add("Files/" + name, d) } else { gone.append(a.name) } }
            }
        }
        return gone
    }
}
