import Foundation
import Testing
@testable import ClientsCore

@Suite struct MergeTests {
    @Test func nothingIsLost() throws {
        var e = editor()
        var a = person("Anna", "Berg", mail: "Anna@x.example", phone: "+49 30 5550 101"), b = person("Anne", "Berg", mail: "anna@X.example", phone: "+49 (30) 5550-101")
        a.phones[0].label = "Work"
        b.phones.append(Reach("Home", "+49 30 5550 101")); b.phones.append(Reach("Mobile", "0170 5550"))
        (a.note, b.note, a.source, b.source) = ("Likes oak", "Likes ash", "Fair", "Web")
        (a.dates, b.dates) = ([Yearly("Birthday", month: 3, day: 4)], [Yearly("birthday", month: 3, day: 4, year: 1980), Yearly("Birthday", month: 5, day: 6)])
        (a.tags, b.tags) = (["VIP"], ["vip", "New"])
        b.addresses = [Address(street: "Weg 1", city: "Au")]
        (a.fields, b.fields) = ([Field("Size", "L")], [Field("Size", "XL")])
        a.picture = Attachment(name: "a.jpg", file: Attachments.name(Data([1])), bytes: 1); b.picture = Attachment(name: "b.jpg", file: Attachments.name(Data([2])), bytes: 1)
        b.files = [Attachment(name: "plan.pdf", file: Attachments.name(Data([3])), bytes: 1)]
        let i = try e.put(a), j = try e.put(b), k = try e.put(firm("Berg Ltd")), other = try e.put(person("Zoe"))
        try e.put(Link(from: i, to: k, role: "Owner")); try e.put(Link(from: j, to: k, role: "owner")); try e.put(Link(from: j, to: other, role: "Sister")); try e.put(Link(from: i, to: j, role: "Same?"))
        try e.put(Entry(contact: j, .call, at: Stamp(today, 600), "Hello"), today: today); try e.put(Entry(contact: i, .visit, at: Stamp(today), "Hi"), today: today)
        try e.put(FollowUp(contact: j, "Write", day: today)); try e.put(Deal(contact: j, "Door", step: e.document.steps[0].id, currency: "EUR", since: today), today: today)
        try e.apart(j, other); try e.apart(i, k)
        let before = e.document, m = try Merge(i, j, before)
        #expect((m.entries, m.followUps, m.deals) == (1, 1, 1) && m.links.count == 1 && !m.warnings.isEmpty)
        try e.merge(i, j)
        let c = try #require(e.document.contacts[id: i])
        #expect(e.document.contacts[id: j] == nil && c == m.result)
        // The same number with another label stays; the same with none is filled in
        #expect(c.phones == [Reach("Work", "+49 30 5550 101"), Reach("Home", "+49 30 5550 101"), Reach("Mobile", "0170 5550")])
        #expect(c.emails.count == 1 && c.tags == ["VIP", "New"] && c.addresses.count == 1 && c.fields.contains(Field("Size", "L")) && c.fields.contains(Field("Size", "XL")))
        #expect(c.fields.contains(Field("Also called", "Anne Berg")) && c.fields.contains(Field("Also came by", "Web")) && c.note == "Likes oak\n\nLikes ash")
        #expect(c.dates == [Yearly("Birthday", month: 3, day: 4, year: 1980), Yearly("Birthday", month: 5, day: 6)])
        #expect(c.files.map(\.file) == [Attachments.name(Data([2])), Attachments.name(Data([3]))] && c.picture == a.picture)
        #expect(c.key == before.contacts[id: i]!.key && c.former == [before.contacts[id: j]!.key])
        #expect(e.document.entries.allSatisfy { $0.contact == i } && e.document.entries.count == 2 && e.document.followUps[0].contact == i && e.document.deals[0].contact == i)
        #expect(e.document.links.count == 2 && e.document.apart == [Apart(i, other), Apart(i, k)])
        #expect(Book(e.document).entries(i).count == 2)
        #expect(e.undo() == "Merge")
        var old = e.document; old.next = before.next
        #expect(old == before)
    }
    @Test func namesAreFilledOnlyWithoutContradiction() throws {
        func name(_ a: Contact, _ b: Contact) throws -> (String, Bool) { let m = try Merge(a, b); return (m.result.display, m.result.fields.contains { $0.name == "Also called" }) }
        #expect(try name(person("Anna"), person("Anna", "Berg")) == ("Anna Berg", false))
        #expect(try name(person("Anna"), person("Bob", "Berg")) == ("Anna", true))
        #expect(try name(person("Anna"), person("", "Berg")) == ("Anna", true))
        #expect(try name(person("Anna", "Berg"), person("Anna", "Berg")) == ("Anna Berg", false))
        var d = person("Anna", "Berg"); d.title = "Dr"
        #expect(try name(person("Anna", "Berg"), d) == ("Dr Anna Berg", false))
        #expect(throws: (any Error).self) { try Merge(person("A"), firm("A")) }
        // A title that both have does not make one of two people
        var x = person("Anna"), y = person("", "Berg"); (x.title, y.title) = ("Dr", "Dr")
        #expect(try name(x, y) == ("Dr Anna", true))
    }
    @Test func aNoteInsideAnotherIsNotTheSame() throws {
        func note(_ s: String, _ t: String) throws -> String { var a = person("Anna"), b = person("Anna"); (a.note, b.note) = (s, t); return try Merge(a, b).result.note }
        #expect(try note("Do not call before 9", "call before 9") == "Do not call before 9\n\ncall before 9")
        #expect(try note("call before 9", "Do not call before 9") == "call before 9\n\nDo not call before 9")
        #expect(try note("One\nTwo", "Two") == "One\nTwo" && note("Two", "One\nTwo") == "One\nTwo" && note("", "A") == "A" && note("A", "A") == "A" && note("A", "") == "A")
    }
    @Test func beyondALimitNothingHappens() throws {
        var e = editor(), a = person("Anna", "Berg"), b = person("Anna", "Berg")
        a.phones = (0..<60).map { Reach("", "111\($0)") }; b.phones = (0..<60).map { Reach("", "222\($0)") }
        let i = try e.put(a), j = try e.put(b), before = e.document
        #expect(refusal { try e.merge(i, j) }.contains("100 telephone numbers"))
        #expect(e.document == before && e.undoTitle == "New Customer")
        // A long note that would not fit is not cut
        a = person("C"); b = person("C"); a.note = String(repeating: "ä", count: 9_000); b.note = String(repeating: "ö", count: 20_000 - 1)
        #expect(throws: (any Error).self) { try Merge(a, b) }
    }
    @Test func textsWithoutDigitsStayApart() throws {
        var a = person("A"), b = person("A")
        a.phones = [Reach("", "ask Zoe")]; b.phones = [Reach("", "ask Max"), Reach("", "ask zoe"), Reach("", "???")]
        #expect(try Merge(a, b).result.phones.map(\.text) == ["ask Zoe", "ask Max", "???"])
    }
    @Test func doubles() throws {
        var e = editor()
        let a = try e.put(person("Anna", "Berg", phone: "+49 30 5550101")), b = try e.put(person("Berg", "Anna", mail: "x@y.example")), c = try e.put(person("Max", "Mai", mail: "X@Y.example", phone: "030 5550101")), d = try e.put(person("Uwe", "Alt", phone: "+43 30 5550101")), f = try e.put(firm("Anna Berg"))
        for n in 0..<25 { try e.put(person("P\(n)", mail: "info@big.example", phone: "+49 40 1234567 ext \(n)")) }
        var x = try Doubles(e.document)
        #expect(x.pairs.map(\.id) == [Apart(a, b), Apart(b, c), Apart(a, c)] || x.pairs.map(\.id) == [Apart(a, b), Apart(b, c), Apart(a, c), Apart(c, d)])
        #expect(x.pairs[0].name && x.pairs[1].emails.count == 1 && x.pairs[2].phones.count == 1)
        #expect(!x.pairs.contains { $0.a == f || $0.b == f } && !x.pairs.contains { $0.id == Apart(a, d) })
        #expect(x.shared.count == 1 && x.shared[0].text == "info@big.example" && x.shared[0].count == 25)
        try e.apart(b, a)
        x = try Doubles(e.document)
        #expect(!x.pairs.contains { $0.id == Apart(a, b) })
        let h = Halt(); h.stop()
        #expect(throws: (any Error).self) { try Doubles(e.document, halt: h) }
    }
}
