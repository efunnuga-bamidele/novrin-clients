import Foundation

/// Customers on their way in from a file. Nothing is added before the user has seen them.
public struct Incoming: Sendable {
    /// One line or card.
    public struct Draft: Identifiable, Sendable, Equatable {
        public var contact: Contact, company = "", role = "", photo: Data?, line: Int, warnings: [String] = []
        var isCut = false, isMany = false
        /// What is there already, so that nothing is compared with everything before it.
        private var seen: Set<String> = []
        public static func == (a: Draft, b: Draft) -> Bool { a.contact == b.contact && a.company == b.company && a.role == b.role && a.photo == b.photo && a.line == b.line && a.warnings == b.warnings }
        public var id: Int { line }
        init(_ c: Contact, line: Int) { (contact, self.line) = (c, line) }
        /// One line of text; when it is too long it is shortened, and that is said.
        mutating func line(_ s: String, _ most: Int = Limits.text) -> String { if !Words.fits(s.trimmingCharacters(in: .whitespacesAndNewlines), most) { isCut = true }; return Words.clean(s, most: most) }
        mutating func lines(_ s: String, _ most: Int = Limits.note) -> String { if !Words.fits(s.trimmingCharacters(in: .whitespacesAndNewlines), most) { isCut = true }; return Words.lines(s, most: most) }
        mutating func add(_ to: WritableKeyPath<Contact, [Reach]>, _ label: String, _ s: String) {
            // The work ends here too, not only the list: one cell may hold millions
            guard contact[keyPath: to].count < Limits.many else { isMany = true; return }
            let t = line(s)
            if !t.isEmpty, seen.insert("\(to.hashValue) \(label)\n\(t)").inserted { contact[keyPath: to].append(Reach(line(label), t)) }
        }
        mutating func tag(_ s: String) {
            guard contact.tags.count < Limits.many else { isMany = true; return }
            let t = line(s)
            if !t.isEmpty, seen.insert("tag " + Words.fold(t)).inserted { contact.tags.append(t) }
        }
        /// The parts of a cell that are looked at.
        mutating func parts(_ s: String, _ isEnd: (Character) -> Bool) -> [Substring] {
            let p = s.split(maxSplits: 1_000, whereSeparator: isEnd)
            if p.count > 1_000 { isMany = true }
            return Array(p.prefix(1_000))
        }
        /// A company has no title; it is not lost.
        mutating func keepTitle() { if !contact.title.isEmpty { contact.fields.insert(Field("Form of address", contact.title), at: 0); contact.title = "" } }
        /// Not more of anything than there may be; and somebody without a name gets one from the e-mail or number.
        mutating func finish() {
            // “Firma” or “Mr” alone is no name
            if contact.first.isEmpty, contact.last.isEmpty, contact.kind == .person {
                if !company.isEmpty { (contact.kind, contact.name, company) = (.company, company, ""); keepTitle(); if !role.isEmpty { contact.fields.insert(Field("Title", role), at: 0); role = "" } } else { contact.last = contact.emails.first?.text ?? contact.phones.first?.text ?? "" }
            }
            func least<T>(_ a: inout [T]) { if a.count > Limits.many { a.removeLast(a.count - Limits.many); isMany = true } }
            least(&contact.phones); least(&contact.emails); least(&contact.webs); least(&contact.addresses); least(&contact.dates); least(&contact.fields); least(&contact.tags)
            contact.fields.removeAll { $0.text.isEmpty || $0.name.isEmpty }
            if isCut { warnings.append("A text was too long and was shortened.") }
            if isMany { warnings.append("There were more than \(Limits.many) of something; the rest is left out.") }
        }
    }
    public enum Choice: String, CaseIterable, Sendable { case add, join, leave }
    public struct Match: Equatable, Sendable { /// Surely the same: name, and e-mail or number.
        public var same: ID?, why = "" }

    /// `Anna Maria Berg`, `Berg, Anna Maria`.
    static func split(_ s: String, into c: inout Contact) {
        let p = s.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        if p.count == 2, !p[0].isEmpty, !p[1].isEmpty { (c.last, c.first) = (p[0], p[1]); return }
        var w = s.split(separator: " ").map(String.init), title: [String] = []
        while w.count > 1, ["DR", "DR.", "PROF", "PROF.", "MR", "MR.", "MRS", "MRS.", "MS", "MS.", "HERR", "FRAU", "ING.", "DIPL.-ING."].contains(Words.fold(w[0])) { title.append(w.removeFirst()) }
        // `von`, `de la` belong to the family name
        let small = ["VON", "VAN", "DE", "DER", "DEN", "DA", "DI", "DO", "DOS", "LA", "LE", "TER", "TEN", "ZU", "BIN", "AL", "EL"]
        var at = max(0, w.count - 1)
        while at > 1, small.contains(Words.fold(w[at - 1])) { at -= 1 }
        (c.title, c.first, c.last) = (title.joined(separator: " "), w[..<at].joined(separator: " "), w[at...].joined(separator: " "))
    }

