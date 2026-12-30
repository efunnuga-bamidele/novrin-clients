import ClientsCore
import NovrinUI
import SwiftUI

struct TodayPage: View {
    let model: ClientsModel
    var body: some View {
        let t = model.today, open = model.book.open, late = open.filter { $0.day < t }, now = open.filter { $0.day == t }, soon = open.filter { $0.day > t && $0.day <= t.adding(days: 14) }
        let yearly = model.book.yearly(today: t, days: 30), passed = model.document.deals.filter { d in (d.expected.map { $0 < t } ?? false) && model.document.step(d.step)?.kind == .open }.sorted { $0.expected! < $1.expected! }
        Scroll(title: "\(["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][((t.number + 3) % 7 + 7) % 7]), \(Style.words(t))", note: late.isEmpty && now.isEmpty ? "Nothing is due today." : [late.isEmpty ? nil : "\(late.count) late", now.isEmpty ? nil : "\(now.count) for today"].compactMap(\.self).joined(separator: ", ")) {
            if !late.isEmpty { Pane(title: "Late") { Longer(all: late) { FollowRow(model: model, f: $0) } } }
            Pane(title: "Today") {
                if now.isEmpty { Note("Nothing for today.") }
                Longer(all: now) { FollowRow(model: model, f: $0) }
                HStack(spacing: 8) { Button("Write Down…") { model.writeDown() }.help("⌘E"); Button("New Follow-Up…") { model.plan() }.help("⌘T") }.modifier(PaneButton())
            }
            if !soon.isEmpty { Pane(title: "The next 14 days") { Longer(all: soon) { FollowRow(model: model, f: $0) } } }
            if !yearly.isEmpty { Pane(title: "Birthdays and other yearly days") { Longer(all: yearly) { YearlyRow(model: model, y: $0) } } }
            if !passed.isEmpty { Pane(title: "Work whose day has passed") { Longer(all: passed) { d in
                HStack(spacing: 10) {
                    Text(verbatim: d.title).lineLimit(1)
                    WhoButton(model: model, id: d.contact)
                    Spacer()
                    Note(d.expected.map { "expected \(model.day($0))" } ?? "")
                    Button("Change…") { model.sheet = .deal(d) }.modifier(PaneButton()).accessibilityLabel("Change \(d.title)")
                }
                .font(.system(size: 13.5))
            } } }
            if let last = open.first(where: { $0.day > t.adding(days: 14) }) { Note("After that: \(last.text), \(model.document.name(last.contact)), \(model.day(last.day)).").environment(\.skin, .dark) }
        }
    }
}
struct YearlyRow: View {
    let model: ClientsModel, y: Book.Coming
    var body: some View {
        HStack(spacing: 10) {
            Text(verbatim: y.what.label).lineLimit(1)
            WhoButton(model: model, id: y.contact)
            if let n = y.what.years(on: y.day) { Note("\(n) \(n == 1 ? "year" : "years")") }
            Spacer()
            Note("\(model.weekday(y.day)), \(model.day(y.day))" + (y.day <= model.today.adding(days: 60) ? ", \(model.near(y.day))" : ""))
        }
        .font(.system(size: 13.5)).frame(minHeight: 26)
    }
}
/// The name of a customer that leads to them.
struct WhoButton: View {
    let model: ClientsModel, id: ID
    @Environment(\.skin) private var skin
    @Environment(\.palette) private var palette
    var body: some View {
        let n = model.document.name(id)
        Button { model.go(id) } label: { Text(verbatim: n).fontWeight(.medium).foregroundStyle(skin.accent(palette)).lineLimit(1) }.buttonStyle(.plain).accessibilityLabel("Show \(n)").help("Show \(n)")
    }
}
/// One thing to do, with its mark, its day and what else can be done with it.
struct FollowRow: View {
    let model: ClientsModel, f: FollowUp
    var showsName = true
    @Environment(\.skin) private var skin
    var body: some View {
        let isLate = f.day < model.today
        HStack(spacing: 10) {
            Button { model.finish(f) } label: { Image(systemName: "circle").font(.system(size: 17)).foregroundStyle(isLate ? skin.alarm : skin.soft).frame(width: 26, height: 26).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Done: \(f.text)").help("Done")
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: f.text).font(.system(size: 13.5)).lineLimit(2)
                HStack(spacing: 6) {
                    if showsName { WhoButton(model: model, id: f.contact).font(.system(size: 12.5)) }
                    if let r = f.repeats { Note(r.words) }
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                Text(verbatim: "\(model.weekday(f.day)), \(model.day(f.day))").font(.system(size: 12.5)).foregroundStyle(skin.soft)
                if isLate { Text(verbatim: model.late(f.day)).font(.system(size: 12, weight: .semibold)).foregroundStyle(skin.alarm) }
            }
            Menu("Later") {
                ForEach([("Tomorrow", 1), ("In 3 Days", 3), ("In a Week", 7), ("In 2 Weeks", 14)], id: \.1) { x in Button(x.0) { model.postpone(f, to: model.today.adding(days: x.1)) } }
                Button("In a Month") { model.postpone(f, to: model.today.adding(months: 1)) }
                Divider()
                Button("Another Day…") { model.sheet = .later(f.id) }
            }
            .menuStyle(.button).buttonStyle(.bordered).controlSize(.small).fixedSize().accessibilityLabel("Later: \(f.text)")
            Menu {
                Button("Change…") { model.sheet = .followUp(f) }
                if f.repeats != nil { Button("Done, and Not Again") { model.finish(f, stop: true) } }
                Divider()
                Button("Remove") { model.attempt("Follow-up removed") { try $0.remove(followUp: f.id) } }
            } label: { Image(systemName: "ellipsis.circle").accessibilityHidden(true) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("More: \(f.text)")
        }
        .frame(minHeight: 34).overlay(alignment: .bottom) { Rectangle().fill(skin.faint).frame(height: 1).offset(y: 5) }
    }
}
struct TouchPage: View {
    let model: ClientsModel
    var body: some View {
        let all = model.book.quiet(today: model.today), yearly = model.book.yearly(today: model.today, days: 365), n = model.document.settings.quiet
        Scroll(title: "In Touch", note: "Who has not been heard from for long, and the yearly days.") {
            Pane(title: "Not heard from") {
                if all.isEmpty { Note(n == 0 ? "This is switched off." : "You have heard from everybody within their time.") }
                Longer(all: all) { q in
                    HStack(spacing: 10) {
                        WhoButton(model: model, id: q.id).font(.system(size: 13.5))
                        if let f = model.book.nextFollowUp(q.id) { Note("Planned: \(f.text), \(model.near(f.day))").lineLimit(1) }
                        Spacer(minLength: 8)
                        Note(q.last.map { "last \(model.day($0)), \(q.days) days ago" } ?? "never, added \(q.days) days ago")
                        HStack(spacing: 6) { Button("Write Down…") { model.writeDown(q.id) }; Button("Follow-Up…") { model.plan(q.id) } }.modifier(PaneButton())
                    }
                    .frame(minHeight: 34)
                }
                Note("A call, visit, message, letter or job counts, a note does not. For a company also those with its people.")
                SettingLine(title: "When somebody comes on this list", note: "For one customer it can be set differently, in their form.") {
                    Choice("When somebody comes on this list", Set(ClientsModel.quiets + [n]).sorted().map { ($0, ClientsModel.quiet($0)) }, n) { x in model.attempt { try $0.change("Change Settings") { $0.settings.quiet = x } } }.fixedSize()
                }
            }
            Pane(title: "Yearly days in the next 12 months") {
                if yearly.isEmpty { Note("Birthdays and other days are written in the form of a customer.") }
                Longer(all: yearly) { YearlyRow(model: model, y: $0) }
            }
        }
    }
}
