import AppKit
import ClientsCore

/// One customer on paper: always black on white, over as many pages as it needs.
struct Paper {
    enum Block {
        case title(String), head(String), text(String), space(CGFloat)
        /// A name, and what belongs to it beside it.
        case row(String, String)
    }
    var blocks: [Block] = [], fileName: String

    @MainActor init?(_ id: ID, _ m: ClientsModel, withPrivate: Bool, withHistory: Bool) {
        let d = m.document, b = m.book
        guard let c = d.contacts[id: id] else { return nil }
        fileName = Attachments.fileName(c.display)
        blocks = [.title(c.display)]
        if let k = b.company(id), c.kind == .person { blocks.append(.text([k.role, k.name].filter { !$0.isEmpty }.joined(separator: ", "))) }
        blocks.append(.space(6))
        func row(_ n: String, _ t: String) { if !t.isEmpty { blocks.append(.row(n, t)) } }
        for x in c.phones { row(x.label.isEmpty ? "Telephone" : "Telephone, \(x.label)", x.text) }
        for x in c.emails { row(x.label.isEmpty ? "E-mail" : "E-mail, \(x.label)", x.text) }
        for x in c.webs { row(x.label.isEmpty ? "Web" : "Web, \(x.label)", x.text) }
        for a in c.addresses { row(a.label.isEmpty ? "Address" : "Address, \(a.label)", a.lines.joined(separator: "\n")) }
        for y in c.dates { row(y.label, m.words(y)) }
        if withPrivate {
            for f in c.fields { row(f.name, f.text) }
            row("Tags", c.tags.joined(separator: ", ")); row("How they came", c.source); row("Added on", m.day(c.since)); row("Note", c.note)
            row("Files", c.files.map(\.name).joined(separator: "\n"))
            let links = b.links(id)
            if !links.isEmpty { blocks.append(.head("Belongs with")); for l in links { row(d.name(l.other(id)), l.role.isEmpty ? "linked, without a role" : "\(d.name(l.from)): \(l.role)") } }
        }
        if withHistory {
            let f = b.followUps(id), open = f.filter { $0.done == nil }, done = f.filter { $0.done != nil }, work = b.deals(id), all = b.entries(id)
            if !open.isEmpty { blocks.append(.head("To do")); for x in open { row(m.day(x.day), x.text + (x.repeats.map { " (\($0.words))" } ?? "")) } }
            if !work.isEmpty { blocks.append(.head("Work")); for x in work { row(d.step(x.step)?.name ?? "", [x.title, x.value.map { m.money($0, x.currency) } ?? "", x.expected.map { "expected \(m.day($0))" } ?? "", x.note].filter { !$0.isEmpty }.joined(separator: "\n")) } }
            if !all.isEmpty { blocks.append(.head("History")); for e in all { row(m.when(e.at) + "\n" + e.kind.title, e.text + (e.agreed.isEmpty ? "" : (e.text.isEmpty ? "" : "\n") + "Agreed: \(e.agreed)")) } }
            if !done.isEmpty { blocks.append(.head("Done")); for x in done { row(m.day(x.done!), x.text) } }
        }
        blocks += [.space(10), .text("Made on \(m.day(m.today)).")]
    }

