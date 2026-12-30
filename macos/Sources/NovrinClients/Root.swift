import NovrinUI
import ClientsCore
import SwiftUI

struct RootView: View {
    @Bindable var model: ClientsModel
    let files: Files
    @State private var width = 1240.0
    private static let sections = Section.allCases.map { AppSection($0.rawValue, $0.title, emblem: $0.emblem, palette: $0.palette, atBottom: $0 == .settings) }
    var body: some View {
        Shell(Self.sections, current: Binding { model.section.rawValue } set: { model.section = Section(rawValue: $0) ?? .today }, compact: width < 1240) { id in
            VStack(spacing: 10) {
                if let p = model.saveProblem { Banner(text: p) }
                ForEach(Array(model.messages.enumerated()), id: \.offset) { n, text in Banner(text: text) { if model.messages.indices.contains(n) { model.messages.remove(at: n) } } }
                Group {
                    if model.isLoading { ProgressView("Your customers are being read…").controlSize(.large) } else if let f = model.fault { FaultPage(model: model, fault: f, files: files) } else {
                        switch Section(rawValue: id) ?? .today {
                        case .today: if model.document.isEmpty { BeginPage(model: model, files: files) } else { TodayPage(model: model) }
                        case .customers: if model.document.isEmpty { BeginPage(model: model, files: files) } else { CustomersPage(model: model, files: files) }
                        case .work: WorkPage(model: model)
                        case .touch: TouchPage(model: model)
                        case .files: ImportPage(model: model, files: files)
                        case .settings: SettingsPage(model: model, files: files)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .overlay(alignment: .bottom) { ToastView(model: model) }
        .environment(model).environment(\.skin, model.isLight ? .light : .dark)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .dropDestination(for: URL.self) { urls, _ in
            guard model.isReady, model.sheet == nil, let u = urls.first(where: \.isFileURL) else { return false }
            if urls.count > 1 { model.say("One file at a time: \(u.lastPathComponent) is read.") }
            return files.take(u)
        }
        .sheet(item: $model.sheet) { SheetView(model: model, files: files, sheet: $0) }
    }
}
private struct ToastView: View {
    let model: ClientsModel
    var body: some View {
        if let t = model.toast {
            HStack(spacing: 14) {
                Text(verbatim: t.text).font(.system(size: 13, weight: .medium)).lineLimit(3)
                if let b = t.button { Button(b) { model.hideToast(); t.run?() }.buttonStyle(.plain).font(.system(size: 13, weight: .bold)).foregroundStyle(Color(hex: 0x9FDCFF)) }
            }
            .foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 8).frame(minHeight: 38).background(Color(hex: 0x1A1730), in: .rect(cornerRadius: 19)).overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.25)))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 5).padding(.bottom, 18).padding(.horizontal, 40)
        }
    }
}
/// Nothing is there yet.
private struct BeginPage: View {
    let model: ClientsModel, files: Files
    var body: some View {
        Scroll(title: "Your customers", note: "Who they are, what was talked about, and what is to be done next.") {
            Pane(title: "To begin") {
                SettingLine(title: "Add the first customer", note: "A person or a company. A name is enough.") {
                    HStack { Button("New Company…") { model.sheet = .contact(Contact(.company, since: model.today), link: 0) }.modifier(PaneButton()); Button("New Person…") { model.sheet = .contact(Contact(.person, since: model.today), link: 0) }.buttonStyle(MainButton()) }
                }
                SettingLine(title: "Or read them from a file", note: "A table (CSV) or cards (vCard) from another program. You see everything before it is added.") { Button("Read a File…") { files.pickImport() }.modifier(PaneButton()) }
            }
            Pane(title: "Or look around first") {
                SettingLine(title: "An invented workshop", note: "With customers, history, follow-ups and work. ⌘Z takes it away again.") { Button("Show the Example") { model.addExample() }.modifier(PaneButton()) }
            }
            Pane(title: "Good to know") {
                Note("Everything stays on this Mac, and the app sends nothing. The file is not encrypted: turn on FileVault in System Settings, Privacy & Security, to protect the whole disk.")
                Note("The address book of macOS is not read.")
            }
        }
    }
}
/// The file cannot be used. It stays, and the user decides.
private struct FaultPage: View {
    let model: ClientsModel, fault: ClientsModel.Fault, files: Files
    @State private var isSure = false
    var body: some View {
        Scroll(title: fault.title) {
            Pane {
                Hint(text: fault.text)
                HStack(spacing: 8) { Button("Try Again") { model.load() }; Button("Show in Finder") { files.show(model.keeper.file) } }.modifier(PaneButton())
            }
            if fault.mayReplace {
                Pane(title: "Go on with an older copy") {
                    if model.copies.isEmpty { Note("There is no older copy.") }
                    CopyList(model: model, button: "Use") { model.goOn(with: $0) }
                    if !fault.isGone { Note("The damaged file is kept beside it, under another name.") }
                }
                Pane(title: "Or begin again") { Button("Start Empty…") { isSure = true }.modifier(PaneButton()) }
            }
        }
        .alert("Start with nothing?", isPresented: $isSure) {
            Button("Start Empty", role: .destructive) { model.goOn(with: nil) }
            Button("Cancel", role: .cancel) {}
        } message: { Text(fault.isGone ? "Older copies stay. The files of your customers stay for 30 days, should your data come back." : "The damaged file is kept beside it, under another name.") }
    }
}
