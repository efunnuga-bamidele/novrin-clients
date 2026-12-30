import ClientsCore
import NovrinUI
import SwiftUI

// MARK: A customer

struct ContactForm: View {
    let model: ClientsModel, old: Contact
    @State private var c: Contact
    @State private var phones: [Line]
    @State private var emails: [Line]
    @State private var webs: [Line]
    @State private var fields: [Line]
    @State private var places: [Place]
    @State private var dates: [Yearday]
    @State private var tags: String
    @State private var company: ID
    @State private var role = ""
    fileprivate struct Line: Identifiable, Equatable { let id = UUID(); var label: String, text: String; static func == (a: Line, b: Line) -> Bool { a.label == b.label && a.text == b.text } }
    fileprivate struct Place: Identifiable, Equatable { let id = UUID(); var a: Address; static func == (a: Place, b: Place) -> Bool { a.a == b.a } }
    fileprivate struct Yearday: Identifiable, Equatable { let id = UUID(); var label: String, day: Int?, month: Int, year: Int?; static func == (a: Yearday, b: Yearday) -> Bool { a.label == b.label && a.day == b.day && a.month == b.month && a.year == b.year } }
    private let start: ([Line], [Line], [Line], [Line], [Place], [Yearday], String)
    init(model: ClientsModel, old: Contact, link: ID) {
        (self.model, self.old) = (model, old)
        func lines(_ r: [Reach], _ label: String) -> [Line] { r.isEmpty ? [Line(label: label, text: "")] : r.map { Line(label: $0.label, text: $0.text) } }
        start = (lines(old.phones, old.kind == .person ? "Mobile" : "Main"), lines(old.emails, ""), old.webs.map { Line(label: $0.label, text: $0.text) }, old.fields.map { Line(label: $0.name, text: $0.text) }, old.addresses.map { Place(a: $0) }, old.dates.map { Yearday(label: $0.label, day: $0.day, month: $0.month, year: $0.year) }, old.tags.joined(separator: ", "))
        _c = State(initialValue: old); _company = State(initialValue: link)
        _phones = State(initialValue: start.0); _emails = State(initialValue: start.1); _webs = State(initialValue: start.2); _fields = State(initialValue: start.3); _places = State(initialValue: start.4); _dates = State(initialValue: start.5); _tags = State(initialValue: start.6)
    }
    private var isChanged: Bool { c != old || phones != start.0 || emails != start.1 || webs != start.2 || fields != start.3 || places != start.4 || dates != start.5 || tags != start.6 || !role.isBlank }
    private var isNamed: Bool { c.kind == .company ? !c.name.isBlank : !(c.first.isBlank && c.last.isBlank) }
    var body: some View {
        let isNew = old.id == 0
        let title = isNew ? (c.kind == .person ? "New person" : "New company") : "Change \(old.display)"
        Form(model: model, title: title, button: isNew ? "Add" : "Save", width: 580, height: 540, loss: { isChanged ? "What you typed for this customer is not saved" : nil }, isReady: { isReady }, go: save) {
            naming
            lines("Telephone", $phones, "Mobile", "+49 1555 550100")
            lines("E-mail", $emails, "", "name@place.example")
            lines("Web address", $webs, "", "place.example")
            addresses
            yearly
            more
            Labelled("Tags, with commas between them") { TextLine("Tags", $tags, example: "Regular, Hotel", most: 2_000) }
            Labelled("How they came to you") { TextLine("How they came to you", $c.source, example: "Recommended by …") }
            Labelled("Note") { TextLine("Note", $c.note, most: Limits.note, lines: 2...6) }
            HStack { Text("Name them as not heard from").font(.system(size: 13.5)); Choice("Name them as not heard from", [(nil, "As in the settings")] + Set(ClientsModel.quiets + (c.quiet.map { [$0] } ?? [])).sorted().map { ($0, ClientsModel.quiet($0)) } as [(Int?, String)], c.quiet) { c.quiet = $0 }.fixedSize() }
        }
    }
    private var isReady: Bool { isNamed && !(phones + emails + webs).contains(where: isHalf) && dates.allSatisfy { isRight($0) } && fields.allSatisfy { !$0.label.isBlank || $0.text.isBlank } }
    /// Something was written, but not where it counts. It would be lost.
    private func isHalf(_ l: Line) -> Bool { l.text.isBlank && !l.label.isBlank && !["Mobile", "Main"].contains(l.label) }
    private func isRight(_ y: Yearday) -> Bool { !y.label.isBlank && isDay(y) == true }
    /// Nil while no day is written.
    private func isDay(_ y: Yearday) -> Bool? { y.day.map { Yearly("", month: y.month, day: $0, year: y.year).isRight } }
    private func findCompany(_ q: String) -> (some: [(id: ID, text: String)], count: Int) {
        var r = model.findContacts(q, kind: .company)
        if q.isEmpty { r.some.insert((0, "None"), at: 0); r.count += 1 }
        return r
    }
    @ViewBuilder private var naming: some View {
        let isNew = old.id == 0
            if c.kind == .person {
                HStack(alignment: .top, spacing: 10) {
                    Labelled("Title") { TextLine("Title", $c.title, example: "Dr") }.frame(width: 80)
                    Labelled("First name") { TextLine("First name", $c.first, wanted: 1) }
                    Labelled("Family name") { TextLine("Family name", $c.last) }
                }
                if isNew { HStack(alignment: .top, spacing: 10) {
                    Labelled("Company, if there is one") { Finder(title: "Company", now: company == 0 ? "None" : model.longName(company), find: findCompany, choose: { company = $0 }) }
                    if company != 0 { Labelled("Role there") { TextLine("Role there", $role, example: "Owner") }.frame(width: 170) }
                } }
            } else { Labelled("Name") { TextLine("Name", $c.name, wanted: 1) } }
    }
    @ViewBuilder private var addresses: some View {
                ForEach($places) { $p in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Labelled("Address, what for") { TextLine("Address, what for", $p.a.label, example: "Home") }.frame(width: 150); Spacer(); IconButton("Remove this address", "trash") { places.removeAll { $0.id == p.id } } }
                        TextLine("Street", $p.a.street, example: "Street and number", lines: 1...3)
                        HStack(alignment: .top) { TextLine("Postcode", $p.a.postcode, example: "Postcode").frame(width: 110); TextLine("City", $p.a.city, example: "City") }
                        HStack(alignment: .top) { TextLine("Region", $p.a.region, example: "Region"); TextLine("Country", $p.a.country, example: "Country") }
                    }
                }
    }
    @ViewBuilder private var yearly: some View {
                ForEach($dates) { $y in
                    HStack(alignment: .bottom, spacing: 8) {
                        Labelled("Yearly day") { TextLine("Yearly day", $y.label) }
                        Labelled("Day") { ValueLine("Day", $y.day, range: 1...31, width: 52) }
                        Labelled("Month") { Choice("Month", Style.months.enumerated().map { ($0 + 1, $1) }, y.month) { y.month = $0 }.frame(width: 120) }
                        Labelled("Year, if known") { ValueLine("Year, if known", $y.year, range: 1000...Limits.last.year, width: 84) }
                        IconButton("Remove \(y.label)", "trash") { dates.removeAll { $0.id == y.id } }.padding(.bottom, 4)
                    }
                    if isDay(y) == false { Hint(text: "This day does not exist.") }
                }
    }
    @ViewBuilder private var more: some View {
                if !fields.isEmpty { lines("Own field", $fields, "", "") }
                Flow {
                    Button("Add an Address") { places.append(Place(a: Address(label: places.isEmpty ? (c.kind == .person ? "Home" : "Work") : ""))) }
                    if webs.isEmpty { Button("Add a Web Address") { webs.append(Line(label: "", text: "")) } }
                    if !dates.contains(where: { $0.label == Yearly.birthday }), c.kind == .person { Button("Add the Birthday") { dates.append(Yearday(label: Yearly.birthday, day: nil, month: 1, year: nil)) } }
                    Button("Add a Yearly Day") { dates.append(Yearday(label: "", day: nil, month: 1, year: nil)) }
                    if fields.isEmpty { Button("Add an Own Field") { fields.append(Line(label: "", text: "")) } }
                }
                .buttonStyle(PaperButton()).controlSize(.small)
    }
    @ViewBuilder private func lines(_ title: String, _ all: Binding<[Line]>, _ label: String, _ example: String) -> some View {
        let isField = title == "Own field"
        if !all.wrappedValue.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Note(title)
                ForEach(all) { $l in
                    let n = (all.wrappedValue.firstIndex { $0.id == l.id } ?? 0) + 1, s = n == 1 ? "" : " \(n)"
                    HStack(alignment: .top, spacing: 8) {
                        TextLine((isField ? "Name of the field" : "\(title), what for") + s, $l.label, example: isField ? "Name" : "What for").frame(width: 150)
                        TextLine(title + s, $l.text, example: example, most: isField ? Limits.text * 5 : Limits.text)
                        IconButton("Remove \(title.lowercased())\(s)", "minus.circle") { let id = l.id; all.wrappedValue.removeAll { $0.id == id } }.padding(.top, 4)
                    }
                    if !isField, isHalf(l) { Hint(text: "The second field is still empty.") }
                }
                Button("Add Another \(title)") { all.wrappedValue.append(Line(label: "", text: "")) }.buttonStyle(.plain).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.tint)
            }
        }
    }
    private func save() throws -> String? {
        var x = c
        func w(_ s: String) -> String { Words.clean(s) }
        (x.title, x.first, x.last, x.name, x.source, x.note) = (w(c.title), w(c.first), w(c.last), w(c.name), w(c.source), Words.lines(c.note))
        func reach(_ l: [Line]) -> [Reach] { l.filter { !$0.text.isBlank }.map { Reach(w($0.label), w($0.text)) } }
        (x.phones, x.emails, x.webs) = (reach(phones), reach(emails), reach(webs))
        x.fields = fields.filter { !$0.text.isBlank }.map { Field(w($0.label), Words.lines($0.text, most: Limits.text * 5)) }
        x.addresses = places.map { p in Address(label: w(p.a.label), street: Words.lines(p.a.street, most: Limits.text), postcode: w(p.a.postcode), city: w(p.a.city), region: w(p.a.region), country: w(p.a.country)) }.filter { !$0.isEmpty }
        x.dates = dates.map { Yearly(w($0.label), month: $0.month, day: $0.day!, year: $0.year) }
        var seen: Set<String> = []
        x.tags = tags.split(separator: ",").map { w(String($0)) }.filter { !$0.isEmpty && seen.insert(Words.fold($0)).inserted }
        // A picture or file that was added meanwhile stays
        if let now = model.document.contacts[id: old.id] { (x.picture, x.files) = (now.picture, now.files) }
        if old.id != 0, x == model.document.contacts[id: old.id] { return nil }
        let links = old.id == 0 && x.kind == .person && company != 0 ? [ClientsCore.Link(from: 0, to: company, role: w(role))] : []
        let id = try model.edit { try $0.put(x, links: links) } ?? 0
        if old.id == 0 { model.go(id) }
        return old.id == 0 ? "\(x.display) added" : "Saved"
    }
}
struct LinkForm: View {
    let model: ClientsModel, id: ID, old: ClientsCore.Link?
    @State private var other: ID
    @State private var role: String
    /// `id` has the role at the other.
    @State private var isFrom: Bool
    init(model: ClientsModel, id: ID, old: ClientsCore.Link?) {
        (self.model, self.id, self.old) = (model, id, old)
        _other = State(initialValue: old?.other(id) ?? 0); _role = State(initialValue: old?.role ?? "")
        _isFrom = State(initialValue: old.map { $0.from == id } ?? (model.document.contacts[id: id]?.kind == .person))
    }
    var body: some View {
        let me = model.document.name(id), them = other == 0 ? "the other" : model.document.name(other)
        Form(model: model, title: "\(me) belongs with", button: old == nil ? "Link" : "Save", loss: { role != (old?.role ?? "") ? "What you typed is not saved" : nil }, isReady: { other != 0 }, go: {
            let r = Words.clean(role)
            try model.edit { try $0.put(ClientsCore.Link(id: old?.id ?? 0, from: isFrom ? id : other, to: isFrom ? other : id, role: r)) }
            return "Linked"
        }) {
            WhoLine(model: model, title: "The other", id: $other, not: [id])
            Picker("Who has the role", selection: $isFrom) { Text(verbatim: "\(me) is …").tag(true); Text(verbatim: "\(them) is …").tag(false) }.pickerStyle(.radioGroup).labelsHidden()
            Labelled("Role, such as Owner, Partner, Sister") { TextLine("Role", $role, example: "Owner") }
            Note(role.isBlank ? "They are linked without a role." : "\(isFrom ? me : them) is \(role) of \(isFrom ? them : me).")
        }
    }
}

