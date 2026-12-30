import ClientsCore
import NovrinUI
import SwiftUI

// MARK: Removing

struct RemoveForm: View {
    let model: ClientsModel, c: Contact
    var body: some View {
        let n = model.book.count(c.id)
        Form(model: model, title: "Remove \(c.display)?", button: "Remove", isReady: { true }, go: { try model.edit { try $0.remove(contact: c.id) }; return "\(c.display) removed" }) {
            Note("With \(some(n.entries, "entry", "entries")), \(some(n.followUps, "follow-up")), \(some(n.deals, "piece", "pieces")) of work, \(some(n.links, "link")) and \(some(c.files.count, "file")).")
            Note("⌘Z takes it back until you quit. The earlier versions on this Mac keep the customer. If all of it must go, use Remove Completely.")
        }
    }
}
/// For good. Says before what goes and what cannot be reached.
struct EraseForm: View {
    let model: ClientsModel, c: Contact
    @State private var isAlso = true
    @State private var isSure = false
    /// Nil while it is looked for. Before that nothing can be removed.
    @State private var found: Traces.Found?
    var body: some View {
        let n = model.book.count(c.id)
        VStack(alignment: .leading, spacing: 14) {
            FormHead("Remove \(c.display) completely?")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Hint(text: "This cannot be undone. The list for undo is emptied too, also for your other changes, because it still holds the customer.")
                    Note("These go: the customer, \(some(n.entries, "entry", "entries")), \(some(n.followUps, "follow-up")), \(some(n.deals, "piece", "pieces")) of work, \(some(n.links, "link"))\(c.files.isEmpty && c.picture == nil ? "" : ", and their files and picture unless another customer has the same").")
                    Switch("Also out of the earlier versions on this Mac", $isAlso)
                    if !isAlso { Note("Then the earlier versions keep the customer until they are deleted, and so do the files.") }
                    if found == nil { Note("Looking for the name in texts about others…") }
                    if let m = found, m.count > 0 {
                        Text("Texts about others that seem to name them").font(.system(size: 13.5, weight: .semibold))
                        ForEach(m.some) { x in Note("\(model.document.name(x.contact)), \(x.place): \(x.text)") }
                        if m.count > m.some.count { Note("and \(m.count - m.some.count) more") }
                        Note("The app does not change these. You can go through them before or after.")
                    }
                    if found?.count == 0 { Note("No text about others seems to name them.") }
                    if found != nil { Note(ErasedForm.how) }
                    Remains(model: model)
                    Note("You may have to keep some papers by law, for example for taxes. If you want to hand over everything first, use Pass On or Print.")
                }
                .frame(width: 510, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 370)
            Switch("I understand that it is for good", $isSure)
            HStack { Spacer(); Button("Cancel") { model.sheet = nil }.buttonStyle(PaperButton()).keyboardShortcut(.cancelAction); Button("Remove Completely") { model.erase(c.id, isAlso: isAlso) }.buttonStyle(MainButton()).disabled(!isSure || found == nil || model.isBusy) }
        }
        .frame(width: 530)
        .task { found = await model.mentions(of: c) }
    }
}
/// What no app can take back.
private struct Remains: View {
    let model: ClientsModel
    var body: some View {
        let s = model.document.settings.saved
        VStack(alignment: .leading, spacing: 6) {
            Text("What the app cannot reach").font(.system(size: 13.5, weight: .semibold))
            Note("Safe copies, tables, cards and papers that you saved or printed. Files that you opened in other programs and saved there. Backups such as Time Machine. What you sent to others.")
            if s.isEmpty { Note("No safe copy was saved from here.") } else {
                Note("Safe copies that were saved from here:")
                ForEach(Array(s.suffix(12).reversed().enumerated()), id: \.offset) { Note("•  \($1.name), \(model.day($1.day))") }
                if s.count > 12 { Note("and \(s.count - 12) older ones") }
                Note("To clean a safe copy: bring it back, remove the customer again, and save a new one. Then delete the old one. Save your present state first.")
            }
            Note("Deleted files are not overwritten on the disk. FileVault protects against somebody reading them there.")
        }
    }
}
struct ErasedForm: View {
    static let how = "Looked for: the full name, e-mail addresses and telephone numbers. A text that calls them otherwise is not found."
    let model: ClientsModel, e: ClientsModel.Erased
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            FormHead(e.done == nil ? "Removing \(e.name)…" : "\(e.name) \(e.name.contains(", ") ? "are" : "is") removed")
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let p = e.problem { Hint(text: p); Note("The customer is gone from the window, but still in the file on the disk. The app goes on trying. Please leave it open.") } else if e.done == nil { ProgressView().controlSize(.small) }
                    if e.resumed != .no { Note("You had confirmed this complete removal, but it was not finished the last time." + (e.done.map { $0.isOwed ? "" : " It is finished now." } ?? "")) }
                    if let d = e.done {
                        Note("Gone from your data, from the list for undo and from the file on the disk.")
                        if d.deleted + d.kept > 0 { Note("\(d.deleted) \(d.deleted == 1 ? "file was" : "files were") deleted." + (d.kept > 0 ? " \(d.kept) \(d.kept == 1 ? "stays, because another customer or an earlier version has it" : "stay, because another customer or an earlier version has them")." : "")) }
                        if e.isAlso { Note(d.changed == 0 ? "No earlier version had the customer." : "Taken out of \(d.changed) earlier \(d.changed == 1 ? "version" : "versions").") }
                        if !d.stay.isEmpty { Hint(text: "Still in these earlier versions: \(d.stay.joined(separator: ", ")). In Settings you can delete all earlier versions.") }
                        if !d.named.isEmpty { Hint(text: "\(some(d.named.count, "earlier version")) still \(d.named.count == 1 ? "has" : "have") the name, e-mail or number, in a text or on another card. In Settings you can delete all earlier versions.") }
                        if !d.unread.isEmpty { Hint(text: "The app could not look into these, so the customer may be in them: \(d.unread.joined(separator: ", ")). In Settings you can delete all earlier versions.") }
                        ForEach(d.problems, id: \.self) { Hint(text: $0) }
                        if !d.merged.isEmpty { Hint(text: "In \(d.merged.count) earlier \(d.merged.count == 1 ? "version" : "versions") they had been merged with another customer, who was taken out there too. In your present data the other customer is untouched.") }
                        if d.isOwed { Note("The app tries this again when it starts the next time.") }
                        if e.resumed == .nameless { Hint(text: "Whether texts about others or earlier versions still name them could not be looked up: the app keeps no name of somebody who is removed. Search for the name yourself.") } else { Note(Self.how) }
                        if let n = e.mentions, n > 0 { Hint(text: "\(n) \(n == 1 ? "text about another customer still seems" : "texts about other customers still seem") to name them. Search for the name to find them.") }
                        Remains(model: model)
                    }
                }
                .frame(width: 490, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 340)
            HStack { Spacer(); Button("Close") { model.sheet = nil }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction) }
        }
        .frame(width: 510)
    }
}