    // MARK: Who is there already

    /// Quick over many, also when they all have one name.
    public static func match(_ all: [Draft], _ d: Document, halt: Halt = Halt()) throws(Refusal) -> [Match] {
        struct Key: Hashable { var isPerson: Bool, name: String, more = "" }
        var there: Set<Key> = [], mails: [String: ID] = [:], byMail: [Key: [ID]] = [:], byNumber: [Key: [(id: ID, digits: String)]] = [:]
        func number(_ s: String) -> (more: String, digits: String)? { Doubles.number(s).map { ($0.digits.suffix(7) + "x" + $0.tail, $0.digits) } }
        d.contacts.forEach { c in
            var k = Key(isPerson: c.kind == .person, name: Doubles.name(c))
            there.insert(k)
            for m in c.emails { let t = m.text.lowercased(); k.more = t; byMail[k, default: []].append(c.id); if mails[t] == nil { mails[t] = c.id } }
            for p in c.phones { if let n = number(p.text) { k.more = n.more; byNumber[k, default: []].append((c.id, n.digits)) } }
        }
        var out: [Match] = []
        out.reserveCapacity(all.count)
        for (n, x) in all.enumerated() {
            if n % 1_000 == 0 { try halt.check() }
            out.append(one(x.contact))
        }
        return out
        func one(_ c: Contact) -> Match {
            let k = Key(isPerson: c.kind == .person, name: Doubles.name(c)), some = !k.name.isEmpty && there.contains(k)
            var found: Set<ID> = []
            if some {
                for m in c.emails { found.formUnion((byMail[Key(isPerson: k.isPerson, name: k.name, more: m.text.lowercased())] ?? []).prefix(3)) }
                for p in c.phones { if let n = number(p.text) { for y in (byNumber[Key(isPerson: k.isPerson, name: k.name, more: n.more)] ?? []).prefix(200) where Doubles.isSame(y.digits, n.digits) { found.insert(y.id) } } }
            }
            let same = found.sorted()
            if same.count == 1 { return Match(same: same[0], why: "There already, with the same name and \(c.emails.contains { a in d.contacts[id: same[0]]!.emails.contains { $0.text.lowercased() == a.text.lowercased() } } ? "e-mail" : "number")") }
            if same.count > 1 { return Match(why: "\(same.count) with this name and e-mail or number are there already") }
            if some { return Match(why: "Somebody with this name is there already") }
            if let m = c.emails.lazy.compactMap({ mails[$0.text.lowercased()] }).first { return Match(why: "\(d.name(m)) has the same e-mail") }
            return Match()
        }
    }
    public struct Result: Equatable, Sendable { public var added = 0, joined = 0, same = 0, left = 0, companies = 0, notes: [String] = [] }
}
extension Editor {
    /// All in one step. `photos` are already on the disk, under these names. `joins`: into whom.
    @discardableResult public mutating func take(_ all: [(draft: Incoming.Draft, choice: Incoming.Choice, into: ID?)], photos: [Int: Attachment] = [:], tag: String = "") throws -> Incoming.Result {
        var out = Incoming.Result()
        try change("Read from a File") { d in
            var companies: [String: [ID]] = [:]
            d.contacts.forEach { if $0.kind == .company { companies[Words.fold($0.name), default: []].append($0.id) } }
            // Companies of the file first, so that people find them wherever they stand
            var ids: [ID] = [], full = 0, doubtful: [String] = []
            for x in all {
                guard x.choice != .leave else { out.left += 1; ids.append(0); continue }
                var c = x.draft.contact
                c.picture = photos[x.draft.line] ?? c.picture
                if !tag.isEmpty, !c.tags.contains(where: { Words.fold($0) == Words.fold(tag) }) { if c.tags.count < Limits.many { c.tags.append(tag) } else { full += 1 } }
                if x.choice == .join, let id = x.into, let old = d.contacts[id: id] {
                    // Its own number and key end here: nobody ever saw them
                    var r: Contact
                    do { let m = try Merge(old, c); r = m.result; if !m.warnings.isEmpty { doubtful.append(old.display) } } catch { throw Refusal("Line \(x.draft.line): \(error.localizedDescription)") }
                    r.former = old.former
                    d.contacts.put(r)
                    if r == old { out.same += 1 } else { out.joined += 1 }
                    ids.append(id)
                } else {
                    c.id = d.number()
                    c.key = Contact.newKey()
                    d.contacts.put(c)
                    if c.kind == .company { companies[Words.fold(c.name), default: []].append(c.id) }
                    out.added += 1; ids.append(c.id)
                }
            }
            struct Tie: Hashable { var from: ID, to: ID, role: String }
            var ties: Set<Tie> = [], unclear = 0
            d.links.forEach { ties.insert(Tie(from: $0.from, to: $0.to, role: Words.fold($0.role))) }
            for (x, id) in zip(all, ids) where id != 0 && !x.draft.company.isEmpty {
                let key = Words.fold(x.draft.company)
                if companies[key] == nil {
                    var c = Contact(.company, name: x.draft.company, since: x.draft.contact.since)
                    c.id = d.number()
                    if !tag.isEmpty { c.tags = [tag] }
                    d.contacts.put(c)
                    companies[key] = [c.id]; out.companies += 1
                }
                if let c = companies[key], c.count == 1, c[0] != id {
                    let t = Tie(from: id, to: c[0], role: key == "" ? "" : Words.fold(x.draft.role))
                    if ties.insert(t).inserted { d.links.put(Link(id: d.number(), from: id, to: c[0], role: x.draft.role)) }
                } else if var y = d.contacts[id: id] {
                    unclear += 1
                    let f = Field("Company", [x.draft.company, x.draft.role].filter { !$0.isEmpty }.joined(separator: ", "))
                    if !y.fields.contains(f) { if y.fields.count < Limits.many { y.fields.append(f) } else { full += 1 } }
                    d.contacts.put(y)
                }
            }
            if !doubtful.isEmpty { out.notes.append("Look at \(doubtful.prefix(5).joined(separator: ", "))\(doubtful.count > 5 ? " and \(doubtful.count - 5) more" : ""): the name or birthday in the file is another one. Both are kept.") }
            if full > 0 { out.notes.append("\(full) \(full == 1 ? "customer has" : "customers have") \(Limits.many) tags or fields already, so the tag for all, or the name of the company, was not added there.") }
            if unclear > 0 { out.notes.append("For \(unclear) \(unclear == 1 ? "person" : "people") there is more than one company with the name in the file. The name became a field; link them by hand.") }
        }
        return out
    }
}