// MARK: History and follow-ups

/// The quick entry: who, what, and if wanted what was agreed and when to follow up.
struct EntryForm: View {
    let model: ClientsModel, old: Entry
    @State private var e: Entry
    @State private var day: Day?
    @State private var time: Int?
    @State private var next: Day?
    @State private var plan = ""
    @State private var wanted: Int
    init(model: ClientsModel, old: Entry) {
        (self.model, self.old) = (model, old)
        _e = State(initialValue: old); _day = State(initialValue: old.at.day); _time = State(initialValue: old.at.minute); _wanted = State(initialValue: old.contact == 0 ? 0 : 1)
    }
    var body: some View {
        let isNew = old.id == 0, st = model.style
        Form(model: model, title: isNew ? "Write down" : "Change the entry", button: "Save", width: 540, loss: { (isNew ? e.text != old.text || e.agreed != old.agreed || next != nil : e != old || day != old.at.day || time != old.at.minute) || !plan.isBlank ? "What you typed is not saved" : nil }, isReady: { e.contact != 0 && !(e.text.isBlank && e.agreed.isBlank) && day != nil }, go: {
            var x = e
            (x.text, x.agreed, x.at) = (Words.lines(e.text), Words.lines(e.agreed), Stamp(day!, time))
            let f = next.map { d in FollowUp(contact: x.contact, Words.clean(plan.isBlank ? (x.agreed.isEmpty ? x.text : x.agreed) : plan), day: d) }, today = model.today
            try model.edit { try $0.put(x, today: today, followUp: f) }
            return f.map { "Saved, with a follow-up on \(model.day($0.day))" } ?? "Saved"
        }) {
            WhoLine(model: model, id: $e.contact) { wanted += 1 }
            Picker("Kind", selection: $e.kind) { ForEach(Entry.Kind.allCases, id: \.self) { k in Text(k.title).tag(k) } }.pickerStyle(.segmented).labelsHidden().accessibilityLabel("Kind")
                .background { ForEach(Array(Entry.Kind.allCases.enumerated()), id: \.offset) { n, k in Button(k.title) { e.kind = k }.keyboardShortcut(KeyEquivalent(Character(String(n + 1)))).opacity(0).accessibilityHidden(true) } }
                .help("⌘1 to ⌘6")
            Labelled("What") { TextLine("What", $e.text, example: "What was it about?", most: Limits.note, lines: 2...8, wanted: wanted) }
            Labelled("What was agreed, if anything") { TextLine("Agreed", $e.agreed, most: Limits.note, lines: 1...5) }
            HStack(alignment: .top, spacing: 10) {
                Labelled("Day") { DayLine(title: "Day", day: $day, isNeeded: true) { s in Self.past(s, model) } }
                Labelled("Time, if known") { ValueLine(title: "Time", value: $time, example: "14:30", sample: "14:30", show: Stamp.clock, read: { Stamp.minute($0.trimmingCharacters(in: .whitespaces)) }) }.frame(width: 90)
                if isNew {
                    Labelled("Follow up on, if wanted") { DayLine(title: "Follow up on", day: $next, example: "3d, fri, 12 Jan") { When.read($0, today: model.today, st.days) } }
                }
            }
            if isNew, next != nil { Labelled("What to do then") { TextLine("What to do then", $plan, example: Words.clean(e.agreed.isBlank ? e.text : e.agreed, most: 80)) } }
            Note("↩ saves. ⌘1 to ⌘6 choose the kind. ⌥↩ begins a new line.")
        }
    }
    /// A day that has been: written whole, or `today`, `yesterday`, `3d` for three days ago.
    static func past(_ s: String, _ m: ClientsModel) -> Day? {
        let t = s.trimmingCharacters(in: .whitespaces).lowercased(), today = m.today
        if t == "today" { return today }
        if t == "yesterday" { return today.adding(days: -1) }
        if t.hasSuffix("d"), let n = Int(t.dropLast()), (0...40_000).contains(n) { return today.adding(days: -n) }
        guard let d = When.day(s, today: today, m.style.days), d <= today, d >= Limits.first else { return nil }
        return d
    }
}
struct FollowForm: View {
    let model: ClientsModel, old: FollowUp
    @State private var f: FollowUp
    @State private var day: Day?
    @State private var every: Int?
    @State private var unit: Repeats.Unit
    @State private var repeats: Bool
    @State private var fromDone: Bool
    @State private var wanted: Int
    init(model: ClientsModel, old: FollowUp) {
        (self.model, self.old) = (model, old)
        let r = old.repeats
        _f = State(initialValue: old); _day = State(initialValue: old.day); _every = State(initialValue: r?.every ?? 1); _unit = State(initialValue: r?.unit ?? .month); _repeats = State(initialValue: r != nil); _fromDone = State(initialValue: r?.fromDone ?? false); _wanted = State(initialValue: old.contact == 0 ? 0 : 1)
    }
    /// The series stays as it is when nothing about it was changed: 31 January goes on to 31 March.
    private func series(_ d: Day) -> Repeats? {
        guard repeats, let n = every else { return nil }
        if let r = old.repeats, r.every == n, r.unit == unit, r.fromDone == fromDone, d == old.day { return r }
        return Repeats(every: n, unit, from: d, fromDone: fromDone)
    }
    var body: some View {
        let isNew = old.id == 0, st = model.style
        Form(model: model, title: isNew ? "New follow-up" : "Change the follow-up", button: isNew ? "Add" : "Save", width: 500, loss: { (isNew ? !f.text.isBlank : f != old || day != old.day || repeats != (old.repeats != nil) || day.flatMap(series) != old.repeats) ? "What you typed is not saved" : nil }, isReady: { f.contact != 0 && !f.text.isBlank && day != nil && (!repeats || every != nil) }, go: {
            var x = f
            (x.text, x.day, x.repeats) = (Words.clean(f.text), day!, series(day!))
            try model.edit { try $0.put(x) }
            return "Follow-up on \(model.day(x.day))"
        }) {
            WhoLine(model: model, id: $f.contact) { wanted += 1 }
            Labelled("What to do") { TextLine("What to do", $f.text, example: "Call about …", wanted: wanted) }
            Labelled("When") { DayLine(title: "When", day: $day, example: "3d, 2w, fri, 12 Jan", isNeeded: true) { s in
                // One that is late may keep its day
                if let d = When.day(s, today: model.today, st.days), d == old.day { return d }
                return When.read(s, today: model.today, st.days)
            } }
            Switch("Again and again", $repeats)
            if repeats {
                HStack(spacing: 8) {
                    Text("Every").font(.system(size: 13.5)); ValueLine("Every", $every, range: 1...999, width: 60)
                    Choice("Unit", Repeats.Unit.allCases.map { ($0, $0.rawValue + (every == 1 ? "" : "s")) }, unit) { unit = $0 }.fixedSize()
                    Choice("Counted from", [(false, "on fixed days"), (true, "after it is done")], fromDone) { fromDone = $0 }.fixedSize()
                }
                if let d = day, let r = series(d) { Note(fromDone ? "The next date is counted from the day on which it is done." : "Then on " + (1...3).compactMap { k in r.date(k + (0...4_000).first { r.date($0).map { $0 >= d } ?? true }!) }.map(model.day).joined(separator: ", ") + " …") }
            }
        }
    }
}
struct LaterForm: View {
    let model: ClientsModel, f: FollowUp
    @State private var day: Day?
    var body: some View {
        Form(model: model, title: "Later: \(f.text)", button: "Move", width: 400, isReady: { day != nil }, go: { let d = day!; try model.edit { try $0.postpone(followUp: f.id, to: d) }; return "Later: \(model.day(d))" }) {
            Labelled("To which day") { DayLine(title: "To which day", day: $day, example: "3d, 2w, fri, 12 Jan") { When.read($0, today: model.today, model.style.days) } }
            if f.repeats != nil { Note("Only this one date moves. The dates after it stay as they are.") }
        }
    }
}

