import AppKit
import ClientsCore
import NovrinKit
import Observation

enum Section: String, CaseIterable, Sendable {
    case today, customers, work, touch, files, settings
    var title: String { switch self { case .touch: "In Touch"; case .files: "Import"; default: rawValue.capitalized } }
}
/// The clock, the place, and the way out. Tests bring their own.
struct World {
    var now: () -> Date = { Date() }
    var zone: () -> TimeZone = { TimeZone.autoupdatingCurrent }
    /// To the user's own programs.
    var open: @MainActor (URL) -> Bool = { NSWorkspace.shared.open($0) }
}

@MainActor @Observable final class ClientsModel {
    /// Why there is nothing to work with. The file stays as it is.
    struct Fault: Equatable { var title, text: String, mayReplace: Bool, isGone = false }
    struct Toast: Identifiable { let id = UUID(); var text: String, button: String?; var run: (@MainActor () -> Void)? }
    enum Permission: Sendable { case notAsked, allowed, denied }
    /// A form. What is typed goes into the document with its button, as one step.
    enum Sheet: Identifiable {
        case contact(Contact, link: ID), link(ID), changeLink(ClientsCore.Link, ID), entry(Entry), followUp(FollowUp), later(ID), deal(Deal), steps
        case merge(ID, ID), findDouble(ID), remove(ID), erase(ID), erased(Erased), pass(ID)
        case bring(ImportJob), restore(Restore)
        var id: String {
            switch self {
            case .contact(let c, _): "contact \(c.id) \(c.kind)"; case .link(let x): "link \(x)"; case .changeLink(let l, _): "change link \(l.id)"; case .entry(let e): "entry \(e.id)"; case .followUp(let f): "follow-up \(f.id)"; case .later(let x): "later \(x)"; case .deal(let x): "deal \(x.id)"; case .steps: "steps"
            case .merge(let a, let b): "merge \(a) \(b)"; case .findDouble(let x): "find \(x)"; case .remove(let x): "remove \(x)"; case .erase(let x): "erase \(x)"; case .erased(let e): "erased \(e.id)"; case .pass(let x): "pass \(x)"
            case .bring(let j): "import \(j.id)"; case .restore(let r): "restore \(r.id)"
            }
        }
    }
    /// A copy that waits for a yes, with its files.
    struct Restore: Identifiable { let id = UUID(); var name: String, document: Document; var archive: Archive.Opened? }
    /// What was done when somebody was removed for good.
    struct Erased: Identifiable { let id = UUID(); var name: String; var done: Keeper.Cleaned? = nil; var problem: String? = nil; var isAlso: Bool; enum Resumed { case no, named, nameless }; /// It had been interrupted. Of somebody who is out of the file already the app knows no name.
        var resumed = Resumed.no; /// Nil while it is looked for.
        var mentions: Int? = nil }

    let keeper: Keeper
    @ObservationIgnored let world: World
    private(set) var editor = Editor(fresh: Style(), currency: "EUR")
    private(set) var book = Book()
    /// The customers in the list, as they are searched and sorted.
    private(set) var shown: [Book.Hit] = []
    private(set) var fault: Fault?
    private(set) var copies: [Keeper.Copy] = []
    /// A large file is being read.
    private(set) var isLoading = false
    private(set) var today: Day

    var section = Section.today { didSet { if section != oldValue { hideToast() } } }
    var query = "" { didSet { if query != oldValue { list() } } }
    var kind: Contact.Kind? { didSet { if kind != oldValue { list() } } }
    var tag = "" { didSet { if tag != oldValue { list() } } }
    var sorting = Book.Sorting.name { didSet { if sorting != oldValue { list() } } }
    var isUp = true { didSet { if isUp != oldValue { list() } } }
    var contactID: ID?
    /// The pairs that may be the same; nil before they were looked for.
    private(set) var doubles: Doubles?
    var sheet: Sheet? {
        didSet {
            unread = [:]
            loss = nil
        }
    }
    var isLight = false
    var messages: [String] = []
    /// The data could not be saved; goes by itself.
    private(set) var saveProblem: String?
    private(set) var toast: Toast?
    /// Fields of the form with something that cannot be read.
    var unread: [UUID: String] = [:]
    /// What the open form would lose, for the question when quitting.
    @ObservationIgnored var loss: String?
    /// Goes up when the search field is wanted.
    private(set) var searches = 0
    func startSearch() { section = .customers; searches += 1 }
    /// What takes a while just now.
    private(set) var isBusy = false
    var permission = Permission.notAsked
    /// After every change: the notices are planned anew.
    @ObservationIgnored var changed: () -> Void = {}