/// A table of customers from another program. The user says what each column is.
public struct Sheet: Sendable {
    public enum What: String, CaseIterable, Sendable {
        case leave, full, title, first, last, company, role, name, email, phone, mobile, fax, web, street, postcode, city, region, country, birthday, tags, note, source, added, kind, field
        public var title: String {
            switch self {
            case .leave: "Leave out"; case .full: "Whole name"; case .title: "Title (Dr)"; case .first: "First name"; case .last: "Family name"; case .company: "Company of the person"; case .role: "Role in the company"; case .name: "Name of a company"
            case .email: "E-mail"; case .phone: "Telephone"; case .mobile: "Mobile"; case .fax: "Fax"; case .web: "Web address"; case .street: "Street"; case .postcode: "Postcode"; case .city: "City"; case .region: "Region"; case .country: "Country"
            case .birthday: "Birthday"; case .tags: "Tags"; case .note: "Note"; case .source: "How they came"; case .added: "Added on"; case .kind: "Person or company"; case .field: "Own field"
            }
        }
    }
    private let table: CSV
    public var letters: Letters { table.letters }
    public var separator: String { table.separator }
    public var isOpen: Bool { table.isOpen }
    /// The first line has names, not a customer.
    public var hasHead: Bool
    public var columns: [What]
    /// Nil: worked out from the file, or asked.
    public var order: DayOrder?
    public private(set) var needsOrder = false
    private let today: Day

