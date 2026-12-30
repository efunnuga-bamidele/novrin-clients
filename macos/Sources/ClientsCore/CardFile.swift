import Foundation

/// Reads vCard 2.1, 3.0 and 4.0, also when it is written oddly.
public struct CardFile: Sendable {
    /// One line: `item1.TEL;TYPE=CELL:+49…`
    struct Line { var group: String, name: String, parameters: [(name: String, value: String)], value: [UInt8] }
    public private(set) var cards: [Incoming.Draft] = []
    public private(set) var letters = Letters.utf8
    /// What the app has no place for, and how often it was there.
    public private(set) var left: [(name: String, count: Int)] = []
    /// Cards that begin but cannot be used, with their line and the reason.
    public private(set) var unread: [(line: Int, why: String)] = []
    /// Pictures that were not taken.
    public private(set) var noPicture = 0

    public init(_ data: Data, letters asked: Letters? = nil, today: Day, halt: Halt = Halt()) throws {
        guard data.count <= Limits.cards else { throw Refusal("The file is larger than 100 MB.") }
        // UTF-8 and UTF-16 as a whole; in old files each line says its own letters
        let (bytes, first) = try Self.bytes(data, asked), all = Self.lines(bytes)
        // A long line may be cut in the middle of a letter, so only the joined lines say what the letters are
        let how = first == .utf16 || first == .utf8 || !all.allSatisfy { String(bytes: $0.text, encoding: .utf8) != nil } ? first : .utf8
        letters = how
        var counts: [String: Int] = [:], card: [Line] = [], start = 0, depth = 0, isIn = false, points = Limits.points, line = 1
        for l in all {
            defer { line += l.count }
            guard let x = Self.parse(l.text) else { continue }
            if x.name == "BEGIN", Self.ascii(x.value).uppercased() == "VCARD" {
                if isIn, depth == 0, card.isEmpty { continue }
                // A card inside a card (an assistant) is not taken; one that begins without the end of the last is the next
                if isIn, card.last?.name == "AGENT" { depth += 1; continue }
                if isIn { try finish(card, start, how, today, &points, &counts, "It has no end, so it may not be complete.") }
                (card, start, isIn, depth) = ([], line, true, 0)
            } else if x.name == "END", Self.ascii(x.value).uppercased() == "VCARD" {
                if depth > 0 { depth -= 1; continue }
                if isIn { try finish(card, start, how, today, &points, &counts) }
                (card, isIn) = ([], false)
                try halt.check()
            } else if isIn, depth == 0 {
                if card.count < 2_000 { card.append(x) } else { counts["lines beyond 2,000 in one card", default: 0] += 1 }
            }
        }
        if isIn { try finish(card, start, how, today, &points, &counts, "The file ends in the middle of this card.") }
        guard !cards.isEmpty || !unread.isEmpty else { throw Refusal("There is no vCard in this file.") }
        left = counts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { ($0.key, $0.value) }
    }
    private mutating func finish(_ l: [Line], _ start: Int, _ how: Letters, _ today: Day, _ points: inout Int, _ counts: inout [String: Int], _ warning: String? = nil) throws {
        guard cards.count < Limits.contacts else { throw Refusal("The file has more than 100,000 cards.") }
        var d = Self.draft(l, start, how, today, &points, &counts, &noPicture)
        if d.contact.display.isEmpty { if unread.count < 1_000 { unread.append((start, "It has no name, e-mail or number.")) }; return }
        if let warning { d.warnings.append(warning) }
        cards.append(d)
    }

    // MARK: Lines

