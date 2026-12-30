import Foundation

/// An invented joiner's workshop and its customers. No person, company, number or address in it is real.
public enum Sample {
    /// The day of the pictures and tests: a Wednesday.
    public static let today = Day(2026, 12, 30)!
    public static func document(style: Style = Style(), currency: String = "EUR", today: Day = today) -> Document {
        var e = Editor(fresh: style, currency: currency)
        do { try fill(&e, currency, today) } catch { fatalError("The example is wrong: \(error)") }
        return e.document
    }
    private static func fill(_ e: inout Editor, _ money: String, _ today: Day) throws {
        func ago(_ n: Int) -> Day { today.adding(days: -n) }
        func person(_ first: String, _ last: String, _ n: Int, _ tags: [String] = [], source: String = "", since: Int, city: String = "Lindental", street: String = "", mail: String? = nil, note: String = "", _ more: (inout Contact) -> Void = { _ in }) throws -> ID {
            var c = Contact(.person, first: first, last: last, since: ago(since))
            c.phones = [Reach("Mobile", "+49 1555 550\(100 + n)")]
            c.emails = [Reach("Home", mail ?? "\(first.lowercased())@\(last.lowercased().replacingOccurrences(of: "ö", with: "oe")).example")]
            if !street.isEmpty { c.addresses = [Address(label: "Home", street: street, postcode: "0\(1000 + n)", city: city)] }
            (c.tags, c.source, c.note) = (tags, source, note)
            more(&c)
            return try e.put(c)
        }
        func company(_ name: String, _ n: Int, _ tags: [String], source: String = "", since: Int, city: String = "Lindental", street: String, web: String) throws -> ID {
            var c = Contact(.company, name: name, since: ago(since))
            c.phones = [Reach("Main", "+49 30 5550\(100 + n)")]
            c.emails = [Reach("Work", "office@\(web)")]
            c.webs = [Reach("", "https://\(web)")]
            c.addresses = [Address(label: "Work", street: street, postcode: "0\(1000 + n)", city: city)]
            (c.tags, c.source) = (tags, source)
            return try e.put(c)
        }
        let cafe = try company("Café Morgenrot", 1, ["Regular", "Restaurant"], source: "Came by the workshop", since: 900, street: "Marktplatz 4", web: "morgenrot.example")
        let hotel = try company("Hotel Seeblick", 2, ["Hotel"], source: "Trade fair 2025", since: 420, city: "Oberau", street: "Uferweg 12", web: "seeblick.example")
        let school = try company("Birkenweg School", 3, ["Public"], source: "Call for offers", since: 300, street: "Birkenweg 1", web: "birkenweg.example")
        let office = try company("Studio Halde Architects", 4, ["Partner"], source: "Through Café Morgenrot", since: 1_100, city: "Oberau", street: "Haldenstrasse 27", web: "halde.example")
        let mira = try person("Mira", "Sommer", 11, ["Regular"], since: 890, note: "Prefers calls before 10, before the café opens.") { $0.dates = [Yearly(Yearly.birthday, month: today.adding(days: 6).month, day: today.adding(days: 6).day, year: 1984)] }
        let jonas = try person("Jonas", "Falk", 12, since: 410) { $0.title = "Dr" }
        let leyla = try person("Leyla", "Aydin", 13, ["Partner"], source: "Studio Halde", since: 1_000) { $0.fields = [Field("Works on", "Monday to Thursday")] }
        let tom = try person("Tom", "Berger", 14, ["Private"], source: "Recommended by Mira Sommer", since: 150, street: "Gartenstrasse 8")
        let ines = try person("Ines", "Carvalho", 15, ["Private", "Regular"], source: "Website", since: 620, city: "Oberau", street: "Am Hang 3") { $0.dates = [Yearly(Yearly.birthday, month: today.adding(days: 19).month, day: min(28, today.adding(days: 19).day)), Yearly("Kitchen finished", month: 5, day: 20, year: today.year - 1)] }
        let paul = try person("Paul", "Winter", 16, ["Private"], source: "Newspaper", since: 700, street: "Mühlgasse 19")
        let noor = try person("Noor", "Haddad", 17, ["Private"], source: "Recommended by Ines Carvalho", since: 20, street: "Lindenallee 55")
        let emil = try person("Emil", "Köhler", 18, since: 290)
        _ = try person("Tom", "Berger", 14, ["Garden"], source: "Website", since: 12, street: "Gartenstrasse 8", mail: "tom.berger@post.example")
        for (a, b, r) in [(mira, cafe, "Owner"), (jonas, hotel, "Manager"), (leyla, office, "Architect"), (emil, school, "Caretaker"), (ines, noor, "Sister"), (office, hotel, "Plans for")] { try e.put(Link(from: a, to: b, role: r)) }

        func log(_ c: ID, _ k: Entry.Kind, _ n: Int, _ h: Int?, _ t: String, _ agreed: String = "") throws { try e.put(Entry(contact: c, k, at: Stamp(ago(n), h), t, agreed: agreed), today: today) }
        try log(cafe, .visit, 880, 10 * 60, "Measured the counter and the wall behind it.", "Drawing by the end of the month.")
        try log(cafe, .job, 820, nil, "Counter in oak delivered and fitted.")
        try log(cafe, .visit, 45, 9 * 60 + 15, "Two chairs are loose, one table top has a crack.", "New table top in January, chairs at once.")
        try log(cafe, .job, 38, nil, "Chairs glued and brought back.")
        try log(mira, .call, 1, 9 * 60 + 40, "Asked for eight more chairs like the old ones, and whether the bench can be longer.", "Offer until 8 January. Bench: measure again on site.")
        try log(mira, .message, 9, 17 * 60 + 5, "Sent photos of the corner by the window.")
        try log(jonas, .visit, 24, 14 * 60, "Looked at room 12 as a sample. They want ash, light oil, no metal handles.", "Sample drawer before the end of the year.")
        try log(jonas, .letter, 12, nil, "Offer for 24 rooms sent by post.")
        try log(leyla, .call, 6, 11 * 60 + 20, "The staircase in the Oberau house starts in March at the earliest.")
        try log(tom, .visit, 130, 16 * 60 + 30, "Shelf for the study, 2.80 m, in beech.", "Tom decides after the holidays.")
        try log(ines, .job, 60, nil, "Kitchen doors adjusted, one hinge new. No charge.")
        try log(ines, .call, 200, 18 * 60, "Very happy with the kitchen.")
        try log(paul, .call, 230, 10 * 60 + 10, "Asked about a door for the shed.", "I call back in autumn.")
        try log(noor, .message, 3, 20 * 60 + 15, "Wants a cot, solid wood, without varnish. Saw the kitchen at Ines's.")
        try log(noor, .note, 3, nil, "Look for the drawing of the cot from two years ago.")
        try log(school, .visit, 100, 8 * 60, "Forty coat hooks are broken, two benches are wobbly.")

        try e.put(FollowUp(contact: paul, "Call back about the shed door", day: ago(21)))
        try e.put(FollowUp(contact: jonas, "Bring the sample drawer", day: ago(2)))
        try e.put(FollowUp(contact: noor, "Send a first drawing of the cot", day: today))
        try e.put(FollowUp(contact: school, "Ask whether the money for the benches is approved", day: today))
        try e.put(FollowUp(contact: mira, "Send the offer for the chairs", day: today.adding(days: 9)))
        try e.put(FollowUp(contact: cafe, "Oil the counter", day: today.adding(days: 12), repeats: Repeats(every: 6, .month, from: today.adding(days: 12))))
        try e.put(FollowUp(contact: leyla, "Ask about the staircase", day: today.adding(days: 33)))
        try e.put(FollowUp(contact: hotel, "Check the wardrobes in the old wing", day: today.adding(days: 80), repeats: Repeats(every: 1, .year, from: today.adding(days: 80))))

        let s = e.document.steps
        func work(_ c: ID, _ t: String, _ step: Int, _ v: String?, _ expected: Int?, cur: String? = nil, since: Int, closed: Int? = nil) throws {
            var x = Deal(contact: c, t, step: s[step].id, value: v.flatMap { Money(plain: $0) }, currency: cur ?? money, expected: expected.map { today.adding(days: $0) }, since: ago(since))
            x.closed = closed.map(ago)
            try e.put(x, today: today)
        }
        try work(mira, "Eight chairs in oak", 0, "2640", 40, since: 1)
        try work(noor, "Cot in beech", 0, nil, 60, since: 3)
        try work(leyla, "Staircase, Oberau", 0, "11800", 95, cur: "CHF", since: 6)
        try work(jonas, "Furniture for 24 rooms", 1, "38400", 30, since: 24)
        try work(tom, "Shelf for the study", 1, "1290", -4, since: 128)
        try work(school, "Benches and coat hooks", 1, "3150.5", 50, since: 95)
        try work(cafe, "New table top", 2, "480", 20, since: 45, closed: 30)
        try work(ines, "Kitchen", 2, "14250", nil, since: 600, closed: 420)
        try work(paul, "Garden fence", 3, "2100", nil, since: 500, closed: 440)
    }