    public init(_ data: Data, letters: Letters? = nil, separator: String? = nil, today: Day) throws {
        guard data.count <= Limits.bytes else { throw Refusal("The file is larger than 20 MB.") }
        table = try CSV(data, letters: letters, separator: separator)
        guard !table.rows.isEmpty else { throw Refusal("The file is empty.") }
        self.today = today
        let first = table.rows[0].cells, guess = first.map(Self.guess)
        let isHead = guess.contains { $0 != nil }
        hasHead = isHead
        columns = (0..<table.columns).map { n in isHead ? (n < guess.count ? guess[n] ?? (first[n].isEmpty ? .leave : .field) : .leave) : .leave }
        if !hasHead {
            // At least what cannot be anything else
            for n in columns.indices { let some = table.rows.prefix(50).compactMap { n < $0.cells.count && !$0.cells[n].isEmpty ? $0.cells[n] : nil }; if !some.isEmpty, some.allSatisfy(Outside.isEmail) { columns[n] = .email } }
        }
        // Without a column for people, the name is that of a company
        if columns.contains(.company), !columns.contains(where: { [.full, .first, .last].contains($0) }) { for n in columns.indices where columns[n] == .company { columns[n] = .name } }
        look()
    }
    public func head(_ n: Int) -> String { hasHead && n < table.rows[0].cells.count ? table.rows[0].cells[n] : "" }
    public func example(_ n: Int) -> String { table.rows.dropFirst(hasHead ? 1 : 0).lazy.compactMap { n < $0.cells.count && !$0.cells[n].isEmpty ? $0.cells[n] : nil }.first ?? "" }
    public var count: Int { table.rows.count - (hasHead ? 1 : 0) }