    @ObservationIgnored private var savedRevision = 0
    /// Removals that are not finished: they wait until the file is saved without the person.
    @ObservationIgnored private var erasures: [Erasure] = []
    /// Those of which something is still on the disk, because it could not be written.
    @ObservationIgnored private var owed: [Erasure] = []
    /// Windows with these files are closed.
    @ObservationIgnored var closing: ([String]) -> Void = { _ in }
    @ObservationIgnored private var isTidying = false
    /// The user began something that quitting would end in the middle.
    var isAtWork: Bool { isBusy && !isTidying && !isErasing }
    /// A file is being read; for the button that stops it.
    private(set) var reading: Halt?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var fading: Task<Void, Never>?
    @ObservationIgnored private var unsavedSince: ContinuousClock.Instant?
    @ObservationIgnored var saveDelay = Duration.milliseconds(500)
    @ObservationIgnored var longestDelay = Duration.seconds(3)

    init(keeper: Keeper, world: World = World()) {
        (self.keeper, self.world) = (keeper, world)
        today = Day(world.now(), in: world.zone())
        load()
    }
    var document: Document { editor.document }
    var style: Style { document.settings.style }
    var contact: Contact? { contactID.flatMap { document.contacts[id: $0] } }
    /// This moment, by the clock on the wall.
    var now: Stamp {
        let c = Day.calendar(world.zone()).dateComponents([.hour, .minute], from: world.now())
        return Stamp(Day(world.now(), in: world.zone()), (c.hour ?? 0) * 60 + (c.minute ?? 0))
    }
    /// At midnight, after sleep, when the clock or the zone was changed, and before each change.
    func tick() { let d = now.day; if d != today { today = d; list(); changed() } }
    /// The zone or the calendar of the Mac is another: the notices are planned anew, also on the same day.
    func zoneChanged() { tick(); changed() }
    func day(_ d: Day) -> String { style.day(d) }
    func money(_ m: Money, _ c: String) -> String { style.money(m, Currency(c)) }

    // MARK: Files

