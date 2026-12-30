import ClientsCore
import NovrinUI
import SwiftUI

struct WorkPage: View {
    let model: ClientsModel
    var body: some View {
        let steps = model.document.steps, board = model.book.board(), open = model.document.deals.filter { model.document.step($0.step)?.kind == .open }
        VStack(spacing: 12) {
            PageHead("Work", note: open.isEmpty ? "What was asked for, offered, won and lost." : "Open: \(model.sum(open))")
            HStack(spacing: 8) { Button("New Work…") { model.offer() }.buttonStyle(MainButton()).help("⌘D"); Button("Steps…") { model.sheet = .steps }.buttonStyle(.chip); Spacer(); Text("Drag a card, or use its menu.").font(.system(size: 12.5)).foregroundStyle(Tone.secondary) }.padding(.horizontal, 24)
            GeometryReader { g in
                let wide = max(230, (g.size.width - 48 - CGFloat(steps.count - 1) * 12) / CGFloat(max(steps.count, 1)))
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 12) { ForEach(steps) { s in Column(model: model, step: s, all: board[s.id] ?? []).frame(width: wide) } }.padding(.horizontal, 24).frame(height: max(100, g.size.height - 20))
                }
            }
        }
    }
}
extension ClientsModel {
    /// For each currency by itself, and how many have no value.
    func sum(_ all: [Deal]) -> String {
        let t = Book.total(all)
        return (t.sums.map { money($0.sum, $0.currency) } + (t.without > 0 ? ["\(t.without) without a value"] : [])).joined(separator: " · ")
    }
}
private struct Column: View {
    let model: ClientsModel, step: Step, all: [Deal]
    @State private var isOver = false
    @Environment(\.skin) private var skin
    var body: some View {
        Pane {
            VStack(alignment: .leading, spacing: 3) {
                HStack { Text(verbatim: step.name).font(.system(size: 14.5, weight: .semibold)).lineLimit(1).accessibilityAddTraits(.isHeader); Spacer(); Note("\(all.count)") }
                Note(all.isEmpty ? "Nothing here" : model.sum(all))
            }
            GeometryReader { g in
                ScrollView { LazyVStack(spacing: 8) { Longer(all: all) { Card(model: model, d: $0) } }.frame(width: max(100, g.size.width)).frame(maxWidth: .infinity, alignment: .leading) }.scrollIndicators(.never)
            }
        }
        .frame(maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(skin.ink.opacity(isOver ? 0.6 : 0), lineWidth: 2))
        .dropDestination(for: String.self) { x, _ in
            guard let id = x.first.flatMap({ $0.hasPrefix("novrin-work ") ? Int($0.dropFirst(12)) : nil }), let d = model.document.deals[id: id], d.step != step.id else { return false }
            model.move(d, to: step)
            return true
        } isTargeted: { isOver = $0 }
    }
}
extension ClientsModel {
    func move(_ d: Deal, to s: Step) { let t = today; attempt("“\(d.title)” is now in \(s.name)") { try $0.move(deal: d.id, to: s.id, today: t) } }
}
private struct Card: View {
    let model: ClientsModel, d: Deal
    @Environment(\.skin) private var skin
    var body: some View {
        let isOpen = model.document.step(d.step)?.kind == .open
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 6) {
                Text(verbatim: d.title).font(.system(size: 13.5, weight: .medium)).lineLimit(3)
                Spacer(minLength: 0)
                Menu {
                    ForEach(model.document.steps.filter { $0.id != d.step }) { s in Button("Move to \(s.name)") { model.move(d, to: s) } }
                    Divider()
                    Button("Change…") { model.sheet = .deal(d) }
                    Button("Remove") { model.attempt("Work removed") { try $0.remove(deal: d.id) } }
                } label: { Image(systemName: "ellipsis.circle").accessibilityHidden(true) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("More: \(d.title)")
            }
            WhoButton(model: model, id: d.contact).font(.system(size: 12.5))
            if let v = d.value { Text(verbatim: model.money(v, d.currency)).font(.system(size: 13)).monospacedDigit() } else { Note("No value yet") }
            if let c = d.closed { Note(model.day(c)) } else if isOpen, let e = d.expected { Text(verbatim: "Expected \(model.day(e))").font(.system(size: 12)).foregroundStyle(e < model.today ? skin.alarm : skin.soft) }
        }
        .padding(11).frame(maxWidth: .infinity, alignment: .leading).background(skin.ink.opacity(0.06), in: .rect(cornerRadius: 11)).contentShape(.rect)
        .onTapGesture(count: 2) { model.sheet = .deal(d) }
        .draggable("novrin-work \(d.id)")
    }
}
