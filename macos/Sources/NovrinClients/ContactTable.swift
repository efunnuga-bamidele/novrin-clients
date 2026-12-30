import AppKit
import NovrinUI
import ClientsCore
import SwiftUI

/// The list of customers. A table of AppKit, because it draws only what is seen of many thousands.
struct ContactTable: NSViewRepresentable {
    let model: ClientsModel
    let skin: Skin, accent: Color
    func makeCoordinator() -> Holder { Holder(model) }
    func makeNSView(context: Context) -> NSScrollView {
        let t = Grown(), s = Holding(), h = context.coordinator
        for (id, title, width, least) in [("name", "Customer", 200.0, 120.0), ("heard", "Last heard", 92, 80), ("next", "Next", 92, 80)] {
            let c = NSTableColumn(identifier: .init(id))
            c.headerCell = Heading(textCell: title)
            (c.width, c.minWidth) = (width, least)
            c.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: id != "heard")
            t.addTableColumn(c)
        }
        (t.style, t.rowHeight, t.backgroundColor, t.usesAlternatingRowBackgroundColors) = (.plain, 28, .clear, false)
        (t.allowsEmptySelection, t.allowsMultipleSelection, t.columnAutoresizingStyle, t.gridStyleMask) = (true, false, .uniformColumnAutoresizingStyle, [])
        t.headerView = Head(frame: NSRect(x: 0, y: 0, width: 400, height: 28))
        (t.dataSource, t.delegate, t.target, t.doubleAction) = (h, h, h, #selector(Holder.open))
        t.setAccessibilityLabel("Customers")
        t.onReturn = { [weak h] in h?.open() }
        (s.documentView, s.hasVerticalScroller, s.drawsBackground, s.autohidesScrollers) = (t, true, false, true)
        t.cornerView = NSView()
        t.intercellSpacing = NSSize(width: 8, height: 2)
        h.table = t
        return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) {
        let h = context.coordinator
        guard let t = h.table else { return }
        s.appearance = NSAppearance(named: skin.isLight ? .aqua : .darkAqua)
        let isNew = h.revision != model.editor.revision || h.isLight != skin.isLight || h.today != model.today
        (h.revision, h.isLight, h.today, h.ink, h.soft, h.alarm) = (model.editor.revision, skin.isLight, model.today, NSColor(skin.ink), NSColor(skin.soft), NSColor(skin.alarm))
        (t.headerView as? Head)?.ink = h.soft
        t.headerView?.needsDisplay = true
        h.isQuiet = true
        defer { h.isQuiet = false }
        if h.all != model.shown || isNew { h.all = model.shown; t.reloadData() }
        let sort = NSSortDescriptor(key: model.sorting.rawValue, ascending: model.isUp)
        if t.sortDescriptors.first?.key != sort.key || t.sortDescriptors.first?.ascending != sort.ascending { t.sortDescriptors = [sort] }
        let n = model.contactID.flatMap { x in h.all.firstIndex { $0.id == x } }
        if n != (t.selectedRow < 0 ? nil : t.selectedRow) {
            if let n { t.selectRowIndexes([n], byExtendingSelection: false); t.scrollRowToVisible(n) } else { t.deselectAll(nil) }
        }
    }
    /// A heading on the pane itself, without a ground of its own. It has nothing stored: the Mac copies such cells byte by byte.
    final class Heading: NSTableHeaderCell {
        override func draw(withFrame f: NSRect, in v: NSView) {
            let ink = (v as? Head)?.ink ?? .secondaryLabelColor
            let isRight = alignment == .right, table = (v as? NSTableHeaderView)?.tableView, column = table?.tableColumns.first { $0.headerCell === self }
            let sort = table?.sortDescriptors.first, arrow = sort != nil && sort?.key == column?.identifier.rawValue ? (sort!.ascending ? " ↑" : " ↓") : ""
            let t = NSAttributedString(string: stringValue + arrow, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: arrow.isEmpty ? .medium : .bold), .foregroundColor: ink]), w = t.size()
            t.draw(at: NSPoint(x: isRight ? f.maxX - w.width - 8 : f.minX + 8, y: f.midY - w.height / 2))
            ink.withAlphaComponent(0.35).setFill()
            NSRect(x: f.minX, y: f.maxY - 1, width: f.width, height: 1).fill()
        }
        override func highlight(_ flag: Bool, withFrame f: NSRect, in v: NSView) { draw(withFrame: f, in: v) }
        override func drawSortIndicator(withFrame f: NSRect, in v: NSView, ascending: Bool, priority: Int) {}
    }
    /// The header without the ground that the Mac draws.
    final class Head: NSTableHeaderView {
        var ink = NSColor.secondaryLabelColor
        override func draw(_ r: NSRect) {
            for n in 0..<numberOfColumns where headerRect(ofColumn: n).intersects(r) { tableView?.tableColumns[n].headerCell.draw(withFrame: headerRect(ofColumn: n), in: self) }
        }
        private var numberOfColumns: Int { tableView?.numberOfColumns ?? 0 }
        override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); (superview as? NSClipView)?.drawsBackground = false }
    }
    /// The columns fill the width again when it has changed, also when a scroll bar takes some of it.
    final class Holding: NSScrollView {
        private var wide: CGFloat = 0
        override func tile() {
            super.tile()
            // The header has no ground of its own, so the rows end below it instead of passing behind it
            if let head = (documentView as? NSTableView)?.headerView?.superview {
                contentView.automaticallyAdjustsContentInsets = false
                contentView.contentInsets = NSEdgeInsets()
                let f = NSRect(x: contentView.frame.minX, y: head.frame.maxY, width: contentView.frame.width, height: max(0, bounds.height - head.frame.maxY))
                if contentView.frame != f { contentView.frame = f }
            }
            guard contentSize.width != wide else { return }
            wide = contentSize.width
            (documentView as? NSTableView)?.sizeToFit()
        }
    }
    final class Grown: NSTableView {
        var onReturn: (() -> Void)?
        override func keyDown(with e: NSEvent) { if e.keyCode == 36 || e.keyCode == 76 { onReturn?() } else { super.keyDown(with: e) } }
    }
    @MainActor final class Holder: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        let model: ClientsModel
        weak var table: Grown?
        var all: [Book.Hit] = [], revision = -1, today: Day?, isLight = false, isQuiet = false
        var ink = NSColor.labelColor, soft = NSColor.secondaryLabelColor, alarm = NSColor.systemOrange
        init(_ m: ClientsModel) { model = m }
        func numberOfRows(in tableView: NSTableView) -> Int { all.count }
        private func text(_ column: String, _ c: Contact, _ hit: Book.Hit) -> NSAttributedString {
            func plain(_ t: String, _ colour: NSColor) -> NSAttributedString { NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 12.5), .foregroundColor: colour]) }
            switch column {
            case "name":
                let s = NSMutableAttributedString(string: c.display, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: ink])
                let more = hit.inHistory ? "in the history" : c.kind == .person ? model.book.company(c.id)?.name ?? "" : ""
                if !more.isEmpty { s.append(plain("  " + more, soft)) }
                return s
            case "heard": return plain(model.book.lastHeard(c.id).map { model.near($0) } ?? "never", soft)
            default:
                guard let f = model.book.nextFollowUp(c.id) else { return plain("", soft) }
                return plain(model.near(f.day), f.day < model.today ? alarm : ink)
            }
        }
        func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
            guard let column, all.indices.contains(row), let c = model.document.contacts[id: all[row].id] else { return nil }
            let cell = t.makeView(withIdentifier: column.identifier, owner: nil) as? NSTableCellView ?? {
                let cell = NSTableCellView(), f = NSTextField(labelWithString: "")
                cell.identifier = column.identifier
                f.translatesAutoresizingMaskIntoConstraints = false
                f.lineBreakMode = .byTruncatingTail
                cell.addSubview(f); cell.textField = f
                NSLayoutConstraint.activate([f.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4), f.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4), f.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
                return cell
            }()
            let t = NSMutableAttributedString(attributedString: text(column.identifier.rawValue, c, all[row]))
            // A text with its own looks forgets how the field cuts it
            let line = NSMutableParagraphStyle()
            line.lineBreakMode = .byTruncatingTail
            t.addAttribute(.paragraphStyle, value: line, range: NSRange(location: 0, length: t.length))
            cell.textField?.maximumNumberOfLines = 1
            cell.textField?.attributedStringValue = t
            cell.toolTip = t.string
            return cell
        }
        func tableView(_ t: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { let v = Line(); v.isLight = isLight; return v }
        func tableViewSelectionDidChange(_ n: Notification) {
            guard !isQuiet, let t = table else { return }
            model.contactID = all.indices.contains(t.selectedRow) ? all[t.selectedRow].id : nil
        }
        func tableView(_ t: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) {
            guard !isQuiet, let s = t.sortDescriptors.first, let k = s.key.flatMap(Book.Sorting.init(rawValue:)) else { return }
            (model.sorting, model.isUp) = (k, s.ascending)
        }
        @objc func open() { if let c = model.contact, model.sheet == nil { model.sheet = .contact(c, link: 0) } }
        /// A quiet line under each row, and the chosen one in the ink of the page.
        final class Line: NSTableRowView {
            var isLight = false
            override var isEmphasized: Bool { get { false } set {} }
            override func drawSelection(in r: NSRect) { (isLight ? NSColor.black.withAlphaComponent(0.09) : .white.withAlphaComponent(0.18)).setFill(); NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 7, yRadius: 7).fill() }
            override func drawSeparator(in r: NSRect) {}
            override func drawBackground(in r: NSRect) { (isLight ? NSColor.black.withAlphaComponent(0.06) : .white.withAlphaComponent(0.09)).setFill(); NSRect(x: 4, y: bounds.maxY - 1, width: bounds.width - 8, height: 1).fill() }
        }
    }
}
