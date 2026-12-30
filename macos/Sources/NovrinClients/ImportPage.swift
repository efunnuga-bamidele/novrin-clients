import ClientsCore
import NovrinUI
import SwiftUI

struct ImportPage: View {
    let model: ClientsModel, files: Files
    var body: some View {
        Scroll(title: "Import and Doubles") {
            Pane(title: "Read customers from a file") {
                Note("A table (CSV) from a spreadsheet or another program, or cards (vCard) as address books write them. You choose what each column is and see every customer before anything is added. The address book of macOS is not read.")
                if let h = model.reading { HStack { ProgressView().controlSize(.small); Note(h.isStopped ? "Stopping…" : "Reading…"); Button("Stop") { h.stop() }.modifier(PaneButton()) } } else {
                    HStack { Button("Read a File…") { files.pickImport() }.buttonStyle(MainButton()).disabled(model.isBusy); Note("Or drop it here.") }
                }
            }
            Pane(title: "Doubles") {
                if model.doubles == nil { Note("Looks for customers with the same name, e-mail or telephone number. Nothing is merged by itself.") }
                if model.doubles != nil, model.pairs.isEmpty { Note("No doubles were found.") }
                Longer(all: model.pairs, step: 20) { p in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) { WhoButton(model: model, id: p.a); Text("and"); WhoButton(model: model, id: p.b) }.font(.system(size: 13.5))
                            Note("The same: " + ((p.name ? ["name"] : []) + p.emails + p.phones).prefix(4).joined(separator: ", "))
                        }
                        Spacer(minLength: 8)
                        HStack(spacing: 6) {
                            Button("Not the Same") { model.attempt("Noted") { try $0.apart(p.a, p.b) } }.accessibilityLabel("\(model.document.name(p.a)) and \(model.document.name(p.b)) are not the same")
                            Button("Merge…") { model.sheet = .merge(p.a, p.b) }.accessibilityLabel("Merge \(model.document.name(p.a)) and \(model.document.name(p.b))")
                        }
                        .modifier(PaneButton())
                    }
                    .frame(minHeight: 40)
                }
                if let s = model.doubles?.shared, !s.isEmpty { Note("Shared by more than 20 and so no sign of a double: " + s.prefix(5).map { "\($0.text) (\($0.count))" }.joined(separator: ", ") + (s.count > 5 ? " and \(s.count - 5) more" : "")) }
                Button(model.doubles == nil ? "Look for Doubles" : "Look Again") { Task { await model.lookForDoubles() } }.modifier(PaneButton()).disabled(model.isBusy)
            }
            Pane(title: "Write files for other programs") {
                Flow { Button("Save Everything as CSV…") { files.saveTables() }; Button("Save All as vCard…") { files.saveCards() } }.modifier(PaneButton()).disabled(model.isBusy || model.document.isEmpty)
                Note("CSV is a new folder with seven tables: customers, details, links, history, follow-ups, work and steps. No text in them can work as a formula. The vCard file has all customers with notes, tags and own fields. For one customer, see More at the customer.")
            }
        }
    }
}
struct SettingsPage: View {
    let model: ClientsModel, files: Files
    @State private var isDeleting = false
    private var s: Settings { model.document.settings }
    private func set(_ title: String, _ body: (inout Settings) -> Void) { model.attempt { try $0.change(title) { body(&$0.settings) } } }
    var body: some View {
        let d = model.today
        Scroll(title: "Settings") {
            Pane(title: "How things are written") {
                SettingLine(title: "Numbers", note: "Also how you type an amount.") { Choice("How numbers are written", NumberStyle.allCases.map { ($0, $0.example) }, s.style.numbers) { x in set("Change Numbers") { $0.style.numbers = x } }.fixedSize() }
                SettingLine(title: "Money") { Choice("How money is written", MoneyLook.allCases.map { ($0, Style(s.style.numbers, $0, s.style.days).money(Money(1_250), Currency(s.currency))) }, s.style.money) { x in set("Change Money") { $0.style.money = x } }.fixedSize() }
                SettingLine(title: "Days") { Choice("How days are written", DayLook.allCases.map { ($0, Style(s.style.numbers, s.style.money, $0).day(d)) }, s.style.days) { x in set("Change Days") { $0.style.days = x } }.fixedSize() }
                SettingLine(title: "Currency of new work", note: "Nothing is ever converted or added across currencies.") { Choice("Currency of new work", model.currencies, s.currency) { x in set("Change Currency") { $0.currency = x } }.fixedSize() }
                SettingLine(title: "Order of people") { Choice("Order of people", [(true, "By family name"), (false, "By first name")], s.byLast) { x in set("Change Order") { $0.byLast = x } }.fixedSize() }
            }
            Pane(title: "Notices") {
                SettingLine(title: "Tell me on days with follow-ups", note: "One notice at 9:00, only with how many there are, never a name. macOS asks you first. Nothing is sent anywhere. The next 50 days are planned each time the app is open.") {
                    Toggle("Tell me on days with follow-ups", isOn: Binding { s.notices } set: { x in set(x ? "Switch On Notices" : "Switch Off Notices") { $0.notices = x }; if x { (NSApp.delegate as? AppDelegate)?.ask() } }).labelsHidden().toggleStyle(.switch)
                }
                if s.notices, model.permission == .denied { Hint(text: "macOS does not allow it. You can change that in System Settings, Notifications, Novrin Clients.") }
                if s.notices, model.permission == .notAsked { HStack { Hint(text: "macOS has not been asked yet."); Button("Ask Now") { (NSApp.delegate as? AppDelegate)?.ask() }.modifier(PaneButton()) } }
            }
            Pane(title: "Safe copy") {
                Hint(text: "Your data is not encrypted.")
                Note("Your customers are only on this Mac, in ordinary files. Whoever can use your account can read them, and a safe copy too. FileVault, in System Settings under Privacy & Security, protects the whole disk when the Mac is off or stolen.")
                Note("A safe copy is one ZIP file with everything: customers, history, follow-ups, work, files and pictures.")
                Flow { Button("Save a Safe Copy…") { files.saveCopy() }; Button("Bring Back…") { files.pickCopy() }; Button("Show in Finder") { files.show(model.keeper.file) } }.modifier(PaneButton()).disabled(model.isBusy)
                if let c = s.saved.last { Note("The last one: \(c.name), \(model.day(c.day)).") }
            }
            Pane(title: "Earlier versions") {
                Note(model.copies.isEmpty ? "None yet. The app makes them by itself while you work." : "The app makes them by itself. They hold everything but the files and pictures; those stay in the folder of the app.")
                CopyList(model: model, button: "Bring Back…") { model.ask(toRestore: $0) }
                if !model.copies.isEmpty { Button("Delete All Earlier Versions…") { isDeleting = true }.modifier(PaneButton()).disabled(model.isBusy) }
            }
            Pane(title: "Somebody wants to know what you have, or to be forgotten") {
                Note("At a customer, under More: “Pass On or Print” saves everything about them in one file. “Remove Completely” takes them out for good, also out of the earlier versions, and tells you what remains elsewhere.")
                Note("The app is a tool, not legal advice. What you must keep, for example for taxes, and for how long, depends on your country.")
            }
            Pane(title: "What this app does not do") {
                Note("It has no internet connection and sends nothing. A number, an e-mail address or a web address opens your own program, and only when you click it.")
            }
        }
        .onAppear { model.lookForCopies() }
        .alert("Delete all earlier versions?", isPresented: $isDeleting) {
            Button("Delete", role: .destructive) { model.deleteCopies() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This cannot be undone. Files of a former damage beside your data go too. Your present customers stay.") }
    }
}
/// The older copies with their day.
struct CopyList: View {
    let model: ClientsModel, button: String
    let use: (Keeper.Copy) -> Void
    var body: some View {
        ForEach(model.copies) { c in
            HStack { Text(verbatim: words(c)).font(.system(size: 13)).monospacedDigit(); Spacer(); Button(button) { use(c) }.modifier(PaneButton()).accessibilityLabel("\(button) \(words(c))") }
        }
    }
    private func words(_ c: Keeper.Copy) -> String { Day(text: String(c.stamp.prefix(10))).map { "\(model.style.day($0)), \(c.stamp.dropFirst(11).prefix(5).replacingOccurrences(of: ".", with: ":"))" } ?? c.stamp }
}