    private static func font(_ size: CGFloat, _ w: NSFont.Weight = .regular) -> NSFont { .systemFont(ofSize: size, weight: w) }
    private static func write(_ s: String, _ f: NSFont, grey: Bool = false, right: Bool = false) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.alignment = right ? .right : .left
        return NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: grey ? NSColor(white: 0.35, alpha: 1) : NSColor.black, .paragraphStyle: p])
    }
    private static func height(_ a: NSAttributedString, _ w: CGFloat) -> CGFloat { ceil(a.boundingRect(with: NSSize(width: w, height: 1_000_000), options: [.usesLineFragmentOrigin, .usesFontLeading]).height) }
    struct Piece { var y: CGFloat, height: CGFloat; let draw: (CGFloat) -> Void }
    private static func plain(_ a: NSAttributedString, x: CGFloat = 0, _ w: CGFloat) -> (CGFloat, (CGFloat) -> Void) { let h = height(a, w); return (h, { y in a.draw(with: NSRect(x: x, y: y, width: w, height: h), options: [.usesLineFragmentOrigin, .usesFontLeading]) }) }
    /// A long text is cut into pieces that fit on a page, between two lines or words.
    private static func cut(_ s: String, _ f: NSFont, _ w: CGFloat, _ most: CGFloat) -> [NSAttributedString] {
        var left = s[...], out: [NSAttributedString] = []
        while true {
            let whole = write(String(left), f)
            if height(whole, w) <= most { out.append(whole); return out }
            var lo = 1, hi = min(left.count, 6_000)
            while lo < hi { let n = (lo + hi + 1) / 2; if height(write(String(left.prefix(n)), f), w) <= most { lo = n } else { hi = n - 1 } }
            var end = left.index(left.startIndex, offsetBy: lo)
            if let gap = left[..<end].lastIndex(where: \.isWhitespace), gap > left.startIndex { end = left.index(after: gap) }
            out.append(write(String(left[..<end]), f))
            left = left[end...]
        }
    }
    /// A heading never stands alone at the foot of a page.
    func pages(_ size: CGSize) -> [[Piece]] {
        var out: [[Piece]] = [[]], y: CGFloat = 0
        let w = size.width, bottom = size.height - 18, side: CGFloat = 130
        func add(_ h: CGFloat, after: CGFloat, need: CGFloat = 0, _ draw: @escaping (CGFloat) -> Void) {
            if y > 0, y + h + need > bottom { out.append([]); y = 0 }
            out[out.count - 1].append(Piece(y: y, height: h, draw: draw))
            y += h + after
        }
        for b in blocks {
            switch b {
            case .title(let t): let p = Self.plain(Self.write(t, Self.font(19, .semibold)), w); add(p.0, after: 4, p.1)
            case .head(let t): if y > 0 { y += 12 }; let p = Self.plain(Self.write(t, Self.font(12.5, .semibold)), w); add(p.0, after: 5, need: 40, p.1)
            case .text(let t): let p = Self.plain(Self.write(t, Self.font(9.5), grey: true), w); add(p.0, after: 4, p.1)
            case .space(let h): y += h
            case .row(let name, let text):
                for (n, part) in Self.cut(text, Self.font(10.5), w - side, bottom * 0.45).enumerated() {
                    let a = Self.plain(Self.write(n == 0 ? name : "", Self.font(9.5), grey: true), side - 10), t = Self.plain(part, x: side, w - side), h = max(a.0, t.0)
                    add(h + 4, after: 3) { y in
                        a.1(y); t.1(y)
                        NSColor(white: 0.87, alpha: 1).setFill()
                        NSRect(x: 0, y: y + h + 3, width: w, height: 0.5).fill()
                    }
                }
            }
        }
        return out
    }
    static func draw(_ page: [Piece], _ n: Int, of count: Int, _ size: CGSize) {
        for p in page { p.draw(p.y) }
        if count > 1 { write("Page \(n) of \(count)", font(8), grey: true, right: true).draw(with: NSRect(x: 0, y: size.height - 12, width: size.width, height: 12), options: [.usesLineFragmentOrigin]) }
    }
    /// A4, with nothing about the user or the Mac in it.
    func pdf() -> Data {
        let paper = CGSize(width: 595, height: 842), edge: CGFloat = 42, room = CGSize(width: paper.width - edge * 2, height: paper.height - edge * 2), out = NSMutableData(), all = pages(room)
        var box = CGRect(origin: .zero, size: paper)
        guard let to = CGDataConsumer(data: out), let c = CGContext(consumer: to, mediaBox: &box, [kCGPDFContextTitle: fileName, kCGPDFContextCreator: "Novrin Clients"] as CFDictionary) else { return Data() }
        for (n, p) in all.enumerated() {
            c.beginPDFPage(nil)
            c.setFillColor(.white)
            c.fill(box)
            c.translateBy(x: edge, y: paper.height - edge)
            c.scaleBy(x: 1, y: -1)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
            Self.draw(p, n + 1, of: all.count, room)
            NSGraphicsContext.restoreGraphicsState()
            c.endPDFPage()
        }
        c.closePDF()
        return out as Data
    }
    @MainActor func operation(_ info: NSPrintInfo = NSPrintInfo.shared.copy() as! NSPrintInfo) -> NSPrintOperation {
        for side in [\NSPrintInfo.leftMargin, \.rightMargin, \.topMargin, \.bottomMargin] { info[keyPath: side] = 42 }
        (info.horizontalPagination, info.verticalPagination) = (.clip, .clip)
        let o = NSPrintOperation(view: PaperView(self, info), printInfo: info)
        o.jobTitle = fileName
        o.printPanel.options.formUnion([.showsOrientation, .showsPaperSize, .showsPageRange, .showsPreview])
        return o
    }
    private final class PaperView: NSView {
        let report: Paper
        var room: CGSize, all: [[Piece]]
        private static func room(_ i: NSPrintInfo) -> CGSize { CGSize(width: max(200, i.paperSize.width - i.leftMargin - i.rightMargin), height: max(200, i.paperSize.height - i.topMargin - i.bottomMargin)) }
        init(_ r: Paper, _ i: NSPrintInfo) {
            (report, room) = (r, Self.room(i))
            all = r.pages(room)
            super.init(frame: NSRect(x: 0, y: 0, width: room.width, height: room.height * CGFloat(all.count)))
        }
        required init?(coder: NSCoder) { fatalError("not used") }
        override var isFlipped: Bool { true }
        override func knowsPageRange(_ range: NSRangePointer) -> Bool {
            // The paper may be changed in the print window
            if let i = NSPrintOperation.current?.printInfo { let new = Self.room(i); if new != room { room = new; all = report.pages(new); setFrameSize(NSSize(width: room.width, height: room.height * CGFloat(all.count))) } }
            range.pointee = NSRange(location: 1, length: all.count)
            return true
        }
        override func rectForPage(_ page: Int) -> NSRect { NSRect(x: 0, y: room.height * CGFloat(page - 1), width: room.width, height: room.height) }
        override func draw(_ dirty: NSRect) {
            guard let c = NSGraphicsContext.current?.cgContext else { return }
            for n in all.indices where rectForPage(n + 1).insetBy(dx: 1, dy: 1).intersects(dirty) {
                c.saveGState()
                c.translateBy(x: 0, y: rectForPage(n + 1).minY)
                Paper.draw(all[n], n + 1, of: all.count, room)
                c.restoreGState()
            }
        }
    }
}
