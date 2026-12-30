import ClientsCore
import NovrinUI
import SwiftUI

struct CustomersPage: View {
    @Bindable var model: ClientsModel
    let files: Files
    @FocusState private var isSearching: Bool
    @Environment(\.skin) private var skin
    @Environment(\.palette) private var palette
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Pane {
                TextField("Search", text: $model.query, prompt: Text("Search everything").foregroundStyle(skin.soft)).focused($isSearching).modifier(FieldBox(isFocused: isSearching)).accessibilityLabel("Search").onSubmit { model.goToSearched() }
                HStack(spacing: 6) {
                    Choice("Kind", [(nil, "All"), (.person, "People"), (.company, "Companies")] as [(Contact.Kind?, String)], model.kind) { model.kind = $0 }
                    Choice("Tag", [("", "Any tag")] + model.book.tags.prefix(300).map { ($0, $0) }, model.tag) { model.tag = $0 }
                    Choice("Order", [(.name, "By name"), (.heard, "By last heard"), (.next, "By next"), (.added, "By added")], model.sorting) { model.sorting = $0; model.isUp = $0 == .name || $0 == .next }
                }
                .controlSize(.small)
                ContactTable(model: model, skin: skin, accent: skin.accent(palette)).frame(maxHeight: .infinity)
                HStack {
                    Note("\(model.shown.count) \(model.shown.count == 1 ? "customer" : "customers")")
                    Spacer()
                    Menu("New") { Button("Person…") { model.sheet = .contact(Contact(.person, since: model.today), link: 0) }; Button("Company…") { model.sheet = .contact(Contact(.company, since: model.today), link: 0) } }.menuStyle(.button).fixedSize().accessibilityLabel("New customer")
                }
            }
            .frame(width: 410).frame(maxHeight: .infinity).padding(.bottom, 24)
            if let c = model.contact { ContactView(model: model, files: files, c: c).id(c.id) } else {
                VStack(spacing: 8) { Text("Choose a customer").font(.system(size: 20, weight: .light)); Text("⌘E writes something down, for whoever you type.").foregroundStyle(Tone.secondary) }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 20)
        .onChange(of: model.searches) { isSearching = true }
        .onAppear { if model.searches > 0 { isSearching = true } }
    }
}
/// Everything about one customer.
private struct ContactView: View {
    let model: ClientsModel, files: Files, c: Contact
    var body: some View {
        let b = model.book, open = b.followUps(c.id).filter { $0.done == nil }, links = b.links(c.id), work = b.deals(c.id)
        Side {
            Pane {
                HStack(alignment: .top, spacing: 14) {
                    Portrait(model: model, c: c)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: c.display).font(.system(size: 21, weight: .semibold)).textSelection(.enabled).accessibilityAddTraits(.isHeader)
                        if c.kind == .person, let k = b.company(c.id) { Note([k.role, k.name].filter { !$0.isEmpty }.joined(separator: ", ")) }
                        if !c.tags.isEmpty { Flow(gap: 5) { ForEach(c.tags, id: \.self) { t in Tag(t) { (model.tag, model.query, model.kind) = (t, "", nil) } } } }
                    }
                    Spacer(minLength: 0)
                    more
                }
                HStack(spacing: 8) {
                    Button("Write Down…") { model.writeDown(c.id) }.buttonStyle(MainButton()).help("⌘E")
                    Button("Follow-Up…") { model.plan(c.id) }.modifier(PaneButton()).help("⌘T")
                    Button("Work…") { model.offer(c.id) }.modifier(PaneButton()).help("⌘D")
                    Button("Change…") { model.sheet = .contact(c, link: 0) }.modifier(PaneButton()).help("⌘I")
                }
                ForEach(Array(c.phones.enumerated()), id: \.offset) { ReachRow(what: "Telephone", x: $1, icon: "phone") { model.call($0, c.id) } }
                ForEach(Array(c.emails.enumerated()), id: \.offset) { ReachRow(what: "E-mail", x: $1, icon: "envelope") { model.mail($0, c.id) } }
                ForEach(Array(c.webs.enumerated()), id: \.offset) { ReachRow(what: "Web", x: $1, icon: "globe") { model.browse($0) } }
                ForEach(Array(c.addresses.enumerated()), id: \.offset) { Fact($1.label.isEmpty ? "Address" : $1.label, $1.lines.joined(separator: "\n")) }
                ForEach(Array(c.dates.enumerated()), id: \.offset) { Fact($1.label, model.words($1)) }
                ForEach(Array(c.fields.enumerated()), id: \.offset) { Fact($1.name, $1.text) }
                if !c.source.isEmpty { Fact("Came by", c.source) }
                if !c.note.isEmpty { Fact("Note", c.note) }
            }
            if !open.isEmpty { Pane(title: "To do") { Longer(all: open, step: 10) { FollowRow(model: model, f: $0, showsName: false) } } }
            HistoryPane(model: model, c: c)
            if !work.isEmpty {
                Pane(title: "Work") {
                    Longer(all: work, step: 10) { d in
                        Row(name: d.title, edit: { model.sheet = .deal(d) }, delete: { model.attempt("Work removed") { try $0.remove(deal: d.id) } }) {
                            Text(verbatim: d.title).lineLimit(1)
                            Note([model.document.step(d.step)?.name ?? "", d.closed.map(model.day) ?? d.expected.map { "expected \(model.day($0))" } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")).lineLimit(1)
                            Spacer()
                            Text(verbatim: d.value.map { model.money($0, d.currency) } ?? "no value").monospacedDigit()
                        }
                    }
                }
            }
            Pane(title: "Belongs with") {
                Longer(all: links, step: 20) { l in
                    let o = l.other(c.id), n = model.document.name(o)
                    Row(name: "link with \(n)", edit: { model.sheet = .changeLink(l, c.id) }, delete: { model.attempt("Link removed") { try $0.remove(link: l.id) } }) {
                        if l.from == c.id, !l.role.isEmpty { Text(verbatim: "\(l.role) of").lineLimit(1) }
                        WhoButton(model: model, id: o)
                        if l.to == c.id, !l.role.isEmpty { Text(verbatim: "is \(l.role)").lineLimit(1) }
                        Spacer()
                    }
                }
                HStack { Button("Link with Another…") { model.sheet = .link(c.id) }.help("⌘L"); if c.kind == .company { Button("New Person Here…") { model.sheet = .contact(Contact(.person, since: model.today), link: c.id) } } }.modifier(PaneButton())
            }
            Pane(title: "Files") {
                Longer(all: c.files.map(Kept.init), step: 20) { k in
                    let a = k.a
                    HStack(spacing: 10) {
                        Text(verbatim: a.name).font(.system(size: 13.5)).lineLimit(1).truncationMode(.middle)
                        Note(model.size(a.bytes))
                        Spacer()
                        HStack(spacing: 6) {
                            if Attachments.way(a) != .onlySave { Button("Open") { files.open(a, c) }.accessibilityLabel("Open \(a.name)") }
                            Button("Save…") { files.saveFile(a) }.accessibilityLabel("Save \(a.name)")
                        }
                        .modifier(PaneButton())
                        IconButton("Remove \(a.name)", "trash") { model.attempt("File removed") { try $0.edit(c.id, "Remove File") { $0.files.removeAll { $0 == a } } } }
                    }
                }
                HStack(spacing: 10) { Button("Add a File…") { files.pickFile(c.id) }.modifier(PaneButton()).disabled(model.isBusy); Note("Or drop one here. The app keeps a copy.") }
            }
            Note("Added on \(model.day(c.since)).").environment(\.skin, .dark)
        }
    }
    private var more: some View {
        Menu("More") {
            Button("Pass On or Print…") { model.sheet = .pass(c.id) }
            Button(c.picture == nil ? "Add a Picture…" : "Another Picture…") { files.pickPicture(c.id) }
            if c.picture != nil { Button("Remove the Picture") { model.attempt("Picture removed") { try $0.edit(c.id, "Remove Picture") { $0.picture = nil } } } }
            Button("Merge with Another…") { model.sheet = .findDouble(c.id) }
            Divider()
            Button("Remove…") { model.sheet = .remove(c.id) }
            Button("Remove Completely…") { model.sheet = .erase(c.id) }
        }
        .menuStyle(.button).fixedSize().accessibilityLabel("More for \(c.display)")
    }
    private struct Kept: Identifiable { let a: Attachment; var id: String { a.file }; init(_ a: Attachment) { self.a = a } }
}
/// The picture, or the first letters.
struct Portrait: View {
    let model: ClientsModel, c: Contact
    @State private var picture: CGImage?
    @Environment(\.skin) private var skin
    @Environment(\.palette) private var palette
    private struct Box: @unchecked Sendable { let i: CGImage? }
    var body: some View {
        ZStack {
            Circle().fill(skin.accent(palette).opacity(0.18))
            if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFill() } else if c.kind == .company, c.initials.isEmpty { Image(systemName: "building.2") } else { Text(verbatim: c.initials).font(.system(size: 19, weight: .medium)) }
        }
        .frame(width: 56, height: 56).clipShape(.circle).accessibilityHidden(true)
        .task(id: c.picture?.file) {
            guard let n = c.picture?.file else { picture = nil; return }
            let k = model.keeper
            picture = (try? await apart { Box(i: k.get(n).flatMap { try? Attachments.look($0) }) })?.i
        }
    }
}
private struct Tag: View {
    let name: String, go: () -> Void
    @Environment(\.skin) private var skin
    init(_ n: String, go: @escaping () -> Void) { (name, self.go) = (n, go) }
    var body: some View { Button(action: go) { Text(verbatim: name).font(.system(size: 11.5, weight: .medium)).lineLimit(1).padding(.horizontal, 8).padding(.vertical, 3).background(skin.ink.opacity(0.09), in: .capsule).contentShape(.capsule) }.buttonStyle(.plain).accessibilityLabel("Show all with the tag \(name)").help("Show all with this tag") }
}
/// Only text until it is clicked.
private struct ReachRow: View {
    let what: String, x: Reach, icon: String
    let go: (String) -> Void
    @Environment(\.skin) private var skin
    @Environment(\.palette) private var palette
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: x.label.isEmpty ? what : x.label).foregroundStyle(skin.soft).lineLimit(1).frame(width: 118, alignment: .leading)
            Button { go(x.text) } label: { HStack(spacing: 5) { Image(systemName: icon).font(.system(size: 10.5)); Text(verbatim: x.text).lineLimit(1).truncationMode(.middle) }.foregroundStyle(skin.accent(palette)) }.buttonStyle(.plain).accessibilityLabel("\(what) \(x.text)").help("Opens your own program")
            IconButton("Copy \(x.text)", "doc.on.doc") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(x.text, forType: .string) }
            Spacer(minLength: 0)
        }
        .font(.system(size: 13))
    }
}
private struct HistoryPane: View {
    let model: ClientsModel, c: Contact
    @State private var query = ""
    @FocusState private var isFocused: Bool
    @Environment(\.skin) private var skin
    /// What was written down, and what was done, the newest first.
    private enum Item: Identifiable {
        case entry(Entry), done(FollowUp)
        var id: String { switch self { case .entry(let e): "e\(e.id)"; case .done(let f): "f\(f.id)" } }
        var order: (Int, Int) { switch self { case .entry(let e): (e.at.order, e.id); case .done(let f): ((f.done ?? f.day).number * 1440 + 1439, f.id) } }
    }
    var body: some View {
        let words = Words.fold(query).split(separator: " ").map(String.init)
        let done = model.book.followUps(c.id).filter { f in f.done != nil && { let t = Words.fold(f.text); return words.allSatisfy(t.contains) }() }
        let all = (model.book.entries(c.id, matching: query).map(Item.entry) + done.map(Item.done)).sorted { $0.order > $1.order }
        Pane(title: "History") {
            if model.book.count(c.id).entries > 5 || !query.isEmpty { TextField("Search in the history", text: $query, prompt: Text("Search in the history").foregroundStyle(skin.soft)).focused($isFocused).modifier(FieldBox(isFocused: isFocused)).accessibilityLabel("Search in the history") }
            if all.isEmpty { Note(query.isEmpty ? "Nothing yet. ⌘E writes down a call, a visit or anything else." : "Nothing in it fits.") }
            Longer(all: all) { x in switch x { case .entry(let e): EntryRow(model: model, e: e); case .done(let f): doneRow(f) } }
        }
        // Found by something in the history: show just that
        .onAppear { if model.shown.contains(where: { $0.id == c.id && $0.inHistory }) { query = model.query } }
    }
    private func doneRow(_ f: FollowUp) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(skin.good).frame(width: 20).accessibilityHidden(true)
            Text(verbatim: f.text).font(.system(size: 13.5)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Note("done \(f.done.map(model.day) ?? "")")
            Menu { Button("Not Done Yet") { model.attempt("Open again") { try $0.reopen(followUp: f.id) } }; Button("Remove") { model.attempt("Removed") { try $0.remove(followUp: f.id) } } } label: { Image(systemName: "ellipsis.circle").accessibilityHidden(true) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("More: \(f.text)")
        }
        .frame(minHeight: 28)
    }
}
private struct EntryRow: View {
    let model: ClientsModel, e: Entry
    @Environment(\.skin) private var skin
    @Environment(\.palette) private var palette
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: e.kind.icon).font(.system(size: 12)).foregroundStyle(skin.accent(palette)).frame(width: 20).padding(.top, 2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Note("\(e.kind.title), \(model.when(e.at))")
                if !e.text.isEmpty { Text(verbatim: e.text).font(.system(size: 13.5)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                if !e.agreed.isEmpty { Text(verbatim: "Agreed: \(e.agreed)").font(.system(size: 13.5, weight: .medium)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            IconButton("Change the \(e.kind.rawValue) of \(model.when(e.at))", "pencil") { model.sheet = .entry(e) }
            IconButton("Remove the \(e.kind.rawValue) of \(model.when(e.at))", "trash") { model.attempt("Entry removed") { try $0.remove(entry: e.id) } }
        }
        .padding(.bottom, 6).overlay(alignment: .bottom) { Rectangle().fill(skin.faint).frame(height: 1) }
    }
}