// MARK: Passing on

struct PassForm: View {
    let model: ClientsModel, files: Files, c: Contact
    @State private var withPrivate = false
    @State private var withHistory = false
    @State private var inside = 0
    private func then(_ go: @escaping @MainActor @Sendable () -> Void) { model.sheet = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: go) }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            FormHead("Pass on \(c.display)")
            VStack(alignment: .leading, spacing: 8) {
                Switch("With notes, tags, own fields and how they came", $withPrivate)
                Switch("With the history, follow-ups and work (only on paper)", $withHistory)
                Flow {
                    Button("Print…") { let (p, h) = (withPrivate, withHistory); then { files.printPaper(c.id, withPrivate: p, withHistory: h) } }
                    Button("Save as PDF…") { let (p, h) = (withPrivate, withHistory); then { files.savePaper(c.id, withPrivate: p, withHistory: h) } }
                    Button("Save as vCard…") { let p = withPrivate; then { files.saveCard(c.id, isFull: p) } }
                }
                .buttonStyle(PaperButton())
            }
            Divider()
            Text("Everything about them").font(.system(size: 13.5, weight: .semibold))
            Note("One ZIP file for somebody who asks what you have about them: a paper to read, all data as a file for programs, a vCard and all files. It is not encrypted.")
            Note("Read it before you hand it over: the notes and the history may name others." + (inside > 0 ? " \(inside) \(inside == 1 ? "text about another customer seems" : "texts about other customers seem") to name \(c.display). That is not in it." : ""))
            HStack { Button("Save Everything…") { then { files.saveAll(c.id) } }.buttonStyle(PaperButton()); Spacer(); Button("Close") { model.sheet = nil }.buttonStyle(MainButton()).keyboardShortcut(.cancelAction) }
        }
        .frame(width: 520)
        .task { inside = await model.mentions(of: c).count }
    }
}

