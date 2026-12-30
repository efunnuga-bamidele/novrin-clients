import Foundation
import Testing
@testable import ClientsCore

@Suite struct TableTests {
    func sheet(_ s: String, _ e: String.Encoding = .utf8) throws -> Sheet { try Sheet(s.data(using: e)!, today: today) }

    @Test func columnsAreGuessed() throws {
        let s = try sheet("Vorname;Nachname;Firma;E-Mail;Telefon;Handy;Straße;PLZ;Ort;Geburtstag;Bemerkung;Kundennummer\nJörg;Müller;Holz GmbH;j@x.example;030 1;0170 2;Weg 1;01234;Köln;31.12.1980;\"Zwei\nZeilen; ja\";K-1\n", .windowsCP1252)
        #expect(s.letters == .western && s.separator == ";" && s.hasHead)
        #expect(s.columns == [.first, .last, .company, .email, .phone, .mobile, .street, .postcode, .city, .birthday, .note, .field])
        let d = try s.read().drafts[0]
        #expect(d.contact.display == "Jörg Müller" && d.company == "Holz GmbH" && d.contact.phones == [Reach("", "030 1"), Reach("Mobile", "0170 2")] && d.contact.addresses == [Address(street: "Weg 1", postcode: "01234", city: "Köln")])
        #expect(d.contact.dates == [Yearly("Birthday", month: 12, day: 31, year: 1980)] && d.contact.note == "Zwei\nZeilen; ja" && d.contact.fields == [Field("Kundennummer", "K-1")] && d.line == 2)
    }
    @Test func aBirthdayThatCanBeTwoDaysIsAsked() throws {
        var s = try sheet("Name,Birthday\nA B,03/04/1980\nC D,05/06/1990\n")
        #expect(s.needsOrder && s.used == nil)
        #expect(try s.read().drafts.allSatisfy { $0.contact.dates.isEmpty && $0.warnings.count == 1 })
        s.order = .dayFirst; s.look()
        #expect(try s.read().drafts[0].contact.dates[0].month == 4)
        s.order = .monthFirst; s.look()
        #expect(try s.read().drafts[0].contact.dates[0].month == 3)
        s = try sheet("Name,Birthday\nA B,03/04/1980\nC D,25/06/1990\nE F,soon\nG H,--02-29\n")
        #expect(!s.needsOrder)
        let r = try s.read().drafts
        #expect(r[0].contact.dates[0].month == 4 && r[2].contact.dates.isEmpty && r[2].contact.fields == [Field("Birthday", "soon")] && r[3].contact.dates == [Yearly("Birthday", month: 2, day: 29)])
    }
    @Test func namesInOtherWays() throws {
        func n(_ s: String) -> [String] { var c = Contact(.person, since: today); Incoming.split(s, into: &c); return [c.title, c.first, c.last] }
        #expect(n("Anna Berg") == ["", "Anna", "Berg"] && n("Berg, Anna") == ["", "Anna", "Berg"] && n("Dr. Anna Maria von der Heide") == ["Dr.", "Anna Maria", "von der Heide"] && n("Cher") == ["", "", "Cher"] && n("") == ["", "", ""])
        // A column Company alone is the name of a company
        let s = try sheet("Company,Phone\nWood Ltd,1\n,2\n,\n")
        #expect(s.columns == [.name, .phone])
        let r = try s.read()
        #expect(r.drafts.map(\.contact.display) == ["Wood Ltd", "2"] && r.drafts[0].contact.kind == .company && r.unread.isEmpty)
        #expect(try sheet("Name,Company,Note\n,Wood Ltd,x\n,,y\n").read().unread.map(\.line) == [3])
    }
    @Test func aStrayMarkDoesNotSwallowTheRest() throws {
        let s = try sheet("Name,Note\nA B,\"open\nC D,x\nE F,y\n")
        #expect(s.isOpen)
        #expect(try s.read().drafts.map(\.contact.display) == ["A B", "C D", "E F"])
    }
    @Test func whatIsThereAlready() throws {
        var e = editor()
        let a = try e.put(person("Anna", "Berg", mail: "a@x.example", phone: "+49 30 5550101"))
        let s = try sheet("First name,Last name,E-mail,Phone,Note\nAnna,Berg,A@X.example,,from file\nBERG,Anna,,030 5550101,\nAnna,Berg,other@x.example,,\nZoe,Zahn,a@x.example,,\n").read()
        var m = try Incoming.match(s.drafts, e.document)
        #expect(m.map(\.same) == [a, a, nil, nil] && m[2].why.contains("name") && m[3].why.contains("Anna Berg"))
        // Two who fit: nobody is chosen
        try e.put(person("Anna", "Berg", mail: "a@x.example"))
        m = try Incoming.match(s.drafts, e.document)
        #expect(m[0].same == nil && m[0].why.contains("2 with"))
    }
    /// One cell can hold very many. The work ends with the limit, not only the list.
    @Test func manyInOneCellEnd() throws {
        let many = (0..<200_000).map { "x\($0)" }.joined(separator: ";"), clock = ContinuousClock(), start = clock.now
        let r = try Sheet(Data("Name,Phone,E-mail,Tags,Web\nAnna Berg,\"\(many)\",\"\(many)\",\"\(many)\",\"\(many.replacingOccurrences(of: ";", with: " "))\"\n".utf8), separator: ",", today: today).read()
        let c = try #require(r.drafts.first).contact
        #expect(c.phones.count == 100 && c.emails.count == 100 && c.tags.count == 100 && r.drafts[0].warnings.contains { $0.contains("more than 100") })
        // It was a minute for a tenth of it
        #expect(clock.now - start < .seconds(20))
    }
    /// A form of address alone is no name.
    @Test func aFormOfAddressIsNoName() throws {
        var s = try sheet("Anrede,First name,Last name,Company,Phone\nFirma,,,Müller GmbH,030 5550101\nHerr,,,,030 5550102\nFrau,Ada,Quill,,\n")
        s.columns[0] = .title
        let d = try s.read().drafts
        #expect(d[0].contact.kind == .company && d[0].contact.name == "Müller GmbH" && d[0].company.isEmpty && d[0].contact.fields.contains(Field("Form of address", "Firma")))
        #expect(d[1].contact.kind == .person && d[1].contact.last == "030 5550102" && d[2].contact.display.contains("Quill"))
        // Without a name nobody is taken for the same
        var e = editor(), a = person("", phone: "030 5550103"); a.title = "Herr"; try e.put(a)
        var b = a; b.title = "Frau"
        #expect(try Incoming.match([Incoming.Draft(b, line: 2)], e.document)[0].same == nil)
    }
    @Test func anotherBirthdayIsSaid() throws {
        var e = editor(), a = person("Ada", "Quill"); a.dates = [Yearly("Birthday", month: 3, day: 4)]
        let id = try e.put(a); a.dates = [Yearly("Birthday", month: 5, day: 6)]
        let r = try e.take([(Incoming.Draft(a, line: 2), .join, id)])
        #expect(r.joined == 1 && r.notes.contains { $0.contains("Ada Quill") } && e.document.contacts[id: id]?.dates.count == 2)
        let again = try e.take([(Incoming.Draft(a, line: 2), .join, id)])
        #expect(again.joined == 0 && again.same == 1)
    }
    /// One full customer does not stop the others.
    @Test func aFullCustomerDoesNotStopTheRest() throws {
        var e = editor()
        try e.put(firm("Twice")); try e.put(firm("TWICE"))
        var a = Incoming.Draft(person("Anna"), line: 2), b = Incoming.Draft(person("Ben"), line: 3)
        a.contact.tags = (0..<100).map { "t\($0)" }; a.contact.fields = (0..<100).map { Field("f\($0)", "x") }; (a.company, b.company) = ("Twice", "Twice")
        let r = try e.take([(a, .add, nil), (b, .add, nil)], tag: "new")
        #expect(r.added == 2 && r.notes.contains { $0.contains("100 tags or fields") })
        #expect(e.document.contacts.first { $0.first == "Ben" }?.tags == ["new"] && e.document.contacts.first { $0.first == "Anna" }?.tags.count == 100)
    }
    @Test func takenInOneStep() throws {
        var e = editor()
        var x = person("Anna", "Berg", mail: "a@x.example"); x.note = "Old"
        let a = try e.put(x), key = e.document.contacts[id: a]!.key, before = e.document
        let s = try sheet("First name,Last name,E-mail,Company,Role,Note\nAnna,Berg,a@x.example,Wood Ltd,Owner,New\nBen,Alt,,wood ltd,,\nCleo,Neu,,,,\nLast,One,,Twice,,\n").read()
        var twice = e; try twice.put(firm("Twice")); try twice.put(firm("TWICE")); e = twice
        let r = try e.take([(s.drafts[0], .join, a), (s.drafts[1], .add, nil), (s.drafts[2], .leave, nil), (s.drafts[3], .add, nil)], tag: "Import")
        #expect((r.added, r.joined, r.left, r.companies) == (2, 1, 1, 1) && r.notes.count == 1)
        let c = try #require(e.document.contacts[id: a]), wood = try #require(e.document.contacts.first { $0.name == "Wood Ltd" })
        #expect(c.note == "Old\n\nNew" && c.key == key && c.former.isEmpty && c.tags == ["Import"])
        #expect(e.document.links.map(\.to) == [wood.id, wood.id] && e.document.links[0].role == "Owner")
        #expect(e.document.contacts.first { $0.last == "One" }?.fields == [Field("Company", "Twice")])
        // Once more changes nothing but nothing is there twice either
        _ = try e.take([(s.drafts[0], .join, a)], tag: "Import")
        #expect(e.document.contacts[id: a]?.note == "Old\n\nNew" && e.document.links.count == 2)
        while e.undoTitle != "New Customer" { _ = e.undo() }
        #expect(e.document.contacts.count == before.contacts.count + 2)
    }
    @Test func formulasAreHarmlessAndComeBack() throws {
        for s in ["=1+1", "+49 30", "-5", "@x", "\t=1", "'=1", "''=1", "'plain", "＝1", " =1", "plain"] {
            let out = Export.safe(s)
            #expect(Export.unsafed(out) == s)
            if let c = out.first(where: { !$0.isWhitespace }) { #expect(!"=+-@＝＋－＠".contains(c), "\(s)") }
        }
        var e = editor(), c = person("=HYPERLINK(\"x\")", "Berg; \"B\"", mail: "+a@x.example", phone: "+49 30 5550101")
        (c.note, c.tags, c.source) = ("-1\n\n=2", ["A", "B"], "@home"); c.dates = [Yearly("Birthday", month: 2, day: 29)]; c.title = "Dr"
        c.phones.append(Reach("", "2")); c.webs = [Reach("", "https://x.example")]; c.addresses = [Address(street: "Weg 1\nHof", postcode: "01234", city: "Au", region: "R", country: "L")]
        let i = try e.put(c), k = try e.put(firm("Wood")); try e.put(Link(from: i, to: k, role: "Owner"))
        for numbers in [NumberStyle.commaPoint, .allCases.first { $0.point == "," }!] {
            var d = e.document; d.settings.style.numbers = numbers
            let all = Export.all(d, Book(d))
            #expect(all.count == 7 && all.allSatisfy { $0.data.starts(with: [0xEF, 0xBB, 0xBF]) })
            let s = try Sheet(all[0].data, today: today), r = try s.read().drafts
            #expect(!s.columns.contains(.field) && !s.columns.contains(.leave))
            var x = r[0].contact; (x.id, x.key) = (i, d.contacts[id: i]!.key)
            #expect(x == d.contacts[id: i]! && r[0].company == "Wood" && r[0].role == "Owner" && r[1].contact.display == "Wood" && r[1].contact.kind == .company)
        }
    }
    @Test func limitsOfAFile() throws {
        #expect(throws: (any Error).self) { try sheet("") }
        #expect(throws: (any Error).self) { try sheet("Name\n" + String(repeating: "A B\n", count: 100_001)) }
        #expect(throws: (any Error).self) { try sheet(String(repeating: "a,", count: 101)) }
        #expect(throws: (any Error).self) { try Sheet(Data(count: 20 * 1_048_576 + 1), today: today) }
        let d = try sheet("Name,Note\nA B,\(String(repeating: "x", count: 10_050))\n").read().drafts[0]
        #expect(d.contact.note.count == 10_000 && d.warnings.count == 1)
        // All with one name: still quick
        var e = editor(); for n in 0..<2_000 { try e.put(person("Same", "Name", phone: "+49 30 555\(1_000 + n)")) }
        let r = try sheet("Name,Phone\n" + (0..<5_000).map { "Same Name,1\($0)234567\n" }.joined()).read().drafts
        #expect(try Incoming.match(r, e.document).allSatisfy { $0.same == nil })
    }
}
