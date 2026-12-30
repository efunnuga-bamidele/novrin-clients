import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import ClientsCore

/// A picture as from a camera, with a place in it.
func jpeg(_ w: Int, _ h: Int, type: String = "public.jpeg") -> Data {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(CGColor(red: 0.8, green: 0.3, blue: 0.2, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let d = NSMutableData(), to = CGImageDestinationCreateWithData(d, type as CFString, 1, nil)!
    CGImageDestinationAddImage(to, c.makeImage()!, [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 52.5, kCGImagePropertyGPSLongitude: 13.4]] as CFDictionary)
    CGImageDestinationFinalize(to)
    return d as Data
}

@Suite struct CardTests {
    func read(_ s: String) throws -> CardFile { try CardFile(Data(s.utf8), today: today) }
    func card(_ body: String, _ version: String = "3.0") throws -> Incoming.Draft { let f = try read("BEGIN:VCARD\r\nVERSION:\(version)\r\n\(body)\r\nEND:VCARD\r\n"); return try #require(f.cards.first) }

    @Test func anOrdinaryCard() throws {
        let d = try card("N:Berg;Anna;Maria;Dr.;\r\nFN:Dr. Anna Maria Berg\r\nORG:Berg \\& Söhne\\, Ltd;Sales\r\nTITLE:Owner\r\nTEL;TYPE=CELL,VOICE:+49 170 5550\r\nTEL;TYPE=WORK;TYPE=FAX:030 5550\r\nEMAIL;TYPE=INTERNET;TYPE=HOME:anna@x.example\r\nADR;TYPE=WORK:;;Weg 1\\nHof;Au;Nord;01234;Land\r\nBDAY:1980-02-29\r\nNOTE:One\\nTwo\\; three\r\nCATEGORIES:VIP,New\\, old")
        #expect(d.contact.display == "Dr. Anna Maria Berg" && d.contact.first == "Anna Maria" && d.company == "Berg \\& Söhne, Ltd" && d.role == "Owner")
        #expect(d.contact.phones == [Reach("Mobile", "+49 170 5550"), Reach("Work Fax", "030 5550")] && d.contact.emails == [Reach("Home", "anna@x.example")])
        #expect(d.contact.addresses == [Address(label: "Work", street: "Weg 1\nHof", postcode: "01234", city: "Au", region: "Nord", country: "Land")])
        #expect(d.contact.dates == [Yearly("Birthday", month: 2, day: 29, year: 1980)] && d.contact.note == "One\nTwo; three" && d.contact.tags == ["VIP", "New, old"])
        #expect(d.contact.fields == [Field("Department", "Sales")] && d.warnings.isEmpty)
    }
    @Test func foldedLinesAlsoInTheMiddleOfALetter() throws {
        // The ä is cut between its two bytes
        var b = Data("BEGIN:VCARD\r\nVERSION:3.0\r\nFN:J".utf8); b += [0xC3, 13, 10, 32, 0xA4]; b += Data("ger\r\nNOTE:long\r\n  text\r\n\t goes on\r\nEND:VCARD".utf8)
        let f = try CardFile(b, today: today)
        #expect(f.cards[0].contact.last == "Jäger" && f.cards[0].contact.note == "long text goes on" && f.letters == .utf8)
    }
    @Test func oldCardsWithQuotedPrintable() throws {
        let d = try card("N;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:M=C3=BCller;J=C3=B6rg\r\nTEL;CELL:0170\r\nNOTE;ENCODING=QUOTED-PRINTABLE;CHARSET=ISO-8859-1:Gr=FC=DFe =\r\naus Au=0D=0AZeile 2\r\nADR;HOME;ENCODING=QUOTED-PRINTABLE;CHARSET=windows-1252:;;Stra=DFe 1;K=F6ln;;50667;", "2.1")
        #expect(d.contact.display == "Jörg Müller" && d.contact.phones == [Reach("Mobile", "0170")] && d.contact.note == "Grüße aus Au\nZeile 2")
        #expect(d.contact.addresses == [Address(label: "Home", street: "Straße 1", postcode: "50667", city: "Köln")])
    }
    @Test func otherLetters() throws {
        let s = "BEGIN:VCARD\nVERSION:3.0\nN:Müller;Zoë\nEND:VCARD\n"
        #expect(try CardFile(s.data(using: .windowsCP1252)!, today: today).cards[0].contact.display == "Zoë Müller")
        var b = Data([0xFF, 0xFE]); b += s.data(using: .utf16LittleEndian)!
        #expect(try CardFile(b, today: today).cards[0].contact.display == "Zoë Müller")
        #expect(try CardFile(s.data(using: .utf16BigEndian)!, today: today).cards[0].contact.display == "Zoë Müller")
        #expect(try CardFile(Data([0xEF, 0xBB, 0xBF]) + Data(s.utf8), today: today).cards[0].contact.display == "Zoë Müller")
        #expect(try CardFile("BEGIN:VCARD\nN:Новак;Иван\nEND:VCARD".data(using: .windowsCP1251)!, letters: .cyrillic, today: today).cards[0].contact.display == "Иван Новак")
    }
    @Test func asAppleWritesThem() throws {
        let d = try card("N:Berg;Anna;;;\r\nitem1.TEL;type=pref:123456\r\nitem1.X-ABLabel:Garden shed\r\nitem2.X-ABDATE;type=pref:2015-06-20\r\nitem2.X-ABLabel:_$!<Anniversary>!$_\r\nBDAY;X-APPLE-OMIT-YEAR=1604:1604-03-05\r\nitem3.X-ABRELATEDNAMES:Ben\r\nitem3.X-ABLabel:_$!<Brother>!$_\r\nX-SOCIALPROFILE;type=mastodon:https://m.example/@a\r\nX-STRANGE:1")
        #expect(d.contact.phones == [Reach("Garden shed", "123456")])
        #expect(d.contact.dates == [Yearly("Anniversary", month: 6, day: 20, year: 2015), Yearly("Birthday", month: 3, day: 5)])
        #expect(d.contact.fields == [Field("Brother", "Ben"), Field("mastodon", "https://m.example/@a")])
        #expect(try read("BEGIN:VCARD\nFN:A B\nX-STRANGE:1\nX-STRANGE:2\nEND:VCARD").left.map { "\($0.name) \($0.count)" } == ["X-STRANGE 2"])
    }
    @Test func companies() throws {
        #expect(try card("ORG:Wood Ltd;\r\nTEL:1234").contact.display == "Wood Ltd")
        let d = try card("N:Berg;Anna;;;\r\nORG:Wood Ltd;Sales\r\nX-ABShowAs:COMPANY")
        #expect(d.contact.kind == .company && d.contact.name == "Wood Ltd" && d.contact.fields == [Field("Contact", "Anna Berg"), Field("Department", "Sales")] && d.company.isEmpty)
        #expect(try card("KIND:org\r\nFN:Wood Ltd", "4.0").contact.kind == .company)
    }
    @Test func versionFour() throws {
        let d = try card("FN:Anna Berg\r\nN:Berg;Anna;;;\r\nTEL;VALUE=uri;TYPE=\"voice,home\":tel:+49-30-5550;ext=12\r\nEMAIL:mailto:a@x.example\r\nBDAY:--0229\r\nANNIVERSARY:20100101", "4.0")
        #expect(d.contact.phones == [Reach("Home", "+49-30-5550 ext 12")] && d.contact.emails[0].text == "a@x.example")
        #expect(d.contact.dates == [Yearly("Birthday", month: 2, day: 29), Yearly("Anniversary", month: 1, day: 1, year: 2010)])
    }
    @Test func brokenFiles() throws {
        let f = try read("junk\nBEGIN:VCARD\nFN:One\nBEGIN:VCARD\nFN:Two\nEND:VCARD\nBEGIN:VCARD\nNOTE:nobody\nEND:VCARD\nBEGIN:VCARD\nFN:Three")
        #expect(f.cards.map(\.contact.display) == ["One", "Two", "Three"] && f.cards.map(\.line) == [2, 4, 10] && f.cards.map { $0.warnings.count } == [1, 0, 1])
        #expect(f.unread.map(\.line) == [7])
        #expect(throws: (any Error).self) { try read("name,phone\nA,1") }
        #expect(throws: (any Error).self) { try CardFile(Data([0, 1, 2, 3, 0, 0, 0, 9]), today: today) }
        // An assistant's card inside a card is not another customer
        #expect(try read("BEGIN:VCARD\nN:Berg;Anna\nAGENT:\nBEGIN:VCARD\nN:Hilf;Max\nEND:VCARD\nTEL:123\nEND:VCARD").cards.map { "\($0.contact.display) \($0.contact.phones.count)" } == ["Anna Berg 1"])
        // Days that are none, and too long texts, are kept or named
        let d = try card("FN:A B\r\nBDAY:1980-02-30\r\nTITLE:\(String(repeating: "x", count: 900))")
        #expect(d.contact.dates.isEmpty && d.contact.fields.first == Field("Birthday", "1980-02-30") && d.warnings.count == 2)
        #expect(try card("EMAIL:a@x.example").contact.display == "a@x.example")
    }
    @Test func pictures() throws {
        let big = jpeg(1_500, 1_000), d = try card("FN:A B\r\nPHOTO;ENCODING=b;TYPE=JPEG:" + big.base64EncodedString().enumerated().map { $0.offset % 70 == 69 ? "\($0.element)\r\n " : String($0.element) }.joined())
        let p = try #require(d.photo), s = CGImageSourceCreateWithData(p as CFData, nil)!, x = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as! [CFString: Any]
        #expect(x[kCGImagePropertyPixelWidth] as? Int == 600 && x[kCGImagePropertyPixelHeight] as? Int == 400)
        // Where it was taken is gone
        #expect(x[kCGImagePropertyGPSDictionary] == nil && (CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(big as CFData, nil)!, 0, nil) as! [CFString: Any])[kCGImagePropertyGPSDictionary] != nil)
        let f = try read("BEGIN:VCARD\nFN:A\nPHOTO;VALUE=uri:https://x.example/a.jpg\nEND:VCARD\nBEGIN:VCARD\nFN:B\nPHOTO:data:image/jpeg;base64,AAAA\nEND:VCARD")
        #expect(f.noPicture == 2 && f.cards.allSatisfy { $0.photo == nil })
        #expect(try card("FN:A B\r\nPHOTO:data:image/jpeg;base64,\(jpeg(20, 20).base64EncodedString())", "4.0").photo != nil)
        var points = 100
        #expect(throws: (any Error).self) { try Attachments.picture(jpeg(20, 20), name: "", points: &points) }
    }
    /// Many cards, many lines, long lines: in proportion, and it can be stopped.
    @Test func hugeFilesEnd() throws {
        let f = try read(String(repeating: "BEGIN:VCARD\nFN:A B\nTEL:1\nEND:VCARD\n", count: 20_000))
        #expect(f.cards.count == 20_000)
        #expect(throws: (any Error).self) { try read(String(repeating: "BEGIN:VCARD\nFN:A\nEND:VCARD\n", count: 100_001)) }
        let d = try card("FN:A B\r\n" + String(repeating: "TEL:1;2\r\n", count: 5) + (0..<3_000).map { "TEL:\($0)\r\n" }.joined() + "NOTE:" + String(repeating: ";,\\", count: 500_000))
        #expect(d.contact.phones.count == 100 && d.warnings.contains { $0.contains("more than 100") })
        let t = try card("FN:A B\r\n" + (0..<200).map { n in "CATEGORIES:" + (0..<1_000).map { "t\(n * 1_000 + $0)" }.joined(separator: ",") + "\r\n" }.joined() + "NOTE:" + String(repeating: "x", count: 9_999) + String(repeating: "\r\nNOTE:abcde", count: 1_500))
        #expect(t.contact.tags.count == 100 && t.warnings.count == 2)
        let h = Halt(); h.stop()
        #expect(throws: (any Error).self) { try CardFile(Data("BEGIN:VCARD\nFN:A\nEND:VCARD".utf8), today: today, halt: h) }
    }
    @Test func whatIsWrittenComesBack() throws {
        var e = editor(), c = person("Jörg, der; Alte", "Mü\\ller", mail: "j@x.example", phone: "+49 1")
        c.title = "Dr"; c.phones += [Reach("Mobile", "2"), Reach("Garden, shed", "3")]; c.webs = [Reach("", "https://x.example/a;b,c")]
        c.addresses = [Address(label: "Home", street: "Weg 1\nHof; links", postcode: "01", city: "Au", region: "R", country: "L")]
        c.dates = [Yearly("Birthday", month: 2, day: 29), Yearly("Kitchen; new", month: 5, day: 1, year: 2020)]
        (c.fields, c.tags, c.note, c.source) = ([Field("A;b", "c,d\\n")], ["x, y", "z"], "One\n\nTwo 😀 " + String(repeating: "ü", count: 200), "Fair; 2025")
        let id = try e.put(c), k = try e.put(firm("Wood; & Co")); try e.put(Link(from: id, to: k, role: "Owner"))
        let b = Book(e.document), all = Array(e.document.contacts)
        let full = CardFile.write(all, e.document, book: b, isFull: true) { _ in nil }
        #expect(String(decoding: full, as: UTF8.self).components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
        let f = try CardFile(full, today: today), x = f.cards[0].contact
        #expect(f.cards.count == 2 && f.left.isEmpty && f.cards[1].contact.display == "Wood; & Co" && f.cards[1].contact.kind == .company && f.cards[0].company == "Wood; & Co" && f.cards[0].role == "Owner")
        var y = c; (y.id, y.key) = (x.id, x.key)
        #expect(x == y)
        let short = String(decoding: CardFile.write(all, e.document, book: b, isFull: false) { _ in nil }, as: UTF8.self)
        for s in ["NOTE", "CATEGORIES", "X-NOVRIN-FIELD", "X-NOVRIN-SOURCE", "Two"] { #expect(!short.contains(s)) }
    }
}
