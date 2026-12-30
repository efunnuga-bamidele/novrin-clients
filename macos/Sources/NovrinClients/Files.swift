import AppKit
import ClientsCore
import UniformTypeIdentifiers

/// Everything that leaves or enters the app: only files the user chooses.
@MainActor final class Files {
    let model: ClientsModel
    weak var window: NSWindow?
    private(set) var readers: [Reader] = []
    init(_ m: ClientsModel) { model = m; m.closing = { [weak self] gone in for r in self?.readers ?? [] where gone.contains(r.file) { r.window.close() } } }

    func show(_ u: URL) { NSWorkspace.shared.activateFileViewerSelecting([u]) }
    private func fail(_ s: String, _ e: any Error) { model.messages.append("\(s): \(e.localizedDescription)") }

    // MARK: In

    /// Any file may be chosen: what cannot be read is explained, instead of being grey.
    private func pick(_ message: String, _ prompt: String, _ go: (URL) -> Void) {
        let p = NSOpenPanel()
        (p.message, p.prompt) = (message, prompt)
        guard p.runModal() == .OK, let u = p.url else { return }
        go(u)
    }
    func pickImport() { pick("A table (CSV) or cards (vCard) with customers. The file is only read.", "Read") { model.bring($0) } }
    func pickFile(_ id: ID) { pick("A file for this customer. A copy of it is kept in the app.", "Add") { model.attach($0, to: id, asPicture: false) } }
    func pickPicture(_ id: ID) { pick("A picture of this customer. A smaller copy of it is kept in the app.", "Add") { model.attach($0, to: id, asPicture: true) } }
    func pickCopy() { pick("A safe copy of Novrin Clients (ZIP)", "Open") { openCopy($0) } }
    /// A file that was dropped on the window.
    func take(_ u: URL) -> Bool {
        let e = u.pathExtension.lowercased()
        if model.section == .customers, let c = model.contact { model.attach(u, to: c.id, asPicture: false); return true }
        if ["csv", "tsv", "txt", "vcf", "vcard"].contains(e) { model.bring(u); return true }
        model.say("Choose a customer first, then drop a file for them.")
        return false
    }
    func openCopy(_ u: URL) {
        Task {
            await model.busy {
                do {
                    let r = try await apart { () -> ClientsModel.Restore in
                        let v = try u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                        guard v.isRegularFile == true else { throw Refusal("This is not a file.") }
                        guard (v.fileSize ?? 0) <= Limits.archive else { throw Refusal("It is too large.") }
                        let a = try Archive.open(Data(contentsOf: u, options: .mappedIfSafe))
                        return .init(name: "“\(u.lastPathComponent)”", document: a.document, archive: a)
                    }
                    guard model.sheet == nil else { return }
                    model.sheet = .restore(r)
                } catch { fail("“\(u.lastPathComponent)” cannot be brought back", error) }
            }
        }
    }

    // MARK: Out