    private func begin() { editor = Editor(fresh: Style(.usual), currency: Locale.current.currency?.identifier ?? "EUR", revision: editor.revision + 1); book = Book(editor.document) }
    private struct Read: Sendable { var loaded: Keeper.Loaded; var editor: Editor? = nil; var book: Book? = nil; var problem: String? = nil }
    nonisolated private static func read(_ k: Keeper, _ revision: Int) -> Read {
        let l = k.load()
        guard case .document(let d) = l else { return Read(loaded: l) }
        do throws(Refusal) { return Read(loaded: l, editor: try Editor(d, revision: revision), book: Book(d)) } catch { return Read(loaded: l, problem: error.text) }
    }
    /// A large file is read on a thread of its own, so that the window is there at once.
    func load() {
        guard !isLoading else { return }
        fault = nil
        let k = keeper, next = editor.revision + 1, size = (try? FileManager.default.attributesOfItem(atPath: k.file.path)[.size] as? Int) ?? 0
        if size < 3_000_000 { take(Self.read(k, next)); return }
        isLoading = true
        Task {
            let r = try? await apart { Self.read(k, next) }
            isLoading = false
            if let r { take(r) }
        }
    }
    private func take(_ r: Read) {
        switch r.loaded {
        case .fresh: begin()
        case .document: if let e = r.editor, let b = r.book { (editor, book) = (e, b) } else { fault = Fault(title: "Your data could not be opened", text: r.problem ?? "", mayReplace: true) }
        case .missing: fault = Fault(title: "The file with your data is gone", text: "Novrin Clients has kept your customers here before, but “\(keeper.file.lastPathComponent)” is not there any more. Perhaps it was moved or removed. Put it back and try again, or go on with an older copy.", mayReplace: true, isGone: true)
        case .trouble(let t): fault = Fault(title: "Your data could not be opened", text: t.text + " The file was not touched.", mayReplace: { if case .newer = t { false } else { true } }())
        case .unreadable(let why): fault = Fault(title: "Your data could not be read", text: why + " The file was not touched.", mayReplace: false)
        }
        savedRevision = editor.revision
        copies = keeper.copies()
        list()
        changed()
        if fault == nil { tidyUp() }
    }
    /// What an interrupted removal left, and files that nothing uses any more.
    private func tidyUp() {
        let k = keeper, noted = k.unfinished()
        if !noted.isEmpty { resume(noted); return }
        let d = document
        // Nothing is added meanwhile: a new file is on the disk before the document speaks of it
        (isBusy, isTidying) = (true, true)
        Task {
            _ = try? await apart { k.sweep(present: d) }
            (isBusy, isTidying) = (false, false)
        }
    }
    /// The user had confirmed it, so it is finished, also when it had not even been saved. What was done is said as always.
    private func resume(_ noted: [Erasure]) {
        var names: [String] = [], all: [Erasure] = []
        for e in noted {
            let some = document.contacts.filter(e.isThem)
            for x in document.contacts where e.isAbout(x) && !e.isThem(x) { messages.append("Somebody whom you removed completely is part of \(x.display) in this older copy, because the two were merged then. \(x.display) was not removed. Look at the card yourself.") }
            if some.isEmpty { all.append(e) }
            for c in some {
                do { try edit { try $0.erase(contact: c.id) }; names.append(c.display); all.append(Erasure(c, isAlso: e.isAlso)) } catch { messages.append("\(c.display) could not be removed completely: \(error.localizedDescription)") }
            }
        }
        guard !all.isEmpty else { return }
        erasures = all
        let gone = all.compactMap(\.who)
        said(Erased(name: names.isEmpty ? "The customer" : names.joined(separator: ", "), isAlso: all.contains(where: \.isAlso), resumed: names.isEmpty ? .nameless : .named), gone)
        (isBusy, isErasing) = (true, true)
        // Also when nothing is to be saved: the cleaning goes with the saving
        savedRevision = -1
        save()
    }
    private func said(_ e: Erased, _ gone: [Contact]) {
        sheet = .erased(e)
        guard !gone.isEmpty else { return }
        Task {
            var n = 0
            for c in gone { n += await mentions(of: c).count }
            if case .erased(var x) = sheet, x.id == e.id { x.mentions = n; sheet = .erased(x) }
        }
    }
    /// After a damaged file: with an older copy, or with nothing.
    func goOn(with copy: Keeper.Copy?) {
        do {
            let new = try copy.map { try Editor(keeper.read($0), revision: editor.revision + 1) }
            let kept = try keeper.setAside()
            if let new { editor = new; book = Book(new.document) } else { begin() }
            fault = nil
            savedRevision = -1
            if let kept { messages.append("The damaged file is kept as “\(kept.lastPathComponent)”.") }
            refresh()
            saveNow()
            tidyUp()
        } catch { messages.append("That did not work: \(error.localizedDescription)") }
    }
    /// Everything is replaced. What is here now stays as an older copy, and the step can be undone.
    /// First the files of the copy, then the document: it never speaks of a file that did not arrive.
    func restore(_ r: Restore) async -> Bool {
        guard isFree else { return false }
        guard saveNow() else { messages.append("Nothing was brought back, because the present state could not be saved first. \(saveProblem ?? "")"); return false }
        let k = keeper
        return await heavy("The copy is back", { e in
            try Check.document(r.document)
            try k.keepCopy()
            if let a = r.archive { for f in a.files { try autoreleasepool { try k.put(a.file(f), as: f) } } }
            try e.replaceAll(with: r.document)
        }, failed: "Nothing was brought back") { [self] in
            saveNow()
            copies = keeper.copies()
            // Whoever the user brought back on purpose is not removed again at the next start
            let there = document.contacts
            owed.removeAll { e in there.contains(where: e.isAbout) }
            do { try keeper.remember(owed) } catch { messages.append("A small file beside the data could not be written: \(error.localizedDescription)") }
            if let n = r.archive?.missing, n > 0 { messages.append("\(n) \(n == 1 ? "file was" : "files were") missing in the copy already.") }
        }
    }
    func ask(toRestore copy: Keeper.Copy) {
        do { sheet = .restore(Restore(name: "the copy of \(copy.stamp.prefix(16).replacingOccurrences(of: ".", with: ":"))", document: try keeper.read(copy))) } catch { messages.append("The copy cannot be opened: \(error.localizedDescription)") }
    }
    func lookForCopies() { copies = keeper.copies() }
    func deleteCopies() {
        do {
            let stay = try keeper.deleteOthers()
            if stay.isEmpty { say("The older copies are deleted") } else { messages.append("These could not be deleted: \(stay.joined(separator: ", "))") }
        } catch { messages.append("The older copies could not be deleted: \(error.localizedDescription)") }
        copies = keeper.copies()
    }