    private static let words: [What: String] = [
        .full: "NAME|FULL NAME|CUSTOMER|CUSTOMER NAME|CLIENT|CLIENT NAME|CONTACT|CONTACT NAME|DISPLAY NAME|KUNDE|KUNDENNAME|NOM COMPLET|NOMBRE COMPLETO|VOLLSTANDIGER NAME|FILE AS",
        .title: "TITLE PREFIX|PREFIX|NAME PREFIX|HONORIFIC|SALUTATION|ANREDE|TITEL|CIVILITE|TRATAMIENTO", .first: "FIRST NAME|FIRSTNAME|FIRST|GIVEN NAME|FORENAME|VORNAME|PRENOM|NOMBRE|NOME|VOORNAAM", .last: "LAST NAME|LASTNAME|LAST|FAMILY NAME|SURNAME|NACHNAME|FAMILIENNAME|NOM|NOM DE FAMILLE|APELLIDO|APELLIDOS|COGNOME|ACHTERNAAM",
        .company: "COMPANY|COMPANY NAME|ORGANIZATION|ORGANISATION|ORGANIZATION NAME|ORGANIZATION 1 - NAME|FIRMA|FIRMENNAME|UNTERNEHMEN|SOCIETE|ENTREPRISE|EMPRESA|AZIENDA|BEDRIJF|EMPLOYER|ACCOUNT|ACCOUNT NAME", .role: "ROLE|JOB TITLE|TITLE|POSITION|JOB|ORGANIZATION TITLE|ORGANIZATION 1 - TITLE|BERUF|FUNKTION|FONCTION|CARGO|PUESTO", .name: "NAME OF THE COMPANY",
        .email: "EMAIL|E-MAIL|E MAIL|MAIL|EMAIL ADDRESS|E-MAIL ADDRESS|E-MAIL-ADRESSE|CORREO|CORREO ELECTRONICO|COURRIEL", .phone: "PHONE|PHONE NUMBER|TELEPHONE|TEL|TEL.|TELEFON|TELEFONNUMMER|TELEFONO|TELEFONE|HOME PHONE|BUSINESS PHONE|WORK PHONE|PRIMARY PHONE|FESTNETZ|TELEFOON", .mobile: "MOBILE|MOBILE PHONE|CELL|CELL PHONE|CELLPHONE|HANDY|MOBIL|MOBILTELEFON|MOVIL|CELULAR|PORTABLE", .fax: "FAX|TELEFAX|FAX NUMBER|BUSINESS FAX",
        .web: "WEB|WEBSITE|WEB ADDRESS|WEB PAGE|URL|HOMEPAGE|INTERNET|SITE", .street: "STREET|STREET ADDRESS|ADDRESS|ADDRESS 1|ADDRESS LINE 1|STRASSE|ANSCHRIFT|ADRESSE|RUE|CALLE|DIRECCION|INDIRIZZO|VIA|HOME STREET|BUSINESS STREET|ADDRESS 1 - STREET", .postcode: "POSTCODE|POSTAL CODE|ZIP|ZIP CODE|ZIPCODE|PLZ|POSTLEITZAHL|CODE POSTAL|CODIGO POSTAL|CAP|HOME POSTAL CODE|BUSINESS POSTAL CODE|ADDRESS 1 - POSTAL CODE", .city: "CITY|TOWN|ORT|STADT|WOHNORT|VILLE|CIUDAD|CITTA|CIDADE|PLAATS|HOME CITY|BUSINESS CITY|ADDRESS 1 - CITY",
        .region: "REGION|STATE|PROVINCE|COUNTY|BUNDESLAND|PROVINCIA|HOME STATE|BUSINESS STATE|ADDRESS 1 - REGION", .country: "COUNTRY|LAND|PAYS|PAIS|PAESE|HOME COUNTRY|BUSINESS COUNTRY|HOME COUNTRY/REGION|BUSINESS COUNTRY/REGION|ADDRESS 1 - COUNTRY", .birthday: "BIRTHDAY|DATE OF BIRTH|BIRTH DATE|BIRTHDATE|DOB|GEBURTSTAG|GEBURTSDATUM|DATE DE NAISSANCE|FECHA DE NACIMIENTO|CUMPLEANOS|DATA DI NASCITA",
        .tags: "TAGS|TAG|CATEGORIES|CATEGORY|GROUP|GROUPS|LABELS|GRUPPE|KATEGORIE|SCHLAGWORTE", .note: "NOTE|NOTES|COMMENT|COMMENTS|REMARK|REMARKS|NOTIZ|NOTIZEN|BEMERKUNG|BEMERKUNGEN|REMARQUES|NOTAS", .source: "SOURCE|LEAD SOURCE|HOW THEY CAME|HERKUNFT|QUELLE", .added: "ADDED|ADDED ON|CREATED|CREATED AT|DATE ADDED|CUSTOMER SINCE|KUNDE SEIT", .kind: "PERSON OR COMPANY|KIND|TYPE",
    ]
    private static let known: [String: What] = { var k: [String: What] = [:]; for (w, all) in words { for x in all.split(separator: "|") { k[String(x)] = w } }; return k }()
    static func guess(_ s: String) -> What? {
        let f = Words.fold(s).replacingOccurrences(of: "_", with: " ")
        if let w = known[f] { return w }
        // `E-mail 2`, `Phone 3 - Value`, `E-mail 1 - Value`
        var p = f.replacingOccurrences(of: " - VALUE", with: "")
        while let c = p.last, c.isNumber || c == " " || c == ":" { p.removeLast() }
        return known[p].flatMap { [.email, .phone, .mobile, .fax, .web].contains($0) ? $0 : nil }
    }
    public mutating func look() {
        let days = columns.indices.filter { columns[$0] == .birthday || columns[$0] == .added }
        var cells: [[Day?]] = [[], [], []]
        for r in table.rows.dropFirst(hasHead ? 1 : 0) { for n in days where n < r.cells.count && !r.cells[n].isEmpty { let x = DayText.read(r.cells[n], today: today); for w in 0..<3 { cells[w].append(x[w]) } } }
        needsOrder = false
        guard order == nil || !DayOrder.allCases.contains(order!) else { return }
        switch Settled.look(cells) { case .any: settled = 0; case .one(let w): settled = w; case .ask: settled = nil; needsOrder = true }
    }
    private var settled: Int? = 0
    /// In which order the days were read.
    public var used: DayOrder? { order ?? settled.map { DayOrder.allCases[$0] } }