    private static func bytes(_ d: Data, _ asked: Letters?) throws(Refusal) -> ([UInt8], Letters) {
        let b = [UInt8](d.prefix(4))
        if b.starts(with: [0xFF, 0xFE]) || b.starts(with: [0xFE, 0xFF]) || (b.count == 4 && (b[0] == 0) != (b[1] == 0)) { let (t, how) = try Letters.read(d); return (Array(t.utf8), how) }
        let u = [UInt8](b.starts(with: [0xEF, 0xBB, 0xBF]) ? d.dropFirst(3) : d)
        guard !u.contains(0) else { throw Refusal("This is not a vCard file.") }
        return (u, String(bytes: u, encoding: .utf8) != nil ? .utf8 : asked.flatMap { Letters.old.contains($0) ? $0 : nil } ?? .western)
    }
    /// Joined again where a long line goes on in the next: with a space in front, or with `=` at the end when it is quoted-printable. Also pictures without a space in front.
    private static func lines(_ u: [UInt8]) -> [(text: [UInt8], count: Int)] {
        var out: [(text: [UInt8], count: Int)] = [], n = 0, isQuoted = false
        while n < u.count {
            var e = n
            while e < u.count, u[e] != 10, u[e] != 13 { e += 1 }
            let part = u[n..<e]
            n = e + (e + 1 < u.count && u[e] == 13 && u[e + 1] == 10 ? 2 : 1)
            if isQuoted, !out.isEmpty {
                out[out.count - 1].text.removeLast()
                out[out.count - 1].text += part; out[out.count - 1].count += 1
                isQuoted = part.last == 61
            } else if let f = part.first, f == 32 || f == 9, !out.isEmpty { out[out.count - 1].text += part.dropFirst(); out[out.count - 1].count += 1 } else {
                out.append((Array(part), 1))
                isQuoted = part.last == 61 && isPrintable(part)
            }
        }
        return out
    }
    private static func isPrintable(_ l: ArraySlice<UInt8>) -> Bool {
        guard let c = l.firstIndex(of: 58) else { return false }
        return ascii(l[..<c].prefix(500)).uppercased().contains("QUOTED-PRINTABLE")
    }
    static func ascii(_ b: some Sequence<UInt8>) -> String { String(decoding: Array(b), as: UTF8.self).trimmingCharacters(in: .whitespaces) }
    static func parse(_ l: [UInt8]) -> Line? {
        // The colon that ends the head; one inside quotation marks does not
        var isQuoted = false, colon: Int?, cuts: [Int] = []
        for (n, b) in l.prefix(4_000).enumerated() { if b == 34 { isQuoted.toggle() } else if !isQuoted, b == 58 { colon = n; break } else if !isQuoted, b == 59 { cuts.append(n) } }
        guard let colon else { return nil }
        let ends = cuts + [colon], first = ascii(l[..<ends[0]])
        let dot = first.lastIndex(of: "."), name = (dot.map { String(first[first.index(after: $0)...]) } ?? first).uppercased()
        guard !name.isEmpty, name.utf8.count <= 60, name.utf8.allSatisfy({ (65...90).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
        var p: [(name: String, value: String)] = []
        for (a, z) in zip(ends, ends.dropFirst()).prefix(50) {
            let t = ascii(l[(a + 1)..<z])
            if let e = t.firstIndex(of: "=") { p.append((t[..<e].uppercased(), t[t.index(after: e)...].replacingOccurrences(of: "\"", with: ""))) } else { p.append(("TYPE", t)) }
        }
        return Line(group: dot.map { first[..<$0].lowercased() } ?? "", name: name, parameters: p, value: Array(l[(colon + 1)...]))
    }

    // MARK: One value

    private static func text(_ l: Line, _ how: Letters) -> String {
        var b = l.value
        let coding = l.parameters.filter { $0.name == "ENCODING" || $0.name == "TYPE" }.map { $0.value.uppercased() }
        if coding.contains("QUOTED-PRINTABLE") { b = printable(b) } else if l.name != "PHOTO", coding.contains("BASE64") || coding.contains("B"), let d = Data(base64Encoded: Data(b), options: .ignoreUnknownCharacters) { b = [UInt8](d) }
        if let c = l.parameters.first(where: { $0.name == "CHARSET" })?.value, let s = Letters.named(c, b) { return s }
        if let s = String(bytes: b, encoding: .utf8) { return s }
        return how.text(Data(b)) ?? String(decoding: b, as: UTF8.self)
    }
    static func printable(_ b: [UInt8]) -> [UInt8] {
        func hex(_ x: UInt8) -> UInt8? { switch x { case 48...57: x - 48; case 65...70: x - 55; case 97...102: x - 87; default: nil } }
        var out: [UInt8] = [], n = 0
        out.reserveCapacity(b.count)
        while n < b.count {
            if b[n] == 61, n + 2 < b.count, let h = hex(b[n + 1]), let l = hex(b[n + 2]) { out.append(h << 4 | l); n += 3 } else { out.append(b[n]); n += 1 }
        }
        return out
    }
    /// Cut at the sign, but not where a backslash stands before it; then without the backslashes, unless they are still needed.
    static func pieces(_ s: String, at sign: UInt8?, raw: Bool = false) -> [String] {
        var out: [[UInt8]] = [[]], isAfter = false
        for b in s.utf8 {
            if isAfter {
                if raw { out[out.count - 1] += [92, b] } else if b == 110 || b == 78 { out[out.count - 1].append(10) } else if [92, 44, 59, 58].contains(b) { out[out.count - 1].append(b) } else { out[out.count - 1] += [92, b] }
                isAfter = false
            } else if b == 92 { isAfter = true } else if b == sign, out.count < 1_000 { out.append([]) } else { out[out.count - 1].append(b) }
        }
        if isAfter { out[out.count - 1].append(92) }
        return out.map { String(decoding: $0, as: UTF8.self) }
    }
    /// `19800229`, `1980-02-29`, `--0229`, `--02-29`, `1980-02-29T00:00:00Z`. A year that is only a placeholder is left out.
    static func day(_ s: String, without: Int? = nil) -> (year: Int?, month: Int, day: Int)? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let e = t.firstIndex(where: { $0 == "T" || $0 == " " }) { t = String(t[..<e]) }
        let isYearless = t.hasPrefix("--")
        let p = t.split(separator: "-").map(String.init)
        var y: Int?, m: Int?, d: Int?
        if isYearless { if p.count == 2 { (m, d) = (Day.digits(p[0]), Day.digits(p[1])) } else if p.count == 1, p[0].count == 4 { (m, d) = (Day.digits(p[0].prefix(2)), Day.digits(p[0].suffix(2))) } } else if p.count == 3, p[0].count == 4 { (y, m, d) = (Day.digits(p[0]), Day.digits(p[1]), Day.digits(p[2])) } else if p.count == 1, p[0].count == 8 { (y, m, d) = (Day.digits(p[0].prefix(4)), Day.digits(p[0].dropFirst(4).prefix(2)), Day.digits(p[0].suffix(2))) }
        if let x = y, x == without || x <= 1604 { y = nil }
        guard let m, let d, isYearless || y != nil || p[0].count >= 4, Yearly("x", month: m, day: d, year: y).isRight else { return nil }
        return (y, m, d)
    }

    // MARK: One card

    private static func label(_ l: Line, _ labels: [String: String]) -> String {
        if !l.group.isEmpty, let x = labels[l.group] { return x }
        var all: [String] = []
        for p in l.parameters where p.name == "TYPE" { for t in p.value.split(separator: ",") { all.append(t.trimmingCharacters(in: .whitespaces).uppercased()) } }
        let known = ["CELL": "Mobile", "MOBILE": "Mobile", "HOME": "Home", "WORK": "Work", "FAX": "Fax", "PAGER": "Pager", "MAIN": "Main", "IPHONE": "Mobile", "OTHER": "Other"]
        var out: [String] = []
        for t in all { if let k = known[t], !out.contains(k) { out.append(k) } }
        return out.sorted { ($0 == "Fax" ? 1 : 0, $0) < ($1 == "Fax" ? 1 : 0, $1) }.joined(separator: " ")
    }
    private static func draft(_ lines: [Line], _ start: Int, _ how: Letters, _ today: Day, _ points: inout Int, _ counts: inout [String: Int], _ noPicture: inout Int) -> Incoming.Draft {
        var labels: [String: String] = [:], full = "", names: [String] = [], isCompany = false, org: [String] = [], role = "", job = ""
        for l in lines where l.name == "X-ABLABEL" && !l.group.isEmpty { labels[l.group] = Words.clean(pieces(text(l, how), at: nil).joined().replacingOccurrences(of: "_$!<", with: "").replacingOccurrences(of: ">!$_", with: "")) }
        var d = Incoming.Draft(Contact(.person, since: today), line: start)
        for l in lines {
            func all(_ sign: UInt8? = nil) -> [String] { pieces(text(l, how), at: sign) }
            func one() -> String { all().joined() }
            func field(_ n: String) { let t = one(); if !t.isEmpty { d.contact.fields.append(Field(d.line(n), d.line(t, 1_000))) } }
            switch l.name {
            case "FN": if full.isEmpty { full = one() } else { field("Also called") }
            case "N": if names.isEmpty { names = pieces(text(l, how), at: 59, raw: true) }
            case "ORG": if org.isEmpty { org = all(59).filter { !$0.isEmpty } } else { field("Company") }
            case "TITLE": if job.isEmpty { job = one() } else { field("Title") }
            case "ROLE": if role.isEmpty { role = one() } else { field("Role") }
            case "KIND", "X-ADDRESSBOOKSERVER-KIND": let k = one().lowercased(); if k == "org" { isCompany = true } else if k != "individual" { counts["KIND " + String(k.prefix(20)), default: 0] += 1 }
            case "X-ABSHOWAS": if one().uppercased() == "COMPANY" { isCompany = true }
            case "TEL": var t = one(); if t.lowercased().hasPrefix("tel:") { t = String(t.dropFirst(4)).replacingOccurrences(of: ";ext=", with: " ext ") }; d.add(\.phones, label(l, labels), t)
            case "EMAIL": var t = one(); if t.lowercased().hasPrefix("mailto:") { t = String(t.dropFirst(7)) }; d.add(\.emails, label(l, labels), t)
            case "URL": d.add(\.webs, label(l, labels), one())
            case "ADR":
                let p = all(59) + Array(repeating: "", count: 7)
                let a = Address(label: d.line(label(l, labels)), street: d.lines([p[0], p[1], p[2]].filter { !$0.isEmpty }.joined(separator: "\n"), 400), postcode: d.line(p[5]), city: d.line(p[3]), region: d.line(p[4]), country: d.line(p[6]))
                if !a.isEmpty { d.contact.addresses.append(a) }
            case "BDAY", "ANNIVERSARY", "X-ANNIVERSARY", "X-ABDATE":
                let without = l.parameters.first { $0.name == "X-APPLE-OMIT-YEAR" }.flatMap { Int($0.value) }, t = one()
                let name = l.name == "BDAY" ? Yearly.birthday : l.name == "X-ABDATE" ? (labels[l.group].flatMap { $0.isEmpty ? nil : $0 } ?? "Day") : "Anniversary"
                if let x = day(t, without: without) { d.contact.dates.append(Yearly(name, month: x.month, day: x.day, year: x.year)) } else if !t.isEmpty { d.contact.fields.append(Field(name, d.line(t, 1_000))); d.warnings.append("“\(Words.short(t, 40))” is not read as a day and became a field.") }
            case "NOTE": let t = d.lines(one()); if !t.isEmpty { d.contact.note = d.lines(d.contact.note.isEmpty ? t : d.contact.note + "\n\n" + t) }
            case "CATEGORIES": for t in all(44) { let x = Words.clean(t); if !x.isEmpty, !d.contact.tags.contains(where: { Words.fold($0) == Words.fold(x) }) { d.contact.tags.append(x) } }
            case "PHOTO", "LOGO":
                guard d.photo == nil else { noPicture += 1; continue }
                if let p = photo(l), let x = try? Attachments.picture(p, name: "Picture", points: &points) { d.photo = x.1 } else { noPicture += 1 }
            case "NICKNAME": field("Nickname")
            case "X-NOVRIN-SOURCE": d.contact.source = d.line(one())
            case "X-NOVRIN-FIELD": let p = all(59); if p.count >= 2, !p[0].isEmpty { d.contact.fields.append(Field(d.line(p[0]), d.line(p[1], 1_000))) }
            case "X-NOVRIN-DATE": let p = all(59); if p.count == 2, !p[0].isEmpty, let x = day(p[1]) { d.contact.dates.append(Yearly(d.line(p[0]), month: x.month, day: x.day, year: x.year)) }
            case "IMPP", "X-SOCIALPROFILE", "X-SKYPE", "X-JABBER", "X-ICQ", "X-AIM", "X-MSN", "X-YAHOO", "X-QQ", "X-TWITTER":
                let kind = l.parameters.first { $0.name == "X-SERVICE-TYPE" }?.value ?? l.parameters.first { $0.name == "TYPE" }?.value ?? l.name.replacingOccurrences(of: "X-", with: "").capitalized
                field(kind.isEmpty ? "Profile" : kind)
            case "X-ABRELATEDNAMES", "RELATED", "X-SPOUSE", "X-MANAGER", "X-ASSISTANT": field(labels[l.group].flatMap { $0.isEmpty ? nil : $0 } ?? l.name.replacingOccurrences(of: "X-", with: "").replacingOccurrences(of: "ABRELATEDNAMES", with: "RELATED").capitalized)
            case "GENDER", "LANG", "TZ", "GEO", "X-PHONETIC-FIRST-NAME", "X-PHONETIC-LAST-NAME", "MAILER": field(l.name.replacingOccurrences(of: "X-", with: "").replacingOccurrences(of: "-", with: " ").capitalized)
            // Only about the file itself
            case "VERSION", "PRODID", "REV", "UID", "X-ABLABEL", "X-ABADR", "X-ABUID", "SORT-STRING", "CLASS", "SOURCE", "NAME", "PROFILE", "X-ABORDER", "X-IMAGEHASH", "X-IMAGETYPE", "X-SHARED-PHOTO-DISPLAY-PREF", "CLIENTPIDMAP": break
            default: counts[l.name, default: 0] += 1
            }
        }
        func name(_ n: Int) -> String { names.count > n ? pieces(names[n], at: 44).filter { !$0.isEmpty }.joined(separator: " ") : "" }
        let last = d.line(name(0)), first = d.line([name(1), name(2)].filter { !$0.isEmpty }.joined(separator: " ")), company = d.line(org.first ?? "")
        // Many programs write companies as a card with nothing but the company
        if isCompany || last.isEmpty && first.isEmpty && !company.isEmpty && (full.isEmpty || Words.fold(full) == Words.fold(org.joined(separator: " ")) || Words.fold(full) == Words.fold(company)) {
            d.contact.kind = .company
            d.contact.name = company.isEmpty ? d.line(full.isEmpty ? [first, last].joined(separator: " ") : full) : company
            let person = [first, last].filter { !$0.isEmpty }.joined(separator: " ")
            if !person.isEmpty, Words.fold(person) != Words.fold(d.contact.name) { d.contact.fields.append(Field("Contact", person)) }
            if org.count > 1 { d.contact.fields.append(Field("Department", d.line(org.dropFirst().joined(separator: ", ")))) }
            for (n, t) in [("Title", job), ("Role", role)] where !t.isEmpty { d.contact.fields.append(Field(n, d.line(t, 1_000))) }
        } else {
            (d.contact.title, d.contact.first, d.contact.last) = (d.line(name(3)), first, last)
            if !name(4).isEmpty { d.contact.last = d.line([last, name(4)].filter { !$0.isEmpty }.joined(separator: " ")) }
            if d.contact.first.isEmpty, d.contact.last.isEmpty { Incoming.split(d.line(full), into: &d.contact) } else if !full.isEmpty, Words.fold(full).split(separator: " ").sorted() != Words.fold(d.contact.display).split(whereSeparator: { " ,".contains($0) }).sorted(), !Words.fold(d.contact.display).contains(Words.fold(full)) { d.contact.fields.append(Field("Also called", d.line(full))) }
            d.company = company
            d.role = d.line(job.isEmpty ? role : job)
            if !job.isEmpty, !role.isEmpty { d.contact.fields.append(Field("Role", d.line(role, 1_000))) }
            if org.count > 1 { d.contact.fields.append(Field("Department", d.line(org.dropFirst().joined(separator: ", ")))) }
            if d.company.isEmpty, !d.role.isEmpty { d.contact.fields.append(Field("Title", d.role)); d.role = "" }
        }
        d.finish()
        return d
    }
    private static func photo(_ l: Line) -> Data? {
        var b = l.value[...]
        let head = ascii(b.prefix(100)).lowercased()
        if head.hasPrefix("data:") { guard let c = b.firstIndex(of: 44) else { return nil }; b = b[(c + 1)...] } else if head.hasPrefix("http:") || head.hasPrefix("https:") || head.hasPrefix("file:") { return nil }
        return Data(base64Encoded: Data(b), options: .ignoreUnknownCharacters).flatMap { $0.isEmpty ? nil : $0 }
    }

    // MARK: Writing

    /// vCard 3.0. The private things are in it only when wanted: a card is often passed on.
    public static func write(_ all: [Contact], _ d: Document, book: Book, isFull: Bool, picture: (String) -> Data?) -> Data {
        var out = Data()
        func put(_ s: String) {
            // At most 75 bytes in a line, and no letter is cut
            var line = Data(), first = true
            for c in s.unicodeScalars {
                let b = Data(String(c).utf8)
                if line.count + b.count > (first ? 75 : 74) { out += (first ? Data() : Data([32])) + line + Data([13, 10]); line = Data(); first = false }
                line += b
            }
            out += (first ? Data() : Data([32])) + line + Data([13, 10])
        }
        func e(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: ";", with: "\\;").replacingOccurrences(of: ",", with: "\\,") }
        let types = ["Mobile": "CELL", "Home": "HOME", "Work": "WORK", "Fax": "FAX", "Main": "MAIN"]
        for c in all {
            var n = 0
            func reach(_ name: String, _ label: String, _ value: String) {
                if label.isEmpty { put("\(name):\(value)"); return }
                if let t = types[label] { put("\(name);TYPE=\(t):\(value)"); return }
                n += 1
                put("item\(n).\(name):\(value)"); put("item\(n).X-ABLabel:\(e(label))")
            }
            func date(_ y: Yearly) -> String { (y.year.map { Day.pad($0, 4) + "-" } ?? "--") + Day.pad(y.month, 2) + "-" + Day.pad(y.day, 2) }
            put("BEGIN:VCARD"); put("VERSION:3.0")
            put("FN:" + e(c.display))
            if c.kind == .company { put("N:;;;;"); put("ORG:" + e(c.name)); put("X-ABShowAs:COMPANY") } else {
                put("N:\(e(c.last));\(e(c.first));;\(e(c.title));")
                if let k = book.company(c.id) { put("ORG:" + e(k.name)); if !k.role.isEmpty { put("TITLE:" + e(k.role)) } }
            }
            for x in c.phones { reach("TEL", x.label, e(x.text)) }
            for x in c.emails { reach("EMAIL", x.label, e(x.text)) }
            for x in c.webs { reach("URL", x.label, e(x.text)) }
            for a in c.addresses { reach("ADR", a.label, ";;" + [a.street, a.city, a.region, a.postcode, a.country].map(e).joined(separator: ";")) }
            var hasBirthday = false
            for y in c.dates { if y.label == Yearly.birthday, !hasBirthday { put("BDAY:" + date(y)); hasBirthday = true } else { put("X-NOVRIN-DATE:\(e(y.label));\(date(y))") } }
            if isFull {
                if !c.note.isEmpty { put("NOTE:" + e(c.note)) }
                if !c.tags.isEmpty { put("CATEGORIES:" + c.tags.map(e).joined(separator: ",")) }
                for f in c.fields { put("X-NOVRIN-FIELD:\(e(f.name));\(e(f.text))") }
                if !c.source.isEmpty { put("X-NOVRIN-SOURCE:" + e(c.source)) }
            }
            if let p = c.picture.flatMap({ picture($0.file) }) { put("PHOTO;ENCODING=b;TYPE=JPEG:" + p.base64EncodedString()) }
            put("END:VCARD")
        }
        return out
    }
}