    var isReady: Bool { fault == nil && !isLoading }
    var isSaved: Bool { fault != nil || isLoading || savedRevision == editor.revision }
    private func take(_ s: Keeper.Saved, _ revision: Int) {
        savedRevision = max(savedRevision, revision)
        saveProblem = nil
        if let e = s.elsewhere { messages.append("Another program had changed the file with your data. Its version is kept as “\(e.lastPathComponent)”; yours goes on.") }
        if let w = s.warning, !messages.contains(w) { messages.append(w) }
    }
    private func failed(_ e: any Error) {
        saveProblem = "Your last changes are not saved: \(e.localizedDescription) Novrin Clients goes on trying."
        if case .erased(var x) = sheet, x.done == nil { x.problem = saveProblem; sheet = .erased(x) }
        endErasing()
        waiting?.cancel()
        waiting = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(20))) != nil else { return }
            self?.save()
        }
    }
    private func saveSoon() {
        waiting?.cancel()
        let now = ContinuousClock.now, since = unsavedSince ?? now, moment = min(now + saveDelay, since + longestDelay)
        unsavedSince = since
        waiting = Task { [weak self] in
            guard (try? await Task.sleep(until: moment, clock: .continuous)) != nil else { return }
            self?.save()
        }
    }
    func save() {
        guard saving == nil, !isSaved else { return }
        waiting?.cancel()
        unsavedSince = nil
        // The state before a removal still has the person: it does not become an older copy
        let d = document, revision = editor.revision, all = erasures
        saving = Task {
            let result: Result<(Keeper.Saved, [Keeper.Cleaned]), any Error>
            do { result = .success(try await apart { [keeper] in (try keeper.save(d, revision: revision, withoutCopy: !all.isEmpty), all.map { keeper.clean($0, present: d) }) }) } catch { result = .failure(error) }
            saving = nil
            switch result {
            case .success(let (s, c)): take(s, revision); cleaned(all, c); if !isSaved { save() }
            case .failure(let e): if savedRevision < revision { failed(e) }
            }
        }
    }
    /// Before it returns, everything is on the disk, or `saveProblem` says why not.
    @discardableResult func saveNow() -> Bool {
        waiting?.cancel()
        unsavedSince = nil
        while !isSaved {
            let revision = editor.revision, all = erasures, d = document
            do { take(try keeper.save(d, revision: revision, withoutCopy: !all.isEmpty), revision); cleaned(all, all.map { keeper.clean($0, present: d) }) } catch { failed(error); return false }
        }
        return true
    }
    private func cleaned(_ all: [Erasure], _ c: [Keeper.Cleaned]) {
        guard !all.isEmpty else { return }
        endErasing()
        erasures.removeAll(where: all.contains)
        // What could not be written or deleted is tried again at the next start
        owed = owed.filter { o in !all.contains { $0.keys == o.keys } } + zip(all, c).filter { $1.isOwed }.map { e, x in var e = e; e.files = x.files.union(e.files).sorted(); return e }
        do { try keeper.remember(owed + erasures) } catch { messages.append("A small file beside the data could not be written: \(error.localizedDescription)") }
        copies = keeper.copies()
        // The answer to the user, wherever the saving was done
        if case .erased(var e) = sheet, e.done == nil, var last = c.last { if e.resumed != .no { last = c.reduce(into: Keeper.Cleaned()) { $0.add($1) } }; (e.done, e.problem) = (last, nil); sheet = .erased(e) } else { for x in c where !x.problems.isEmpty { messages += x.problems } }
    }

    // MARK: Changes

    @discardableResult func edit<T>(_ body: (inout Editor) throws -> T) rethrows -> T? {
        guard isReady else { return nil }
        tick()
        let before = editor.revision
        defer { if editor.revision != before { refresh(); saveSoon() } }
        return try body(&editor)
    }
    /// What the app refuses is said, and nothing has changed then.
    @discardableResult func attempt(_ body: (inout Editor) throws -> Void) -> Bool {
        do { return try edit(body) != nil } catch { say(error.localizedDescription); return false }
    }
    /// With a button to take it back.
    @discardableResult func attempt(_ said: String, _ body: (inout Editor) throws -> Void) -> Bool {
        let before = editor.revision
        guard attempt(body) else { return false }
        if editor.revision != before { sayUndo(said, since: before) }
        return true
    }
    /// The button of a form.
    func finish(_ go: () throws -> String?) throws {
        let before = editor.revision, said = try go()
        sheet = nil
        if let said { sayUndo(said, since: before) }
    }
    func undo() { guard !isBusy else { return }; if let t = edit({ $0.undo() }) ?? nil { say("Undone: \(t)") } }
    func redo() { guard !isBusy else { return }; if let t = edit({ $0.redo() }) ?? nil { say("Done again: \(t)") } }
    func refresh() {
        let d = document
        book.update(d)
        if let c = contactID, d.contacts[id: c] == nil { contactID = nil }
        if !tag.isEmpty, !book.tags.contains(where: { Words.fold($0) == Words.fold(tag) }) { tag = "" }
        // Pairs of which one is gone, or that were said to be apart, are no question any more
        if doubles != nil { let apart = Set(d.apart); pairs = pairs.filter { d.contacts[id: $0.a] != nil && d.contacts[id: $0.b] != nil && !apart.contains($0.id) } }
        list()
        changed()
    }
    private(set) var pairs: [Doubles.Pair] = []
    private func list() { shown = book.sorted(book.find(query, kind: kind, tag: tag), by: sorting, up: isUp) }
    /// Return in the search field.
    func goToSearched() { if let f = shown.first { contactID = f.id } }
    func go(_ id: ID) {
        guard document.contacts[id: id] != nil else { return }
        if !shown.contains(where: { $0.id == id }) { (query, kind, tag) = ("", nil, "") }
        contactID = id
        section = .customers
    }
    func findContacts(_ q: String, not: Set<ID> = [], kind: Contact.Kind? = nil) -> (some: [(id: ID, text: String)], count: Int) {
        let all = book.find(q, kind: kind).filter { !not.contains($0.id) && !$0.inHistory }
        // Whose own name begins like this comes before a company that only has such a person: Return takes the first
        let words = q.split(whereSeparator: \.isWhitespace).map { Words.fold(String($0)) }
        func isNamed(_ x: Book.Hit) -> Bool { let n = Words.fold(document.name(x.id)).split(separator: " "); return words.allSatisfy { w in n.contains { $0.hasPrefix(w) } } }
        let first = words.isEmpty ? [] : all.filter(isNamed), top = Set(first.prefix(60).map(\.id))
        let ids = first.prefix(60).map(\.id) + all.lazy.map(\.id).filter { !top.contains($0) }.prefix(60 - top.count)
        return (zip(ids, apartNames(ids)).map { ($0, $1) }, all.count)
    }
    /// Two of the same name are told apart by what else is known.
    func apartNames(_ ids: [ID]) -> [String] {
        var out = ids.map(longName), n: [String: Int] = [:]
        for x in out { n[x, default: 0] += 1 }
        for i in out.indices where n[out[i]]! > 1 { if let c = document.contacts[id: ids[i]] { out[i] += ", " + (c.emails.first?.text ?? c.phones.first?.text ?? "added on \(day(c.since))") } }
        return out
    }
    /// With the company, or the place, to tell two apart.
    func longName(_ id: ID) -> String {
        guard let c = document.contacts[id: id] else { return "" }
        let more = c.kind == .person ? book.company(id)?.name ?? c.addresses.first?.city ?? "" : c.addresses.first?.city ?? ""
        return c.display + (more.isEmpty ? "" : ", \(more)")
    }
    func addExample() {
        let e = Sample.document(style: style, currency: document.settings.currency, today: today)
        if attempt("The example is here", { try $0.replaceAll(with: e) }) { contactID = document.contacts.first?.id }
    }

    /// One slow thing at a time.
    func busy(_ go: () async -> Void) async {
        guard !isBusy else { say("One moment, something else is still being done."); return }
        isBusy = true
        await go()
        isBusy = false
    }
    /// A change of very many things, worked out on a thread of its own and then taken over as a whole.
    @discardableResult func heavy(_ said: String?, _ body: @escaping @Sendable (inout Editor) throws -> Void, failed: String, then: () -> Void = {}) async -> Bool {
        guard isReady, !isBusy else { say("One moment, something else is still being done."); return false }
        isBusy = true
        defer { isBusy = false }
        tick()
        let e = editor, b = book
        do {
            let (new, list) = try await apart { () -> (Editor, Book) in
                var (e, b) = (e, b)
                try body(&e)
                b.update(e.document)
                return (e, b)
            }
            guard editor.revision == e.revision else { throw Refusal("Something else was changed meanwhile. Please try again.") }
            (editor, book) = (new, list)
            refresh(); saveSoon()
            if let said { sayUndo(said, since: e.revision) }
            then()
            return true
        } catch { messages.append("\(failed): \(error.localizedDescription)"); return false }
    }

    // MARK: Follow-ups

    func finish(_ f: FollowUp, stop: Bool = false) {
        let before = editor.revision, day = today
        var r = Editor.Finished()
        guard attempt({ r = try $0.finish(followUp: f.id, today: day, stop: stop) }) else { return }
        var t = "Done"
        if let n = r.next { t += ". The next time: \(self.day(n))" }
        if r.missed > 0 { t += ". \(r.missed) \(r.missed == 1 ? "date was" : "dates were") passed over" }
        if r.isOver { t += ". It does not come again, because the calendar of the app ends in 2200" }
        sayUndo(t, since: before)
    }
    func postpone(_ f: FollowUp, to d: Day) { attempt("Later: \(day(d))") { try $0.postpone(followUp: f.id, to: d) } }

    // MARK: Doubles

    func lookForDoubles() async {
        let d = document
        await busy {
            do {
                let x = try await apart { try Doubles(d) }
                (doubles, pairs) = (x, x.pairs)
                refresh()
            } catch { messages.append("That did not work: \(error.localizedDescription)") }
        }
    }

    // MARK: Removing for good

    /// Out of the data, the undo list, the file, the files of customers, and the older copies.
    func erase(_ id: ID, isAlso: Bool) {
        guard isFree, let c = document.contacts[id: id] else { return }
        let e = Erasure(c, isAlso: isAlso)
        do {
            // Written down first, so that a crash cannot leave half of it undone
            try keeper.remember(owed + erasures + [e])
            try edit { try $0.erase(contact: id) }
        } catch { try? keeper.remember(owed + erasures); sheet = nil; messages.append("Nothing was removed: \(error.localizedDescription)"); return }
        erasures.append(e)
        hideToast()
        query = ""
        closing(c.stored)
        said(Erased(name: c.display, isAlso: isAlso), [c])
        // Older copies can be large. Nothing else happens to the files meanwhile. A saving that is under way still has the person; this one comes after it
        (isBusy, isErasing) = (true, true)
        save()
    }
    /// Where texts about others have the name. On a thread: it goes through everything.
    func mentions(of c: Contact) async -> Traces.Found { let d = document; return await (try? apart { Traces.mentions(of: c, in: d) }) ?? ([], 0) }
    @ObservationIgnored private var isErasing = false
    private func endErasing() { if isErasing { (isBusy, isErasing) = (false, false) } }
    /// Files may come and go.
    private var isFree: Bool {
        guard isReady else { return false }
        if isBusy || !erasures.isEmpty { say("One moment, something else is still being done."); return false }
        return true
    }

    // MARK: Files of a customer

    func attach(_ u: URL, to id: ID, asPicture: Bool) {
        guard isFree, document.contacts[id: id] != nil else { return }
        isBusy = true
        let k = keeper
        Task {
            defer { isBusy = false }
            do {
                let a = try await apart { () -> Attachment in
                    let isOpen = u.startAccessingSecurityScopedResource()
                    defer { if isOpen { u.stopAccessingSecurityScopedResource() } }
                    let (a, d) = try asPicture ? Attachments.picture(u) : Attachments.file(u)
                    // On the disk before the customer speaks of it
                    try k.put(d, as: a.file)
                    return a
                }
                attempt(asPicture ? "Picture added" : "File added") { e in
                    try e.edit(id, asPicture ? "Add Picture" : "Add File") { c in
                        if asPicture { c.picture = a; return }
                        guard !c.files.contains(where: { $0.file == a.file }) else { throw Refusal("This customer has this file already.") }
                        c.files.append(a)
                    }
                }
            } catch { messages.append("“\(u.lastPathComponent)” was not added. \(error.localizedDescription)") }
        }
    }

    // MARK: Reading files

    /// Nothing is added before the user has seen it.
    func bring(_ u: URL) {
        guard isFree else { return }
        let day = today, h = Halt()
        (isBusy, reading, section) = (true, h, .files)
        Task {
            defer { (isBusy, reading) = (false, nil) }
            do {
                let (source, data) = try await apart { () -> (ImportJob.Source, Data) in
                    let isOpen = u.startAccessingSecurityScopedResource()
                    defer { if isOpen { u.stopAccessingSecurityScopedResource() } }
                    let data = try Attachments.read(u, most: Limits.cards)
                    let isCard = ["vcf", "vcard"].contains(u.pathExtension.lowercased()) || (try? Attachments.text(Data(data.prefix(400))))?.uppercased().contains("BEGIN:VCARD") == true
                    return (isCard ? .cards(try CardFile(data, today: day, halt: h)) : .table(try ClientsCore.Sheet(data, today: day)), data)
                }
                try h.check()
                guard isReady, sheet == nil else { return }
                let j = ImportJob(u.lastPathComponent, data, source)
                j.work(self)
                sheet = .bring(j)
            } catch { if h.isStopped { say("Stopped. Nothing was added.") } else { messages.append("“\(u.lastPathComponent)” was not read. \(error.localizedDescription)") } }
        }
    }
    func take(_ j: ImportJob) async {
        let all = j.chosenLines, tag = Words.clean(j.tag), k = keeper
        guard !all.isEmpty else { return }
        let box = Box(), before = editor.revision
        let ok = await heavy(nil, { e in
            var photos: [Int: Attachment] = [:]
            for x in all where x.choice != .leave { if let p = x.draft.photo { let a = Attachment(name: "Picture.jpg", file: Attachments.name(p), bytes: p.count); try k.put(p, as: a.file); photos[x.draft.line] = a } }
            let r = try e.take(all, photos: photos, tag: tag)
            box.set(r)
        }, failed: "Nothing was added")
        guard ok, let r = box.result else { return }
        sheet = nil
        (query, kind, self.tag) = ("", nil, tag)
        section = .customers
        var t = "\(r.added) added"
        if r.companies > 0 { t += ", \(r.companies) \(r.companies == 1 ? "company" : "companies") made" }
        if r.joined > 0 { t += ", \(r.joined) filled up" }
        if r.same > 0 { t += ", \(r.same) with nothing new" }
        if r.left > 0 { t += ", \(r.left) left out" }
        sayUndo(t, since: before)
        messages += r.notes
    }
    private final class Box: @unchecked Sendable { private let lock = NSLock(); private var r: Incoming.Result?; func set(_ x: Incoming.Result) { lock.withLock { r = x } }; var result: Incoming.Result? { lock.withLock { r } } }

    // MARK: Out to other programs, only after a click

    func call(_ s: String, _ id: ID) { reach(Outside.call(s), "This is not a number that can be dialled.", Entry(contact: id, .call, at: now, "")) }
    func mail(_ s: String, _ id: ID) { reach(Outside.mail(s), "This is not an e-mail address.", Entry(contact: id, .message, at: now, "")) }
    func browse(_ s: String) { if let a = WebAddress(s) { if !world.open(a.url) { say("There is no program on this Mac for it.") } } else { say("This is not a web address.") } }
    private func reach(_ u: URL?, _ wrong: String, _ e: Entry) {
        guard let u else { say(wrong); return }
        guard world.open(u) else { say("There is no program on this Mac for it."); return }
        say(e.kind == .call ? "Handed to your telephone program" : "Handed to your mail program", button: "Write It Down…") { [weak self] in guard let self, sheet == nil, document.contacts[id: e.contact] != nil else { return }; sheet = .entry(e) }
    }

    // MARK: Telling

    func say(_ text: String, button: String? = nil, _ run: (@MainActor () -> Void)? = nil) {
        toast = Toast(text: text, button: button, run: run)
        fading?.cancel()
        fading = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(button == nil ? 6 : 10))) != nil else { return }
            self?.toast = nil
        }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }
    /// The button takes back exactly this step, not one that came after it.
    /// Without the button when nothing has changed since `before`: it would take back something else.
    private func sayUndo(_ text: String, since before: Int) {
        let revision = editor.revision
        guard revision != before else { say(text); return }
        say(text, button: "Undo") { [weak self] in
            guard let self else { return }
            if editor.revision == revision { undo() } else { say("Something else was changed since. ⌘Z goes back step by step.") }
        }
    }
    func hideToast() { toast = nil }
}

