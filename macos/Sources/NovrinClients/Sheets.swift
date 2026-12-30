import ClientsCore
import NovrinUI
import SwiftUI

struct SheetView: View {
    let model: ClientsModel, files: Files, sheet: ClientsModel.Sheet
    var body: some View {
        let d = model.document
        Group {
            switch sheet {
            case .contact(let c, let link): ContactForm(model: model, old: c, link: link)
            case .link(let id): LinkForm(model: model, id: id, old: nil)
            case .changeLink(let l, let id): LinkForm(model: model, id: id, old: l)
            case .entry(let e): EntryForm(model: model, old: e)
            case .followUp(let f): FollowForm(model: model, old: f)
            case .later(let id): if let f = d.followUps[id: id] { LaterForm(model: model, f: f) }
            case .deal(let x): DealForm(model: model, old: x)
            case .steps: StepsForm(model: model)
            case .merge(let a, let b): MergeForm(model: model, a: a, b: b)
            case .findDouble(let id): FindForm(model: model, id: id)
            case .remove(let id): if let c = d.contacts[id: id] { RemoveForm(model: model, c: c) }
            case .erase(let id): if let c = d.contacts[id: id] { EraseForm(model: model, c: c) }
            case .erased(let e): ErasedForm(model: model, e: e)
            case .pass(let id): if let c = d.contacts[id: id] { PassForm(model: model, files: files, c: c) }
            case .bring(let j): BringForm(model: model, j: j)
            case .restore(let r): RestoreForm(model: model, r: r)
            }
        }
        .padding(22).background(Tone.paper).foregroundStyle(Tone.ink)
        .environment(model).environment(\.skin, .light).environment(\.colorScheme, .light).environment(\.palette, model.section.palette).tint(model.section.palette.main)
    }
}
/// A form with its buttons. What the app refuses is said in the form, and nothing has changed then.
struct Form<Content: View>: View {
    let model: ClientsModel, title: String, button: String
    var width: CGFloat = 460
    /// A long form scrolls inside this height.
    var height: CGFloat?
    /// What would be lost with Cancel.
    var loss: () -> String? = { nil }
    /// Only while the button may be used.
    let isReady: () -> Bool
    /// Changes the document, or throws why not. The text is said afterwards.
    let go: () throws -> String?
    @ViewBuilder let content: Content
    @State private var problem: String?
    @State private var isLeaving = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: title).font(.system(size: 18, weight: .semibold)).lineLimit(2).accessibilityAddTraits(.isHeader)
            if let height { ScrollView { VStack(alignment: .leading, spacing: 14) { content }.frame(width: width - 18, alignment: .leading).padding(.vertical, 2).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: height) } else { content }
            if let problem { Hint(text: problem) }
            HStack {
                Spacer()
                Button("Cancel") { if loss() != nil { isLeaving = true } else { model.sheet = nil } }.buttonStyle(PaperButton()).keyboardShortcut(.cancelAction)
                Button(button, action: end)
                .buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(!isReady() || !model.unread.isEmpty)
            }
        }
        .frame(width: width)
        // Return in a field of several lines too. Twice does no harm: the second finds no form
        .onSubmit { if isReady(), model.unread.isEmpty { end() } }
        .onChange(of: loss(), initial: true) { model.loss = loss() }
        .alert(loss() ?? "", isPresented: $isLeaving) {
            Button("Leave Without Them", role: .destructive) { model.sheet = nil }
            Button("Stay", role: .cancel) {}
        }
    }
    private func end() {
        // A day that is still being typed is taken over when its field ends; only then is the form read
        NSApp.keyWindow?.makeFirstResponder(nil)
        DispatchQueue.main.async { finish() }
    }
    private func finish() {
        guard isReady(), model.unread.isEmpty, model.sheet != nil else { return }
        do { try model.finish(go) } catch { problem = error.localizedDescription }
    }
}
struct Switch: View {
    let title: String
    @Binding var isOn: Bool
    init(_ t: String, _ b: Binding<Bool>) { (title, _isOn) = (t, b) }
    var body: some View { Toggle(isOn: $isOn) { Text(verbatim: title).font(.system(size: 13.5)) }.toggleStyle(.checkbox) }
}
/// The head of a form without the one button that ends it.
struct FormHead: View { let title: String; init(_ t: String) { title = t }; var body: some View { Text(verbatim: title).font(.system(size: 18, weight: .semibold)).lineLimit(2).accessibilityAddTraits(.isHeader) } }
/// Who it is about.
struct WhoLine: View {
    let model: ClientsModel
    var title = "Customer"
    @Binding var id: ID
    var not: Set<ID> = [], kind: Contact.Kind?
    var then: () -> Void = {}
    var body: some View { Labelled(title) { Finder(title: title, now: id == 0 ? "Choose…" : model.longName(id), find: { model.findContacts($0, not: not, kind: kind) }, choose: { id = $0; then() }, startsOpen: id == 0) } }
}