    /// Very many, for measuring.
    public static func many(_ people: Int, entries: Int, today: Day = today) -> Document {
        var d = Document(), n = 12_345
        // Always the same numbers
        func any(_ m: Int) -> Int { n = (n &* 1_103_515_245 &+ 12_345) & 0x7FFF_FFFF; return (n >> 8) % m }
        let first = ["Anna", "Ben", "Clara", "David", "Elif", "Finn", "Greta", "Hugo", "Ida", "Jakob", "Karla", "Luis", "Mona", "Nils", "Olga", "Peer", "Rosa", "Sami", "Tilda", "Uwe"], end = ["berg", "mann", "stein", "feld", "bach", "hofer", "wald", "brück"], start = ["Linden", "Eichen", "Sommer", "Winter", "Rosen", "Silber", "Stein", "Hohen", "Alten", "Neu", "Ober", "Unter"]
        let words = "asked about the price of a table in oak and wants an answer next week because the room will be ready then please bring samples of the wood with light oil measured the wall again it is shorter than on the plan".split(separator: " ").map(String.init)
        func text(_ k: Int) -> String { (0..<k).map { _ in words[any(words.count)] }.joined(separator: " ") }
        var c: [Contact] = [], l: [Link] = [], e: [Entry] = [], f: [FollowUp] = [], w: [Deal] = []
        for i in 0..<people {
            let isFirm = i % 8 == 0
            var x = Contact(isFirm ? .company : .person, first: isFirm ? "" : first[any(20)], last: isFirm ? "" : start[any(12)] + end[any(8)], name: isFirm ? "\(start[any(12)])\(end[any(8)]) \(i) Ltd" : "", since: today.adding(days: -any(2_000)))
            x.id = d.number()
            x.phones = [Reach("Mobile", "+49 1555 \(1_000_000 + i)")]
            x.emails = [Reach("Work", "customer\(i)@mail.example")]
            x.addresses = [Address(street: "\(start[any(12)])weg \(any(90) + 1)", postcode: String(10_000 + any(80_000)), city: start[any(12)] + "au")]
            if i % 3 == 0 { x.tags = [["Regular", "Private", "Hotel", "Public"][any(4)]] }
            if i % 5 == 0 { x.dates = [Yearly(Yearly.birthday, month: any(12) + 1, day: any(28) + 1, year: 1950 + any(50))] }
            if i % 4 == 0 { x.note = text(12) }
            c.append(x)
        }
        let firms = c.filter { $0.kind == .company }.map(\.id)
        for x in c where x.kind == .person && any(3) == 0 { l.append(Link(id: d.number(), from: x.id, to: firms[any(firms.count)], role: "Owner")) }
        for _ in 0..<entries { e.append(Entry(id: d.number(), contact: c[any(people)].id, Entry.Kind.allCases[any(6)], at: Stamp(today.adding(days: -any(1_500)), any(1_440)), text(8 + any(14)), agreed: any(4) == 0 ? text(6) : "")) }
        for i in 0..<people / 4 { f.append(FollowUp(id: d.number(), contact: c[any(people)].id, text(5), day: today.adding(days: any(300) - 10), repeats: i % 5 == 0 ? Repeats(every: 1, .month, from: today) : nil)) }
        for i in 0..<people / 10 { w.append(Deal(id: d.number(), contact: c[any(people)].id, text(3), step: d.steps[i % 2].id, value: Money(any(20_000)), currency: i % 9 == 0 ? "CHF" : "EUR", expected: today.adding(days: any(100)), since: today.adding(days: -any(100)))) }
        (d.contacts, d.links, d.entries, d.followUps, d.deals) = (Rows(c)!, Rows(l)!, Rows(e)!, Rows(f)!, Rows(w)!)
        return d
    }
}