    private func save(_ name: String, _ type: UTType?, _ go: (URL) -> Void) {
        let p = NSSavePanel()
        if let type { p.allowedContentTypes = [type] }
        p.nameFieldStringValue = name
        guard p.runModal() == .OK, let u = p.url else { return }
        go(u)
    }
    private func isOwn(_ folder: URL) -> Bool {
        let own = model.keeper.folder.resolvingSymlinksInPath().path, there = folder.resolvingSymlinksInPath().path
        guard there == own || there.hasPrefix(own + "/") else { return false }
        model.messages.append("That folder belongs to the app itself. Choose another place.")
        return true
    }
    /// Written on a thread of its own: the place may be slow, or gone.
    private func write(_ said: String, to u: URL, _ make: @escaping @Sendable () throws -> [String], then: @escaping @MainActor () -> Void = {}) {
        if isOwn(u.deletingLastPathComponent()) { return }
        Task {
            await model.busy {
                do {
                    let gone = try await apart(make)
                    model.say(said, button: "Show in Finder") { [self] in show(u) }
                    if !gone.isEmpty { model.messages.append("\(gone.count) \(gone.count == 1 ? "file is" : "files are") gone or damaged and not in it: \(gone.prefix(6).joined(separator: ", "))\(gone.count > 6 ? " …" : "").") }
                    then()
                } catch { fail("The file could not be written", error) }
            }
        }
    }
    func saveCopy() { save("Novrin Clients \(model.today.text)", .zip) { saveCopy(to: $0) } }
    func saveCopy(to u: URL) {
        let d = model.document, k = model.keeper, note = SavedCopy(u.lastPathComponent, model.today)
        write("Safe copy saved", to: u, {
            let gone = Set(try Archive.write(d, files: { k.get($0) }, to: u))
            // By the names that the user knows
            return d.contacts.flatMap { c in ((c.picture.map { [$0] } ?? []) + c.files).filter { gone.contains($0.file) }.map { "\($0.name) (\(c.display))" } }
        }) { [self] in
            // Named later, when somebody is removed for good
            do { try model.edit { try $0.note { $0.saved = Array(($0.saved.filter { $0 != note } + [note]).suffix(50)) } } } catch { fail("The name of the copy could not be noted", error) }
        }
    }
    func saveTables() {
        let p = NSOpenPanel()
        (p.canChooseFiles, p.canChooseDirectories, p.canCreateDirectories) = (false, true, true)
        (p.message, p.prompt) = ("Where shall the folder with the tables go?", "Save Here")
        guard p.runModal() == .OK, let u = p.url else { return }
        saveTables(in: u)
    }
    /// Always a new folder: nothing that is there is written over.
    func saveTables(in place: URL) {
        if isOwn(place) { return }
        let d = model.document, b = model.book, name = "Novrin Clients tables \(model.today.text)"
        Task {
            await model.busy {
                do {
                    let (made, count) = try await apart { () -> (URL, Int) in
                        let all = Export.all(d, b)
                        var u = place.appendingPathComponent(name, isDirectory: true), n = 2
                        while true {
                            do { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: false); break } catch CocoaError.fileWriteFileExists where n < 1_000 { u = place.appendingPathComponent("\(name) (\(n))", isDirectory: true); n += 1 }
                        }
                        for f in all { try f.data.write(to: u.appendingPathComponent(f.name), options: .withoutOverwriting) }
                        return (u, all.count)
                    }
                    model.say("\(count) tables saved", button: "Show in Finder") { [self] in show(made) }
                } catch { fail("The tables could not be saved", error) }
            }
        }
    }
    func saveCards() { save("Customers \(model.today.text)", .vCard) { saveCards(model.document.contacts.map(\.id), isFull: true, to: $0) } }
    func saveCard(_ id: ID, isFull: Bool) { save(Attachments.fileName(model.document.name(id)), .vCard) { saveCards([id], isFull: isFull, to: $0) } }
    func saveCards(_ ids: [ID], isFull: Bool, to u: URL) {
        let d = model.document, b = model.book, k = model.keeper, all = ids.compactMap { d.contacts[id: $0] }
        write(all.count == 1 ? "Card saved" : "\(all.count) cards saved", to: u, { try CardFile.write(all, d, book: b, isFull: isFull) { k.get($0) }.write(to: u, options: .atomic); return [] })
    }
    func savePaper(_ id: ID, withPrivate: Bool, withHistory: Bool) {
        guard let p = Paper(id, model, withPrivate: withPrivate, withHistory: withHistory) else { return }
        save(p.fileName, .pdf) { savePaper(p, to: $0) }
    }
    func savePaper(_ p: Paper, to u: URL) { let d = p.pdf(); write("PDF saved", to: u, { try d.write(to: u, options: .atomic); return [] }) }
    func printPaper(_ id: ID, withPrivate: Bool, withHistory: Bool) {
        guard let p = Paper(id, model, withPrivate: withPrivate, withHistory: withHistory), let w = window else { return }
        p.operation().runModal(for: w, delegate: nil, didRun: nil, contextInfo: nil)
    }
    func saveAll(_ id: ID) { save(Attachments.fileName("About \(model.document.name(id))"), .zip) { saveAll(id, to: $0) } }
    /// Everything about one customer, to be handed over.
    func saveAll(_ id: ID, to u: URL) {
        let d = model.document, b = model.book, k = model.keeper, day = model.today
        guard let c = d.contacts[id: id], let p = Paper(id, model, withPrivate: true, withHistory: true) else { return }
        let sheet = p.pdf()
        write("Everything about \(c.display) saved", to: u, { try Dossier(id, d, b, today: day).write(sheet: sheet, card: CardFile.write([c], d, book: b, isFull: true) { k.get($0) }, files: { k.get($0) }, to: u) })
    }

    // MARK: Files of a customer

    func open(_ a: Attachment, _ c: Contact) {
        switch Attachments.way(a) {
        case .pdf, .picture, .text:
            if let r = readers.first(where: { $0.file == a.file }) { r.window.makeKeyAndOrderFront(nil); return }
            let r = Reader(a, title: "\(a.name), \(c.display)", keeper: model.keeper, isQuiet: window?.ignoresMouseEvents == true)
            r.onClose = { [weak self, weak r] in self?.readers.removeAll { $0 === r } }
            readers.append(r)
        case .elsewhere:
            let k = model.keeper
            Task {
                await model.busy {
                    do {
                        let u = try await apart { try k.lend(a) }
                        if model.world.open(u) { model.say("Opened as a copy. Changes in it do not come back into the app.") } else { model.say("There is no program on this Mac for it. You can save it.") }
                    } catch { fail("“\(a.name)” cannot be opened", error) }
                }
            }
        case .onlySave: model.say("The app does not open this kind of file, because it could run something. You can save it.")
        }
    }
    func saveFile(_ a: Attachment) { save(Attachments.fileName(a.name, 150), nil) { saveFile(a, to: $0) } }
    func saveFile(_ a: Attachment, to u: URL) {
        let k = model.keeper
        write("File saved", to: u, { guard let d = k.get(a.file) else { throw Refusal("“\(a.name)” is not there any more, or was changed outside the app.") }; try d.write(to: u, options: .atomic); return [] })
    }
    func closeReaders() { for r in readers { r.window.close() } }
}