// MARK: Work

struct DealForm: View {
    let model: ClientsModel, old: Deal
    @State private var x: Deal
    @State private var wanted: Int
    init(model: ClientsModel, old: Deal) { (self.model, self.old) = (model, old); _x = State(initialValue: old); _wanted = State(initialValue: old.contact == 0 ? 0 : 1) }
    var body: some View {
        let isNew = old.id == 0, st = model.style
        Form(model: model, title: isNew ? "New work" : "Change the work", button: isNew ? "Add" : "Save", width: 500, loss: { (isNew ? !x.title.isBlank || !x.note.isBlank || x.value != old.value : x != old) ? "What you typed is not saved" : nil }, isReady: { x.contact != 0 && !x.title.isBlank }, go: {
            var d = x
            let today = model.today
            (d.title, d.note) = (Words.clean(x.title), Words.lines(x.note))
            if d.step != old.step { d.closed = nil }
            try model.edit { try $0.put(d, today: today) }
            return isNew ? "Work added" : "Saved"
        }) {
            WhoLine(model: model, id: $x.contact) { wanted += 1 }
            Labelled("What") { TextLine("What", $x.title, example: "Eight chairs in oak", wanted: wanted) }
            HStack(alignment: .top, spacing: 10) {
                Labelled("Value, if known") { ValueLine("Value", $x.value, st.numbers, x.currency) }
                Labelled("Currency") { Choice("Currency", model.currencies, x.currency) { x.currency = $0 }.fixedSize() }
                Labelled("Step") { Choice("Step", model.document.steps.map { ($0.id, $0.name) }, x.step) { x.step = $0 }.fixedSize() }
            }
            Labelled("Expected on, if known") { DayLine(title: "Expected on", day: $x.expected, example: "2w, 12 Jan") { s in When.read(s, today: model.today, st.days) ?? When.day(s, today: model.today, st.days) } }
            Labelled("Note") { TextLine("Note", $x.note, most: Limits.note, lines: 2...6) }
        }
    }
}
struct StepsForm: View {
    let model: ClientsModel
    @State private var all: [Line]
    private struct Line: Identifiable { let id = UUID(); var s: Step }
    init(model: ClientsModel) { self.model = model; _all = State(initialValue: model.document.steps.map { Line(s: $0) }) }
    private func move(_ n: Int, _ by: Int) { if all.indices.contains(n + by) { all.swapAt(n, n + by) } }
    var body: some View {
        Form(model: model, title: "Steps of the board", button: "Save", width: 520, loss: { all.map(\.s) != model.document.steps ? "The changed steps are not saved" : nil }, isReady: { all.allSatisfy { !$0.s.name.isBlank } }, go: {
            let new = all.map { Step(id: $0.s.id, Words.clean($0.s.name), $0.s.kind) }, today = model.today
            if new != model.document.steps { try model.edit { try $0.put(steps: new, today: today) } }
            return "Saved"
        }) {
            ForEach(Array(all.enumerated()), id: \.element.id) { n, l in
                HStack(alignment: .top, spacing: 8) {
                    TextLine("Step \(n + 1)", Binding { all.indices.contains(n) ? all[n].s.name : "" } set: { if all.indices.contains(n) { all[n].s.name = $0 } }, most: 60)
                    Choice("Kind of step \(n + 1)", [(.open, "Open"), (.won, "Won"), (.lost, "Lost")], l.s.kind) { all[n].s.kind = $0 }.frame(width: 90)
                    IconButton("Step \(n + 1) to the left", "arrow.up") { move(n, -1) }.disabled(n == 0)
                    IconButton("Step \(n + 1) to the right", "arrow.down") { move(n, 1) }.disabled(n == all.count - 1)
                    IconButton("Remove step \(n + 1)", "trash") { all.remove(at: n) }
                }
            }
            if all.count < Limits.steps { Button("Add a Step") { all.insert(Line(s: Step("")), at: all.firstIndex { $0.s.kind != .open } ?? all.count) }.buttonStyle(PaperButton()) }
            Note("Work in a won or lost step is finished and not in the open total. A step with work on it cannot be removed.")
        }
    }
}