    public struct Reading: Sendable { public init() {}; public var drafts: [Incoming.Draft] = [], unread: [(line: Int, why: String)] = [] }
    public func read(halt: Halt = Halt()) throws -> Reading {
        var out = Reading()
        let way = used.flatMap { DayOrder.allCases.firstIndex(of: $0) }
        for (n, r) in table.rows.enumerated() where !(hasHead && n == 0) {
            if n % 1_000 == 0 { try halt.check() }
            var d = Incoming.Draft(Contact(.person, since: today), line: r.line), full = "", address = Address(), isCompany: Bool?, name = ""
            for (i, raw) in r.cells.enumerated() where !raw.isEmpty && i < columns.count {
                func add(_ a: String, _ b: String, _ sep: String) -> String { a.isEmpty ? b : a + sep + b }
                switch columns[i] {
                case .leave: break
                case .full: full = add(full, d.line(raw), " ")
                case .title: d.contact.title = d.line(add(d.contact.title, raw, " "))
                case .first: d.contact.first = d.line(add(d.contact.first, raw, " "))
                case .last: d.contact.last = d.line(add(d.contact.last, raw, " "))
                case .company: if d.company.isEmpty { d.company = d.line(raw) } else { d.contact.fields.append(Field("Company", d.line(raw))) }
                case .role: d.role = d.line(add(d.role, raw, ", "))
                case .name: name = add(name, d.line(raw), " ")
                case .email: for x in d.parts(raw, { ";,\n".contains($0) }) { d.add(\.emails, label(i), String(x)) }
                case .phone, .mobile, .fax: for x in d.parts(raw, { ";\n".contains($0) }) { d.add(\.phones, columns[i] == .mobile ? "Mobile" : columns[i] == .fax ? "Fax" : label(i), String(x)) }
                case .web: for x in d.parts(raw, \.isWhitespace) { d.add(\.webs, "", String(x)) }
                case .street: address.street = d.lines(add(address.street, raw, "\n"), 400)
                case .postcode: address.postcode = d.line(raw)
                case .city: address.city = d.line(raw)
                case .region: address.region = d.line(raw)
                case .country: address.country = d.line(raw)
                case .birthday:
                    if let w = way, let x = DayText.read(raw, today: today)[w] { d.contact.dates.append(Yearly(Yearly.birthday, x)) } else if let x = CardFile.day(raw) { d.contact.dates.append(Yearly(Yearly.birthday, month: x.month, day: x.day, year: x.year)) } else { d.contact.fields.append(Field(Yearly.birthday, d.line(raw, 1_000))); d.warnings.append("“\(Words.short(raw, 40))” is not read as a day and became a field.") }
                case .added: if let w = way, let x = DayText.read(raw, today: today)[w], x >= Limits.first { d.contact.since = x } else { d.contact.fields.append(Field("Added on", d.line(raw, 1_000))) }
                case .tags: for x in d.parts(raw, { ",;|\n".contains($0) }) { d.tag(String(x)) }
                case .note: d.contact.note = d.lines(add(d.contact.note, raw, "\n"))
                case .source: d.contact.source = d.line(add(d.contact.source, raw, ", "))
                case .kind: let f = Words.fold(raw); isCompany = ["COMPANY", "FIRMA", "ORGANIZATION", "ORGANISATION", "BUSINESS"].contains(f)
                case .field: d.contact.fields.append(Field(d.line(head(i).isEmpty ? "Column \(i + 1)" : head(i)), d.line(raw, 1_000)))
                }
            }
            if !address.isEmpty { d.contact.addresses.append(address) }
            if isCompany == true || !name.isEmpty && full.isEmpty && d.contact.first.isEmpty && d.contact.last.isEmpty {
                let all = [name, full, [d.contact.first, d.contact.last].filter { !$0.isEmpty }.joined(separator: " "), d.company].filter { !$0.isEmpty }
                (d.contact.kind, d.contact.name) = (.company, all.first ?? "")
                d.keepTitle()
                (d.contact.first, d.contact.last, d.company) = ("", "", "")
                for x in all.dropFirst() where Words.fold(x) != Words.fold(d.contact.name) { d.contact.fields.append(Field("Contact", d.line(x))) }
                if !d.role.isEmpty { d.contact.fields.append(Field("Title", d.role)); d.role = "" }
            } else {
                if !name.isEmpty { if d.company.isEmpty { d.company = name } else { d.contact.fields.append(Field("Company", d.line(name))) } }
                if !full.isEmpty { if d.contact.first.isEmpty, d.contact.last.isEmpty { let t = d.contact.title; Incoming.split(full, into: &d.contact); if !t.isEmpty { d.contact.title = t } } else if Words.fold(full).split(separator: " ").sorted() != Words.fold(d.contact.display).split(separator: " ").sorted() { d.contact.fields.append(Field("Also called", d.line(full))) } }
            }
            d.finish()
            if r.isTorn { d.warnings.append("The quotation marks in this line are not right. Look at it.") }
            if d.contact.display.isEmpty { if out.unread.count < 100_000 { out.unread.append((r.line, "It has no name, e-mail or number.")) } } else { out.drafts.append(d) }
        }
        return out
    }
    private func label(_ n: Int) -> String { let f = Words.fold(head(n)); return f.contains("WORK") || f.contains("BUSINESS") || f.contains("OFFICE") ? "Work" : f.contains("HOME") ? "Home" : f.contains("MOBILE") ? "Mobile" : "" }
}
