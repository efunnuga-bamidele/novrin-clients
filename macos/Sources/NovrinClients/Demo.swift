#if DEBUG
import AppKit
import NovrinKit
import ClientsCore

/// `NOVRIN_DEMO=1`, a picture or the self-test: invented data in a folder of its own. Nothing real is shown or touched.
@MainActor enum Demo {
    private static let e = ProcessInfo.processInfo.environment
    static let folder: AppFolder? = {
        if let own = SelfTest.folder { return AppFolder(url: own.appendingPathComponent("data", isDirectory: true)) }
        guard e["NOVRIN_DEMO"] != nil || e["NOVRIN_SNAPSHOT"] != nil else { return nil }
        return AppFolder(url: FileManager.default.temporaryDirectory.appendingPathComponent("novrin-clients-demo-\(getpid())", isDirectory: true))
    }()
    /// Only ever the folder made above.
    static func cleanUp() { if SelfTest.folder == nil, let f = folder?.url, f.lastPathComponent.hasPrefix("novrin-clients-demo-") { try? FileManager.default.removeItem(at: f) } }
    /// Always the same moment: 30 December 2026, 10:15. What would be opened in another program is only written down.
    static let world = World(now: { Date(timeIntervalSince1970: 1_798_622_100) }, zone: { TimeZone(identifier: "Europe/Berlin")! }, open: { opened.append($0); return true })
    static var opened: [URL] = []
    /// A drawn sheet and a drawn picture, both invented.
    static func sheet() -> Data {
        let d = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let c = CGContext(consumer: CGDataConsumer(data: d)!, mediaBox: &box, nil)!
        for page in 1...3 {
            c.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            ("Invented drawing, page \(page)" as NSString).draw(at: CGPoint(x: 60, y: 760), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 20)])
            ((page == 2 ? "Seat height 460 mm, oak, oiled" : "Chair for the Café Morgenrot") as NSString).draw(at: CGPoint(x: 60, y: 720), withAttributes: [.font: NSFont.systemFont(ofSize: 13)])
            NSGraphicsContext.restoreGraphicsState()
            if page == 1 { c.setURL(URL(string: "https://morgenrot.example/chairs")! as CFURL, for: CGRect(x: 60, y: 600, width: 200, height: 30)) }
            c.endPDFPage()
        }
        c.closePDF()
        return d as Data
    }
    static func picture() -> Data {
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 500, pixelsHigh: 500, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
        NSColor(red: 0.95, green: 0.78, blue: 0.55, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 500, height: 500).fill()
        NSColor(red: 0.42, green: 0.23, blue: 0.14, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 130, y: 120, width: 200, height: 170), xRadius: 40, yRadius: 40).fill()
        NSBezierPath(ovalIn: NSRect(x: 90, y: 80, width: 280, height: 40)).fill()
        let h = NSBezierPath(ovalIn: NSRect(x: 300, y: 160, width: 90, height: 90)); h.lineWidth = 22; NSColor(red: 0.42, green: 0.23, blue: 0.14, alpha: 1).setStroke(); h.stroke()
        NSGraphicsContext.restoreGraphicsState()
        return r.representation(using: .png, properties: [:])!
    }
    static func fill(_ own: AppFolder) {
        let scene = e["NOVRIN_SCENE"] ?? "", file = own.file("clients.json")
        try! own.create()
        guard !FileManager.default.fileExists(atPath: file.path), scene != "first" else { return }
        var ed = try! Editor(Sample.document()), points = Int.max
        let k = Keeper(folder: own.url), pdf = sheet(), (small, data) = try! Attachments.picture(picture(), name: "Café", points: &points)
        let a = Attachment(name: "Chair, drawing.pdf", file: Attachments.name(pdf), bytes: pdf.count), text = Data("Chairs: eight, oak, oiled.\nDelivery to the back door.\n".utf8), t = Attachment(name: "Notes.txt", file: Attachments.name(text), bytes: text.count)
        try! k.put(pdf, as: a.file); try! k.put(data, as: small.file); try! k.put(text, as: t.file)
        let cafe = ed.document.contacts.first { $0.name.hasPrefix("Café") }!.id, mira = ed.document.contacts.first { $0.first == "Mira" }!.id
        try! ed.edit(cafe, "Add") { ($0.files, $0.picture) = ([a, t], small) }
        try! ed.edit(mira, "Add") { $0.files = [a] }
        try! ed.note { $0.saved = [SavedCopy("Novrin Clients 2026-11-30.zip", Day(2026, 11, 30)!)] }
        let whole = try! FileFormat.encode(ed.document)
        switch scene {
        case "damaged": try! Data("{\"format\":\"novrin-clients\",\"version\":1,\"contacts\":[".utf8).write(to: file)
        case "many": try! FileFormat.encode(Sample.many(20_000, entries: 200_000)).write(to: file)
        default: try! whole.write(to: file)
        }
        if ["damaged", "settings"].contains(scene) {
            try! own.folder("Earlier versions").create()
            for s in ["2026-12-29 08.12.40", "2026-12-28 17.03.09"] { try! whole.write(to: own.file("Earlier versions/clients \(s).json")) }
        }
    }
    static let table = "First name;Surname;Company;E-mail;Mobile;Town;Birthday;Shoe size\nMira;Sommer;Café Morgenrot;mira@sommer.example;+49 1555 550999;Lindental;03/04/1984;38\nOskar;Lang;Lang Metalwork;oskar@lang.example;+49 1555 550222;Oberau;17/05/1970;44\nPia;Neu;;pia@neu.example;;Lindental;;\n;;;nobody@nowhere.example;;;;\n"
}