/// A file with customers on its way in.
@MainActor @Observable final class ImportJob: Identifiable {
    enum Source: Sendable { case table(ClientsCore.Sheet), cards(CardFile) }
    let id = UUID(), name: String
    private(set) var source: Source
    private(set) var drafts: [Incoming.Draft] = []
    private(set) var matches: [Incoming.Match] = []
    private(set) var unread: [(line: Int, why: String)] = []
    private(set) var isWorking = true
    private(set) var problem: String?
    /// What the user chose instead of what is proposed.
    var chosen: [Int: Incoming.Choice] = [:]
    /// Nil is add to them.
    var forKnown = Incoming.Choice.join { didSet { if forKnown != oldValue { chosen = [:] } } }
    var tag = ""
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var halt = Halt()
    private let data: Data
    init(_ name: String, _ data: Data, _ s: Source) { (self.name, self.data, source) = (name, data, s) }
    /// Taken apart in another way than the app guessed.
    func read(_ m: ClientsModel, letters: Letters, separator: String) {
        let data = data, day = m.today, isTable = if case .table = source { true } else { false }
        work(m) { h in isTable ? .table(try ClientsCore.Sheet(data, letters: letters, separator: separator, today: day)) : .cards(try CardFile(data, letters: letters, today: day, halt: h)) }
    }
    func change(_ m: ClientsModel, _ body: (inout ClientsCore.Sheet) -> Void) {
        guard case .table(var s) = source else { return }
        body(&s)
        source = .table(s)
        let now = s
        work(m) { _ in var s = now; s.look(); return .table(s) }
    }
    /// All of it on a thread: a file can be large.
    func work(_ m: ClientsModel, _ make: (@Sendable (Halt) throws -> Source)? = nil) {
        turn += 1
        halt.stop()
        let h = Halt()
        halt = h
        let mine = turn, old = source, d = m.document
        (isWorking, chosen, problem) = (true, [:], nil)
        Task { [weak self] in
            do {
                let (s, r, x) = try await apart { () -> (Source, ClientsCore.Sheet.Reading, [Incoming.Match]) in
                    let s = try make?(h) ?? old
                    var r = ClientsCore.Sheet.Reading()
                    switch s { case .table(let t): r = try t.read(halt: h); case .cards(let c): (r.drafts, r.unread) = (c.cards, c.unread) }
                    return (s, r, try Incoming.match(r.drafts, d, halt: h))
                }
                guard let self, mine == turn else { return }
                (source, drafts, unread, matches, isWorking) = (s, r.drafts, r.unread, x, false)
            } catch { if let self, mine == turn { (problem, isWorking, drafts, matches) = (error.localizedDescription, false, [], []) } }
        }
    }
    func stop() { turn += 1; halt.stop() }
    func choice(_ n: Int) -> Incoming.Choice { chosen[n] ?? (matches[n].same != nil ? forKnown : .add) }
    var chosenLines: [(draft: Incoming.Draft, choice: Incoming.Choice, into: ID?)] { drafts.indices.map { (drafts[$0], choice($0), matches[$0].same) } }
    var counts: (add: Int, join: Int, leave: Int) { drafts.indices.reduce(into: (0, 0, 0)) { switch choice($1) { case .add: $0.0 += 1; case .join: $0.1 += 1; case .leave: $0.2 += 1 } } }
}