// MARK: Merging

struct FindForm: View {
    let model: ClientsModel, id: ID
    @State private var other: ID = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            FormHead("Merge \(model.document.name(id)) with")
            WhoLine(model: model, title: "The other", id: $other, not: [id], kind: model.document.contacts[id: id]?.kind)
            Note("You see what comes out before anything is merged.")
            HStack { Spacer(); Button("Cancel") { model.sheet = nil }.buttonStyle(PaperButton()).keyboardShortcut(.cancelAction); Button("Go On…") { model.sheet = .merge(id, other) }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(other == 0 || !model.unread.isEmpty) }
        }
        .frame(width: 460)
    }
}
struct MergeForm: View {
    let model: ClientsModel, a: ID, b: ID
    @State private var turned = false
    var body: some View {
        let names = model.apartNames([a, b])
        let keep = turned ? b : a, other = turned ? a : b, r = Result { try Merge(keep, other, model.document) }
        Form(model: model, title: "Merge two into one", button: "Merge", width: 560, height: 430, isReady: { (try? r.get()) != nil }, go: {
            try model.edit { try $0.merge(keep, other) }
            model.contactID = keep
            return "Merged"
        }) {
            switch r {
            case .failure(let e): Hint(text: e.localizedDescription)
            case .success(let m):
                Picker("Whose name stays", selection: $turned) { Text(verbatim: "Keep the name “\(names[0])”").tag(false); Text(verbatim: "Keep the name “\(names[1])”").tag(true) }.pickerStyle(.radioGroup).labelsHidden()
                Note("Make sure that both are really the same. Nothing is lost, and ⌘Z takes it back until you quit.")
                ForEach(m.warnings, id: \.self) { Hint(text: $0) }
                Text("What comes out").font(.system(size: 13.5, weight: .semibold))
                Outcome(model: model, c: m.result)
                if !m.links.isEmpty || m.entries + m.followUps + m.deals > 0 { Fact("With", [some(m.entries, "entry", "entries"), some(m.followUps, "follow-up"), some(m.deals, "piece", "pieces") + " of work", some(m.links.count, "link")].joined(separator: ", ")) }
                ForEach(m.notes, id: \.self) { Note($0) }
            }
        }
    }
}
/// A customer as a list of facts.
struct Outcome: View {
    let model: ClientsModel, c: Contact
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Fact("Name", c.display)
            ForEach(Array(c.phones.enumerated()), id: \.offset) { Fact("Telephone", [$1.text, $1.label].filter { !$0.isEmpty }.joined(separator: ", ")) }
            ForEach(Array(c.emails.enumerated()), id: \.offset) { Fact("E-mail", [$1.text, $1.label].filter { !$0.isEmpty }.joined(separator: ", ")) }
            ForEach(Array(c.webs.enumerated()), id: \.offset) { Fact("Web", $1.text) }
            ForEach(Array(c.addresses.enumerated()), id: \.offset) { Fact($1.label.isEmpty ? "Address" : $1.label, $1.lines.joined(separator: ", ")) }
            ForEach(Array(c.dates.enumerated()), id: \.offset) { Fact($1.label, model.words($1)) }
            ForEach(Array(c.fields.enumerated()), id: \.offset) { Fact($1.name, $1.text) }
            if !c.tags.isEmpty { Fact("Tags", c.tags.joined(separator: ", ")) }
            if !c.source.isEmpty { Fact("Came by", c.source) }
            if !c.note.isEmpty { Fact("Note", c.note) }
            if !c.files.isEmpty { Fact("Files", c.files.map(\.name).joined(separator: ", ")) }
        }
    }
}
