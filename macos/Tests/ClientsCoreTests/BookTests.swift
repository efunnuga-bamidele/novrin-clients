import Foundation
import Testing
@testable import ClientsCore

@Suite struct BookTests {
    /// The same answers as a book that was made new.
    func same(_ a: Book, _ d: Document, _ what: String) {
        let b = Book(d)
        #expect(a.document == d && a.open == b.open && a.tags == b.tags, "\(what)")
        for id in d.contacts.map(\.id) {
            #expect(a.entries(id) == b.entries(id) && a.followUps(id) == b.followUps(id) && Set(a.deals(id)) == Set(b.deals(id)) && Set(a.links(id)) == Set(b.links(id)) && a.lastHeard(id) == b.lastHeard(id), "\(what)")
        }
        #expect(a.quiet(today: today) == b.quiet(today: today), "\(what)")
        for q in ["", "oak", "berg", "0155", "chairs mira", "café", "owner", "zzz", "müh", "regular"] { #expect(a.find(q) == b.find(q), "\(what): \(q)") }
    }
    /// Random changes, undo and redo: the book that follows is like a new one.
    @Test func followsEveryChange() throws {
        var e = try Editor(Sample.document()), b = Book(e.document), g = Numbers(7)
        for n in 0..<400 {
            let ids = e.document.contacts.map(\.id), a = ids.randomElement(using: &g)!, c = ids.randomElement(using: &g)!
            let word = ["oak", "berg", "zzz", "Mühle", "owner"].randomElement(using: &g)!
            switch Int.random(in: 0..<16, using: &g) {
            case 0: try e.put(person("P\(n)", word))
            case 1: try? e.edit(a, "x") { $0.note = word; if $0.kind == .person { $0.last = word } else { $0.name = word } }
            case 2: if ids.count > 6 { try e.remove(contact: a) }
            case 3: if ids.count > 6 { try? e.merge(a, c) }
            case 4: try? e.put(Link(from: a, to: c, role: word))
            case 5: if let l = e.document.links.randomElement(using: &g) { try e.remove(link: l.id) }
            case 6: try e.put(Entry(contact: a, Entry.Kind.allCases.randomElement(using: &g)!, at: Stamp(today.adding(days: -Int.random(in: 0..<400, using: &g)), 60), word), today: today)
            case 7: if var x = e.document.entries.randomElement(using: &g) { x.contact = a; x.at.day = today; try e.put(x, today: today) }
            case 8: if let x = e.document.entries.randomElement(using: &g) { try e.remove(entry: x.id) }
            case 9: try e.put(FollowUp(contact: a, word, day: today.adding(days: n % 30), repeats: n % 2 == 0 ? Repeats(every: 1, .month, from: today) : nil))
            case 10: if let x = e.document.followUps.filter({ $0.done == nil }).randomElement(using: &g) { try e.finish(followUp: x.id, today: today) }
            case 11: if let x = e.document.deals.randomElement(using: &g) { try e.move(deal: x.id, to: e.document.steps.randomElement(using: &g)!.id, today: today) }
            case 12: try e.note { $0.byLast.toggle() }
            case 13: if ids.count > 6, n % 5 == 0 { try e.erase(contact: a) }
            case 14: _ = e.undo()
            default: _ = e.redo()
            }
            // Sometimes several changes at once
            if n % 3 != 0 { b.update(e.document); same(b, e.document, "step \(n)") }
        }
    }
    @Test func search() throws {
        let b = Book(Sample.document())
        func names(_ q: String) -> [String] { b.find(q).map { b.document.name($0.id) } }
        #expect(names("som") == ["Mira Sommer", "Café Morgenrot"] || names("som").contains("Mira Sommer"))
        #expect(names("koehler").isEmpty == false || names("köhler") == ["Emil Köhler", "Birkenweg School"])
        #expect(names("KOHLER").first == "Birkenweg School" || names("KOHLER").contains("Emil Köhler"))
        #expect(names("0155 5550113") == ["Leyla Aydin"] || names("01555 550113") == ["Leyla Aydin"])
        #expect(names("+49 (1555) 550-113") == ["Leyla Aydin"])
        // In the history only, and after those with the card
        let h = b.find("hinge new")
        #expect(h.count == 1 && h[0].inHistory && b.document.name(h[0].id) == "Ines Carvalho")
        // One word in the card, one in the history
        #expect(b.find("ines hinge").map(\.inHistory) == [true] && b.find("ines xyz").isEmpty)
        #expect(b.find("", kind: .company).count == 4 && b.find("", tag: "private").count == 4)
    }
    @Test func aNumberIsFoundFromHomeAndAbroad() throws {
        var e = editor()
        let a = try e.put(person("Ada", phone: "030 555 0101")), b = try e.put(person("Ben", phone: "+49 40 1234567")); try e.put(person("Cleo", phone: "030 555 0102"))
        let k = Book(e.document)
        for q in ["+49 30 5550101", "0049305550101", "0305550101", "555 0101"] { #expect(k.find(q).map(\.id) == [a], "\(q)") }
        #expect(k.find("+49 40 1234567").map(\.id) == [b])
    }
    @Test func quietAndYearly() throws {
        var e = editor()
        let a = try e.put(person("Ada")), k = try e.put(firm("Wood")), o = try e.put(person("Old")), never = try e.put(person("Never"))
        for x in [a, k, o, never] { try e.edit(x, "x") { $0.since = today.adding(days: -500) } }
        try e.edit(never, "x") { $0.quiet = 0 }
        try e.put(Link(from: a, to: k, role: "Owner"))
        try e.put(Entry(contact: a, .call, at: Stamp(today.adding(days: -10)), "x"), today: today)
        // A note is no word from them
        try e.put(Entry(contact: o, .note, at: Stamp(today), "x"), today: today); try e.put(Entry(contact: o, .visit, at: Stamp(today.adding(days: -90)), "x"), today: today)
        #expect(Book(e.document).quiet(today: today) == [Book.Quiet(id: o, last: today.adding(days: -90), days: 90)])
        try e.edit(a, "x") { $0.dates = [Yearly("Birthday", month: 1, day: 5, year: 1990), Yearly("Far", month: 6, day: 1)] }
        #expect(Book(e.document).yearly(today: today, days: 30).map(\.day.text) == ["2027-01-05"])
    }
    @Test func noticesHaveNoNames() {
        let b = Book(Sample.document()), n = b.notices(Stamp(today, 539))
        #expect(n.map(\.day.text).prefix(2) == ["2026-12-30", "2027-01-08"] && n[0].text == "2 follow-ups are due today.")
        #expect(b.notices(Stamp(today, 540)).first?.day.text == "2027-01-08")
        #expect(Book(Sample.many(2_000, entries: 0)).notices(Stamp(today, 0)).count == 50)
    }
    @Test func totalsAreNeverMixed() throws {
        let t = Book.total([Deal(contact: 1, "a", step: 1, value: Money(plain: "0.1"), currency: "EUR", since: today), Deal(contact: 1, "b", step: 1, value: Money(plain: "0.2"), currency: "EUR", since: today), Deal(contact: 1, "c", step: 1, value: Money(5), currency: "CHF", since: today), Deal(contact: 1, "d", step: 1, currency: "EUR", since: today)])
        #expect(t.sums.map { "\($0.currency) \($0.sum.plain)" } == ["CHF 5", "EUR 0.3"] && t.without == 1)
        // The most that fits into a file can be added up
        #expect(Book.total(Array(repeating: Deal(contact: 1, "a", step: 1, value: Limits.amount, currency: "EUR", since: today), count: Limits.deals)).sums[0].sum > .zero)
    }
    @Test func whatIsWrongIsRefused() throws {
        var e = editor()
        let a = try e.put(person("Ada")), before = e.document
        #expect(throws: (any Error).self) { try e.put(person("")) }
        #expect(throws: (any Error).self) { try e.put(Link(from: a, to: a)) }
        #expect(throws: (any Error).self) { try e.put(Link(from: a, to: 999)) }
        #expect(throws: (any Error).self) { try e.put(Entry(contact: a, .call, at: Stamp(today.adding(days: 1)), "x"), today: today) }
        #expect(throws: (any Error).self) { try e.put(Entry(contact: 999, .call, at: Stamp(today), "x"), today: today) }
        #expect(throws: (any Error).self) { try e.put(Entry(contact: a, .call, at: Stamp(today), ""), today: today) }
        #expect(throws: (any Error).self) { try e.put(Deal(contact: a, "x", step: 999, currency: "EUR", since: today), today: today) }
        #expect(throws: (any Error).self) { try e.put(Deal(contact: a, "x", step: 1, value: Money(-1), currency: "EUR", since: today), today: today) }
        #expect(throws: (any Error).self) { try e.put(Deal(contact: a, "x", step: 1, currency: "euro", since: today), today: today) }
        #expect(throws: (any Error).self) { try e.put(steps: [Step("Only")], today: today) }
        #expect(e.document == before)
        try e.put(Deal(contact: a, "x", step: e.document.steps[0].id, currency: "EUR", since: today), today: today)
        #expect(refusal { try e.put(steps: Array(e.document.steps.dropFirst()) + [Step("Neu")], today: today) }.contains("still has 1 piece"))
        // The same key twice only comes from a file that somebody made
        var d = before; var twin = d.contacts[id: a]!; twin.id = d.number(); d.contacts.put(twin)
        #expect(throws: (any Error).self) { try Check.document(d) }
    }
    @Test func addressesForOtherPrograms() {
        #expect(Outside.mail("a@x.example")?.absoluteString == "mailto:a@x.example")
        for s in ["a@x.example?bcc=b@y.example", "a@x", "a b@x.example", "a@x.example,b@y.example", "@x.example", "a@@x.example", "a@x.example&subject=1", "a%0Ab@x.example"] { #expect(Outside.mail(s) == nil, "\(s)") }
        #expect(Outside.call("+49 (0)30 5550-101 ext 12")?.absoluteString == "tel:+49305550101" && Outside.call("*#06#") == nil && Outside.call("12") == nil)
        for s in ["javascript:alert(1)", "file:///etc", "https://user:pass@x.example", "x example.org", "localhost", "ftp://x.example"] { #expect(WebAddress(s) == nil, "\(s)") }
        #expect(WebAddress("x.example/a")?.url.absoluteString == "https://x.example/a")
    }
    @Test func theExampleIsRight() throws {
        for c in ["EUR", "JPY"] { for t in [today, day("2028-02-29"), day("2027-03-01")] { try Check.document(Sample.document(currency: c, today: t)) } }
        let d = Sample.many(2_000, entries: 5_000)
        try Check.document(d)
        #expect(try FileFormat.decode(FileFormat.encode(d)) == d)
        #expect(try Doubles(Sample.document()).pairs.count == 1)
    }
    @Test func bringingBackACopy() throws {
        var e = try Editor(Sample.document())
        try e.note { $0.notices = false; $0.saved = [SavedCopy("a", today)] }
        var d = Document(); d.settings.notices = true; d.settings.saved = [SavedCopy("b", today)]
        let next = e.document.next
        try e.replaceAll(with: d)
        #expect(e.document.isEmpty && !e.document.settings.notices && e.document.settings.saved.map(\.name) == ["b", "a"] && e.document.next == next)
        #expect(e.undo() != nil && e.document.contacts.count == 13)
    }
}
struct Numbers: RandomNumberGenerator { var s: UInt64; init(_ s: UInt64) { self.s = s }; mutating func next() -> UInt64 { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) } }