/// `NOVRIN_SNAPSHOT=out.png` draws the window with invented data into a file and quits, without showing it.
/// `NOVRIN_SCENE` names the page, `NOVRIN_SIZE` is `1200x740` or `smallest`, `NOVRIN_LOOK` is `light` or `dark`, `NOVRIN_SCROLL` how far down.
@MainActor enum Snapshot {
    static func runIfAsked(_ app: AppDelegate) -> Bool {
        let e = ProcessInfo.processInfo.environment
        guard let path = e["NOVRIN_SNAPSHOT"] else { return false }
        Task {
            let m = app.model, w = app.window
            w.setFrameAutosaveName("")
            let size: [Double] = e["NOVRIN_SIZE"] == "smallest" ? [Double(w.contentMinSize.width), Double(w.contentMinSize.height)] : (e["NOVRIN_SIZE"] ?? "1280x860").split(separator: "x").compactMap { Double($0) }
            w.setContentSize(NSSize(width: size[0], height: size[1]))
            w.alphaValue = 0
            w.ignoresMouseEvents = true
            w.orderFrontRegardless()
            let scene = e["NOVRIN_SCENE"] ?? "today"
            while m.isLoading || m.isBusy { try? await Task.sleep(for: .milliseconds(20)) }
            let d = m.document
            func who(_ n: String) -> ID { d.contacts.first { $0.display.contains(n) }?.id ?? 0 }
            @MainActor func here(_ s: ClientsModel.Sheet) { m.section = .customers; m.sheet = s }
            if let s = Section(rawValue: scene) { m.section = s }
            m.contactID = scene == "many" ? d.contacts.first?.id : who("Café")
            switch scene {
            case "many": m.section = .customers; m.query = "ta"
            case "search": m.section = .customers; m.query = "window"; m.contactID = who("Mira")
            case "person": m.section = .customers; m.contactID = who("Mira")
            case "none": m.section = .customers; m.contactID = nil
            case "newperson": here(.contact(Contact(.person, since: m.today), link: who("Café")))
            case "contact": here(.contact(d.contacts[id: who("Ines")]!, link: 0))
            case "entry": m.writeDown()
            case "entry2": here(.entry(Entry(contact: who("Mira"), .call, at: m.now, "")))
            case "follow": m.sheet = .followUp(m.book.followUps(who("Café")).first { $0.repeats != nil }!)
            case "later": m.sheet = .later(m.book.open[0].id)
            case "deal": m.section = .work; m.sheet = .deal(d.deals.first!)
            case "steps": m.section = .work; m.sheet = .steps
            case "link": here(.link(who("Mira")))
            case "doubles": m.section = .files; await m.lookForDoubles()
            case "merge": m.section = .files; let x = d.contacts.filter { $0.display == "Tom Berger" }.map(\.id); m.sheet = .merge(x[0], x[1])
            case "remove": here(.remove(who("Mira")))
            case "erase": here(.erase(who("Mira")))
            case "erased": m.section = .customers; m.erase(who("Mira"), isAlso: true)
            case "pass": here(.pass(who("Mira")))
            case "restore": m.section = .settings; m.sheet = .restore(.init(name: "“Novrin Clients 2026-12-01.zip”", document: d))
            case "bring":
                m.section = .files
                let u = FileManager.default.temporaryDirectory.appendingPathComponent("customers \(getpid()).csv")
                try! Data(Demo.table.utf8).write(to: u)
                m.bring(u)
                for _ in 0..<150 where m.sheet == nil { try? await Task.sleep(for: .milliseconds(20)) }
                try? FileManager.default.removeItem(at: u)
            case "paper": try! Paper(who("Mira"), m, withPrivate: true, withHistory: true)!.pdf().write(to: URL(fileURLWithPath: path)); Demo.cleanUp(); exit(0)
            default: break
            }
            try? await Task.sleep(for: .seconds(scene == "many" ? 3 : 0.9))
            if let y = e["NOVRIN_SCROLL"].flatMap(Double.init) {
                @MainActor func all(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
                if let s = all((w.attachedSheet ?? w).contentView!).last(where: { !($0.documentView is NSTableView) && ($0.documentView?.frame.height ?? 0) > $0.frame.height + 40 }) { s.contentView.scroll(to: NSPoint(x: 0, y: y)); s.reflectScrolledClipView(s.contentView) }
                try? await Task.sleep(for: .seconds(0.4))
            }
            write(w.attachedSheet ?? w, to: path)
            Demo.cleanUp()
            exit(0)
        }
        return true
    }
    static func write(_ window: NSWindow, to path: String) {
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
#endif