// MARK: Bringing in

struct RestoreForm: View {
    let model: ClientsModel, r: ClientsModel.Restore
    @State private var isWorking = false
    var body: some View {
        let d = r.document
        VStack(alignment: .leading, spacing: 14) {
            FormHead("Bring back \(r.name)?")
            Note("It has \(some(d.contacts.count, "customer")), \(some(d.entries.count, "entry", "entries")), \(some(d.followUps.count, "follow-up")) and \(some(d.deals.count, "piece", "pieces")) of work.")
            Note("It takes the place of everything that is here now: \(some(model.document.contacts.count, "customer")) and \(some(model.document.entries.count, "entry", "entries")). The present state stays as an earlier version, and ⌘Z takes the step back until you quit.")
            if r.archive == nil { Note("Files and pictures are not in an earlier version. Those that are still in the folder of the app are used again.") }
            Hint(text: "Customers that you removed completely may be in it. They would be here again.", isBad: false)
            HStack {
                if isWorking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { model.sheet = nil }.buttonStyle(PaperButton()).keyboardShortcut(.cancelAction).disabled(isWorking)
                Button("Bring Back") { isWorking = true; Task { if await model.restore(r) { model.sheet = nil } else { isWorking = false; model.sheet = nil } } }.buttonStyle(MainButton()).disabled(isWorking)
            }
        }
        .frame(width: 470).interactiveDismissDisabled(isWorking)
    }
}
struct BringForm: View {
    let model: ClientsModel
    @Bindable var j: ImportJob
    @State private var isTaking = false
    @State private var page = 0
    private static let step = 40
    var body: some View {
        let n = j.counts, count = n.add + n.join
        VStack(alignment: .leading, spacing: 12) {
            FormHead("Read \(j.name)")
            GeometryReader { g in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        switch j.source { case .table(let s): table(s); case .cards(let c): cards(c) }
                        Divider()
                        preview
                    }
                    .frame(width: max(200, g.size.width - 18), alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(height: 480)
            HStack(spacing: 10) {
                if j.isWorking || isTaking { ProgressView().controlSize(.small); Note(isTaking ? "Adding…" : "Reading…") } else { Note("\(n.add) new, \(n.join) to add to, \(n.leave) left out") }
                Spacer()
                Button("Cancel") { j.stop(); model.sheet = nil }.buttonStyle(PaperButton()).keyboardShortcut(.cancelAction).disabled(isTaking)
                Button(count == 1 ? "Take 1" : "Take \(count)") { isTaking = true; Task { await model.take(j); isTaking = false } }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(isTaking || j.isWorking || count == 0 || isOpen || !model.unread.isEmpty)
            }
        }
        .frame(width: 760).interactiveDismissDisabled()
        .onAppear { model.loss = "The customers from the file are not added yet" }
    }
    /// The app cannot tell how the days are meant.
    private var isOpen: Bool { if case .table(let s) = j.source { s.needsOrder && s.used == nil } else { false } }
    @ViewBuilder private func table(_ s: ClientsCore.Sheet) -> some View {
        HStack(spacing: 14) {
            Labelled("Letters") { Choice("Letters", Letters.allCases.map { ($0, $0.title) }, s.letters) { j.read(model, letters: $0, separator: s.separator) }.fixedSize() }
            Labelled("Between the columns") { Choice("Between the columns", [(",", "Comma"), (";", "Semicolon"), ("\t", "Tab"), ("|", "Line")], s.separator) { j.read(model, letters: s.letters, separator: $0) }.fixedSize() }
            Switch("The first line has names of columns", Binding { s.hasHead } set: { x in j.change(model) { $0.hasHead = x } })
        }
        if s.isOpen { Hint(text: "A quotation mark in this file is never closed. Look closely at the last lines.") }
        if s.needsOrder || s.order != nil {
            HStack { if isOpen { Hint(text: "How are the birthdays written? The file can be read in two ways.") } else { Text("Birthdays are written as").font(.system(size: 13)) }; Choice("Order of days", [(nil, "Choose…")] + DayOrder.allCases.map { ($0, $0.title) } as [(DayOrder?, String)], s.used) { x in j.change(model) { $0.order = x } }.fixedSize() }
        }
        Text("What the columns are").font(.system(size: 13.5, weight: .semibold))
        ForEach(s.columns.indices, id: \.self) { n in
            HStack(spacing: 10) {
                Text(verbatim: s.head(n).isEmpty ? "Column \(n + 1)" : s.head(n)).font(.system(size: 13, weight: .medium)).lineLimit(1).frame(width: 170, alignment: .leading)
                Note(s.example(n)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Choice("Column \(n + 1), \(s.head(n))", ClientsCore.Sheet.What.allCases.map { ($0, $0.title) }, s.columns[n]) { x in j.change(model) { $0.columns[n] = x } }.frame(width: 190)
            }
            .frame(height: 26)
        }
    }
    @ViewBuilder private func cards(_ c: CardFile) -> some View {
        Labelled("Letters") { Choice("Letters", Letters.allCases.map { ($0, $0.title) }, c.letters) { j.read(model, letters: $0, separator: "") }.fixedSize() }
        if c.noPicture > 0 { Note("\(c.noPicture) \(c.noPicture == 1 ? "picture is" : "pictures are") only an address, or cannot be read. Nothing is fetched from the internet.") }
        if !c.left.isEmpty { Note("Not read, because the app has no place for it: " + c.left.prefix(12).map { "\($0.name) (\($0.count))" }.joined(separator: ", ")) }
    }
    @ViewBuilder private var preview: some View {
        if let p = j.problem { Hint(text: p) }
        let known = j.matches.count { $0.same != nil }
        if known > 0 { HStack { Text("\(known) \(known == 1 ? "is" : "are") here already").font(.system(size: 13.5, weight: .semibold)); Choice("Those that are here already", [(.join, "Add to them, nothing is lost"), (.leave, "Leave out"), (.add, "Add as new")], j.forKnown) { j.forKnown = $0 }.fixedSize() } }
        HStack { Text("Give all of them the tag").font(.system(size: 13)); TextLine("Tag for all", $j.tag, example: "none", most: 60).frame(width: 200) }
        if !j.unread.isEmpty {
            Hint(text: "\(j.unread.count) \(j.unread.count == 1 ? "line is" : "lines are") not read:")
            ForEach(Array(j.unread.prefix(8).enumerated()), id: \.offset) { Note("Line \($1.line): \($1.why)") }
            if j.unread.count > 8 { Note("and \(j.unread.count - 8) more") }
        }
        let first = min(page * Self.step, max(0, j.drafts.count - 1)), some = j.drafts.indices.dropFirst(first).prefix(Self.step)
        ForEach(Array(some), id: \.self) { n in line(n) }
        if j.drafts.count > Self.step {
            HStack { Button("Back") { page -= 1 }.disabled(page == 0); Note("\(first + 1) to \(first + some.count) of \(j.drafts.count)"); Button("Further") { page += 1 }.disabled((page + 1) * Self.step >= j.drafts.count) }.buttonStyle(PaperButton())
        }
        Color.clear.frame(height: 0).onChange(of: j.drafts.count) { page = 0 }
    }
    private func line(_ n: Int) -> some View {
        let d = j.drafts[n], c = d.contact, m = j.matches[n]
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: c.kind == .person ? "person" : "building.2").frame(width: 18).accessibilityLabel(c.kind.rawValue)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: c.display).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                Note((c.emails.map(\.text) + c.phones.map(\.text) + [d.company, c.addresses.first?.city ?? ""]).filter { !$0.isEmpty }.prefix(5).joined(separator: " · ")).lineLimit(1)
                if let s = m.same { Note("Here already: \(model.longName(s)). \(m.why)") } else if !m.why.isEmpty { Note(m.why) }
                ForEach(d.warnings, id: \.self) { Hint(text: $0) }
            }
            Spacer(minLength: 0)
            Choice("What to do with \(c.display)", (m.same == nil ? [(.add, "Add"), (.leave, "Leave out")] : [(.join, "Add to them"), (.leave, "Leave out"), (.add, "Add as new")]) as [(Incoming.Choice, String)], j.choice(n)) { j.chosen[n] = $0 }.fixedSize()
        }
        .padding(.vertical, 2)
    }
}
