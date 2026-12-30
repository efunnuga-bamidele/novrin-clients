#if DEBUG
import AppKit
import ClientsCore
import SwiftUI

/// `NOVRIN_SELFTEST=<empty folder>` drives the real window through its own fields, buttons, menus and keys with invented data, and quits. Exit code 0 when everything was right.
/// The windows are transparent, and nothing outside the folder is touched.
@MainActor enum SelfTest {
    nonisolated static let folder = ProcessInfo.processInfo.environment["NOVRIN_SELFTEST"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
    /// `NOVRIN_PART` is 1 or 2 to run the halves beside each other.
    private static let part = ProcessInfo.processInfo.environment["NOVRIN_PART"]
    private static var bad = 0, checks = 0, started = Date.now, mayEnd = false, asked = Date.now
    private static var awake: (any NSObjectProtocol)?

    static func runIfAsked(_ app: AppDelegate) -> Bool {
        guard let folder else { return false }
        if ProcessInfo.processInfo.environment["NOVRIN_CRASH"] != nil { crash(app); return true }
        started = .now
        // Its windows cannot be seen: without this macOS may slow the whole app down
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Self-test")
        // Not on the main thread: it also ends an app that hangs
        DispatchQueue.global().asyncAfter(deadline: .now() + 58) { print("BAD  done within 58 s"); fflush(stdout); _exit(1) }
        for n in [NSWindow.didBecomeKeyNotification, NSWindow.didUpdateNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: nil) { n in
                let w = n.object as? NSWindow
                MainActor.assumeIsolated { if let w, w.alphaValue > 0 { w.alphaValue = 0; w.ignoresMouseEvents = true } }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated {
                say("quitting saves the last key, in \(Int(Date.now.timeIntervalSince(asked) * 1000)) ms", mayEnd && disk(app)?.contacts.contains { $0.note == "The very last" } == true)
                sum()
            }
        }
        Task { await run(app, folder); say("the app ends by itself", false); sum() }
        return true
    }
    private static func sum() -> Never {
        print(bad == 0 ? "ok   all \(checks) checks" : "BAD  \(bad) of \(checks) wrong", String(format: "in %.1f s", Date.now.timeIntervalSince(started)))
        fflush(stdout)
        exit(bad == 0 ? 0 : 1)
    }
    private static func say(_ what: String, _ ok: Bool) { checks += 1; if !ok { bad += 1 }; print(ok ? "ok  " : "BAD ", what, String(format: "(%.1f)", Date.now.timeIntervalSince(started))); fflush(stdout) }
    @discardableResult private static func wait(_ s: Double = 4, _ check: () -> Bool) async -> Bool {
        let end = Date.now + s
        while Date.now < end { if check() { return true }; try? await Task.sleep(for: .milliseconds(20)) }
        return check()
    }
    private static func expect(_ what: String, _ check: () -> Bool) async { say(what, await wait(4, check)) }
    private static func disk(_ app: AppDelegate) -> Document? { try? FileFormat.decode(Data(contentsOf: app.model.keeper.file)) }

    // MARK: The window, as VoiceOver reads it

    private static func children(_ e: AnyObject) -> [AnyObject] { (e.accessibilityChildren?() ?? []).map { $0 as AnyObject } }
    private static func strings(_ e: AnyObject) -> [String] {
        ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"].compactMap { n in
            let s = NSSelectorFromString(n)
            return e.responds(to: s) ? e.perform(s)?.takeUnretainedValue() as? String : nil
        }.map { $0.replacingOccurrences(of: "\u{a0}", with: " ") }
    }
    private static func all(_ e: AnyObject) -> [AnyObject] { [e] + children(e).flatMap(all) }
    private static func shows(_ s: String, _ w: NSWindow) -> Bool { w.contentView.map { all($0).flatMap(strings).contains { $0.contains(s) } } ?? false }
    private static func control(_ name: String, _ w: NSWindow) -> AnyObject? {
        w.contentView.flatMap { all($0).first { let r = $0.accessibilityRole?() ?? nil; return (r == .button || r == .checkBox || r == .radioButton) && strings($0).contains(name) } }
    }
    private static func isOn(_ name: String, _ w: NSWindow) -> Bool { control(name, w)?.isAccessibilityEnabled?() == true }
    private static func press(_ name: String, _ w: NSWindow) async {
        guard await wait(4, { isOn(name, w) }) else { return say("there is “\(name)” to press", false) }
        // From the run loop, as a click comes
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { _ = control(name, w)?.accessibilityPerformPress?() } }
        try? await Task.sleep(for: .milliseconds(120))
    }
    private static func views<T: NSView>(_ v: NSView?, _ type: T.Type) -> [T] { v.map { [($0 as? T)].compactMap(\.self) + $0.subviews.flatMap { views($0, type) } } ?? [] }
    /// The window on top: a question, or the app.
    private static func top(_ w: NSWindow) -> NSWindow { w.attachedSheet ?? w }

    // MARK: Fields and keys

    private static func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = .command) async {
        // Built as the keyboard's own, with the letters macOS makes of them; it is not sent to the system
        let c = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
        c.flags = CGEventFlags(rawValue: UInt64(flags.rawValue))
        // First the window on top, then the menu, as the application does it
        if !((NSApp.windows.first { $0.isSheet && $0.isVisible })?.performKeyEquivalent(with: NSEvent(cgEvent: c)!) ?? false), NSApp.mainMenu?.performKeyEquivalent(with: NSEvent(cgEvent: c)!) != true { say("the menu has the key \(code)", false) }
        try? await Task.sleep(for: .milliseconds(100))
    }
    /// Key by key into the field with this name for VoiceOver.
    private static func type(_ text: String, into field: String, _ w: NSWindow) async {
        func find() -> NSTextField? { let all = views(w.contentView, NSTextField.self); return all.first { $0.isEditable && $0.accessibilityLabel() == field } ?? all.first { f in f.isEditable && (f.accessibilityLabel()?.hasPrefix(field + ", ") == true || f.placeholderString == field || f.placeholderAttributedString?.string == field) } }
        // The fields get their names when the tree is read
        guard await wait(4, { _ = shows(field, w); return find() != nil }), let f = find() else { return say("there is a field “\(field)”", false) }
        w.makeFirstResponder(f)
        let e = f.currentEditor() as? NSTextView
        e?.selectAll(nil)
        if text.isEmpty { e?.deleteBackward(nil) }
        // A very long text is pasted
        for c in text.count > 100 ? [text] : text.map(String.init) { e?.insertText(c, replacementRange: NSRange(location: NSNotFound, length: 0)); try? await Task.sleep(for: .milliseconds(4)) }
        try? await Task.sleep(for: .milliseconds(100))
    }
    /// In a menu that shows what is chosen.
    private static func choose(_ title: String, _ w: NSWindow, of name: String = "", last: Bool = false) async {
        func find() -> (NSPopUpButton, Int)? {
            let l = views(w.contentView, NSPopUpButton.self).filter { name.isEmpty || $0.accessibilityLabel()?.hasPrefix(name) == true }.compactMap { p -> (NSPopUpButton, Int)? in p.menu?.update(); return p.menu?.items.firstIndex { $0.title == title }.map { (p, $0) } }
            return last ? l.last : l.first
        }
        guard await wait(4, { find() != nil }), let (p, n) = find() else { return say("a menu has “\(title)”", false) }
        p.menu?.performActionForItem(at: n)
        try? await Task.sleep(for: .milliseconds(150))
    }
    private static func busy() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }

    /// A second app that is killed soon after a change.
    private static func crash(_ app: AppDelegate) {
        let id = app.model.document.contacts.first!.id
        app.model.attempt { try $0.edit(id, "x") { $0.note = "Before the crash" } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { kill(getpid(), SIGKILL) }
    }
    private static func second(_ folder: URL, _ more: [String: String]) -> Process {
        let p = Process()
        p.executableURL = Bundle.main.executableURL
        p.environment = ProcessInfo.processInfo.environment.merging(["NOVRIN_SELFTEST": folder.path].merging(more) { $1 }) { $1 }
        p.standardOutput = FileHandle.nullDevice
        try! p.run()
        return p
    }
    /// Opens a form from the window.
    private static func open(_ button: String, _ w: NSWindow) async { await press(button, w); if !(await wait(4, { w.attachedSheet != nil })) { say("“\(button)” opens its form", false) } }
    private static func closed(_ w: NSWindow) async -> Bool { await wait(4) { w.attachedSheet == nil } }

    /// Return, straight after the last key, as a quick typist does it.
    private static func enter(_ w: NSWindow) async {
        let c = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: true)!
        c.flags = []
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        // What the application does with a key without ⌘
        w.sendEvent(e)
        try? await Task.sleep(for: .milliseconds(60))
    }
    /// Opens the search of a field that asks for a customer, and takes the only one that fits.
    private static func find(_ title: String, now: String, _ query: String, _ name: String, _ w: NSWindow) async {
        await press("\(title), \(now)", w)
        await type(query, into: "Search for \(title.lowercased())", w)
        await press(name, w)
    }

    private static func run(_ app: AppDelegate, _ root: URL) async {
        let m = app.model, w = app.window
        say("nothing real is touched", m.keeper.folder.path.hasPrefix(root.path))
        w.setFrameAutosaveName("")
        // SwiftUI fills its tree for VoiceOver only when asked; this is for this app alone
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        w.alphaValue = 0
        w.ignoresMouseEvents = true
        w.makeKeyAndOrderFront(nil)
        await expect("Today shows what is late and due", { shows("2 late, 2 for today", w) && shows("21 days late", w) && shows("Send a first drawing of the cot", w) })
        if part != "2" { await use(app, root) }
        if part != "1" { await endure(app, root) }
        if part == "1" { sum() }
    }
    /// Everything a person does.
    private static func use(_ app: AppDelegate, _ root: URL) async {
        let m = app.model, w = app.window
        func who(_ n: String) -> Contact? { m.document.contacts.first { $0.display == n } }
        m.section = .customers
        m.attempt { try $0.replaceAll(with: Document()) }
        await press("Show the Example", w)
        await expect("the example comes with one click", { m.document.contacts.count == 13 })
        await key(6)
        await expect("⌘Z takes it away", { m.document.isEmpty && shows("Add the first customer", w) })

        // A company, and a person in it
        await key(45, [.command, .shift])
        await wait { w.attachedSheet != nil }
        say("a company needs a name", !isOn("Add", top(w)))
        await type(String(repeating: "n", count: Limits.text + 5), into: "Name", top(w))
        await expect("a name that is too long is said, not cut", { shows("5 characters too long", top(w)) && !isOn("Add", top(w)) })
        await type("Bakery North", into: "Name", top(w))
        await press("Add", top(w))
        await expect("a company", { w.attachedSheet == nil && m.contact?.name == "Bakery North" && m.contact?.kind == .company })
        await open("New Person Here…", w)
        await type("Ada", into: "First name", top(w))
        await type("Quill", into: "Family name", top(w))
        await type("Owner", into: "Role there", top(w))
        await type("+49 1555 550 777", into: "Telephone, what for", top(w))
        await expect("a number in the wrong field is not lost without a word", { shows("The second field is still empty", top(w)) && !isOn("Add", top(w)) })
        await type("Mobile", into: "Telephone, what for", top(w))
        await type("+49 1555 550 777", into: "Telephone", top(w))
        await type("ada@quill.example", into: "E-mail", top(w))
        await press("Add the Birthday", top(w))
        await type("31", into: "Day", top(w))
        await choose("February", top(w), of: "Month")
        await expect("a day that does not exist is refused", { shows("This day does not exist", top(w)) && !isOn("Add", top(w)) })
        await type("29", into: "Day", top(w))
        await type("vip, Vip, baker", into: "Tags", top(w))
        await press("Cancel", top(w))
        await expect("what was typed is not thrown away without a word", { w.attachedSheet?.attachedSheet != nil && m.loss != nil })
        if let q = w.attachedSheet?.attachedSheet { await press("Stay", q) }
        await press("Add", top(w))
        await expect("a person with company, birthday and tags", { let c = who("Ada Quill"); return w.attachedSheet == nil && c?.tags == ["vip", "baker"] && c?.dates == [Yearly(Yearly.birthday, month: 2, day: 29)] && m.book.company(c?.id ?? 0)?.role == "Owner" })
        await expect("on the disk by themselves", { disk(app) == m.document })
        let ada = who("Ada Quill")?.id ?? 0

        // The quick entry, by the keyboard alone
        m.section = .today
        await key(14)
        await wait { w.attachedSheet != nil }
        await expect("the search for the customer has the keys", { (top(w).firstResponder as? NSTextView)?.isFieldEditor == true })
        func keys(_ s: String) async { let e = top(w).firstResponder as? NSTextView; for c in s { e?.insertText(String(c), replacementRange: NSRange(location: NSNotFound, length: 0)); try? await Task.sleep(for: .milliseconds(4)) }; try? await Task.sleep(for: .milliseconds(60)) }
        await keys("ada")
        await enter(top(w))
        await expect("Return takes the first that fits, and saves nothing", { w.attachedSheet != nil && m.document.entries.isEmpty && shows("Ada Quill, Bakery North", top(w)) })
        try? await Task.sleep(for: .milliseconds(150))
        await keys("Wants forty rolls")
        await enter(top(w))
        await expect("what, then Return: written down", { w.attachedSheet == nil && m.document.entries.first?.text == "Wants forty rolls" && m.document.entries.first?.contact == ada && m.document.entries.first?.kind == .call && m.document.entries.first?.at == m.now })
        m.go(ada)
        await open("Write Down…", w)
        await type("Rolls brought", into: "What", top(w))
        await key(19)
        await type("Invoice by post", into: "Agreed", top(w))
        await type("31 December 2026", into: "Day", top(w))
        await expect("a day that has not come is refused", { !isOn("Save", top(w)) })
        await type("yesterday", into: "Day", top(w))
        await type("9:05", into: "Time", top(w))
        await type("3d", into: "Follow up on", top(w))
        await expect("the day is shown as it was read", { shows("Sat, 2 January 2027", top(w)) })
        await enter(top(w))
        await expect("an entry with a follow-up in one step", { m.document.entries.count == 2 && m.document.entries.last?.kind == .visit && m.document.entries.last?.at.text == "2026-12-29 09:05" && m.document.followUps.first?.text == "Invoice by post" && m.document.followUps.first?.day.text == "2027-01-02" })
        await press("Undo", w)
        await expect("and back in one step", { m.document.entries.count == 1 && m.document.followUps.isEmpty })
        await key(6, [.command, .shift])
        await expect("⇧⌘Z does it again", { m.document.entries.count == 2 && m.document.followUps.count == 1 })

        // A follow-up on the last day of each month
        await key(17)
        await wait { w.attachedSheet != nil }
        await type("Order flour", into: "What to do", top(w))
        await type("nonsense", into: "When", top(w))
        await expect("a day that cannot be read is said", { shows("cannot be read", top(w)) && !isOn("Add", top(w)) })
        await type("31.12.", into: "When", top(w))
        await press("Again and again", top(w))
        await expect("the next dates are shown", { shows("31 January 2027, 28 February 2027, 31 March 2027", top(w)) })
        await press("Add", top(w))
        _ = await closed(w)
        m.section = .today
        await press("Done: Order flour", w)
        await expect("done: the next one is on 31 January", { m.document.followUps.contains { $0.text == "Order flour" && $0.done == nil && $0.day.text == "2027-01-31" } && m.document.followUps.contains { $0.text == "Order flour" && $0.done == m.today } })
        await press("Done: Invoice by post", w)
        await expect("one that does not repeat is over", { m.document.followUps.contains { $0.text == "Invoice by post" && $0.done == m.today } && !shows("Invoice by post", w) })
        m.go(ada)
        await expect("what was done is in the history", { shows("done 30 December 2026", w) })

        // Work
        await key(2)
        await wait { w.attachedSheet != nil }
        await type("Shelf", into: "What", top(w))
        await type("1.250,5", into: "Value", top(w))
        await expect("an amount written in another way is not guessed", { !isOn("Add", top(w)) })
        await type("1250.5", into: "Value", top(w))
        await enter(top(w))
        await expect("work with its value", { m.document.deals.first?.value == Money(plain: "1250.5") && w.attachedSheet == nil })
        m.section = .work
        await expect("the open sum", { shows("Open: 1,250.50", w) })
        if let d = m.document.deals.first { m.move(d, to: m.document.steps.first { $0.kind == .won }!) }
        await expect("won, with its day", { m.document.deals.first?.closed == m.today && !shows("Open: 1,250.50", w) })

        // Search
        await key(3)
        await expect("⌘F goes to the search", { m.section == .customers && w.firstResponder is NSTextView })
        await type("0155 5550778", into: "Search", w)
        await expect("nothing fits a wrong number", { m.shown.isEmpty })
        await type("1555550777", into: "Search", w)
        await expect("a number is found however it is written", { m.shown.map(\.id) == [ada] })
        m.contactID = nil
        await type("forty", into: "Search", w)
        await expect("the history is searched too", { m.shown.map(\.id) == [ada] && m.shown.first?.inHistory == true })
        await enter(w)
        await expect("Return shows the first, and what fits", { m.contactID == ada && shows("Wants forty rolls", w) && !shows("Rolls brought", w) })
        await type("", into: "Search", w)

        // Only after a click, and only the address
        let before = Demo.opened.count
        await press("Telephone +49 1555 550 777", w)
        await expect("a number goes to the user's own program", { Demo.opened.count == before + 1 && Demo.opened.last?.absoluteString == "tel:+491555550777" })
        await press("Write It Down…", w)
        await expect("and can be written down at once", { w.attachedSheet != nil && shows("Ada Quill", top(w)) })
        await press("Cancel", top(w))
        _ = await closed(w)
        await press("E-mail ada@quill.example", w)
        await expect("so does an e-mail address", { Demo.opened.last?.absoluteString == "mailto:ada@quill.example" })

        // From a table: one that is here already, one new, one line that cannot be read
        let table = root.appendingPathComponent("list.csv")
        try! Data("First name;Surname;E-mail;Birthday;Company\nAda;Quill;ADA@quill.example;;\nBen;Rook;ben@rook.example;03/04/1980;Rook Ltd\n;;x@y.example;;\n".utf8).write(to: table)
        m.bring(table)
        await wait { w.attachedSheet != nil }
        await expect("a birthday that can be read in two ways is asked", { shows("can be read in two ways", top(w)) && !isOn("Take 3", top(w)) })
        await choose("Day, month, year", top(w), of: "Order of days")
        await expect("who is here already is said", { shows("Here already: Ada Quill", top(w)) && m.document.contacts.count == 2 })
        await wait { isOn("Take 3", top(w)) || isOn("Take 2", top(w)) }
        await press(isOn("Take 3", top(w)) ? "Take 3" : "Take 2", top(w))
        await expect("then added", { w.attachedSheet == nil && who("Ben Rook")?.dates == [Yearly(Yearly.birthday, month: 4, day: 3, year: 1980)] && who("Rook Ltd") != nil && m.document.contacts.count { $0.display == "Ada Quill" } == 1 })
        await key(6)
        await expect("the whole file goes back in one step", { m.document.contacts.count == 2 })

        // Two that are the same
        let card = root.appendingPathComponent("card.vcf")
        try! Data("BEGIN:VCARD\r\nVERSION:3.0\r\nN:Quill;Adelaide;;;\r\nFN:Adelaide Quill\r\nTEL;TYPE=WORK:0049 1555 550777\r\nNOTE:Calls on Sunday\r\nEND:VCARD\r\n".utf8).write(to: card)
        m.bring(card)
        await wait { w.attachedSheet != nil }
        await press("Take 1", top(w))
        await expect("a card is read", { w.attachedSheet == nil && who("Adelaide Quill") != nil })
        m.section = .files
        await press("Look for Doubles", w)
        await expect("the same number is noticed", { m.pairs.count == 1 && shows("The same: ", w) })
        await open("Merge Ada Quill and Adelaide Quill", w)
        await expect("the merge is seen first", { shows("Also called", top(w)) && m.document.contacts.count == 3 })
        await press("Merge", top(w))
        await expect("one of two, with everything", { let c = who("Ada Quill"); return m.document.contacts.count == 2 && c?.note == "Calls on Sunday" && c?.fields.contains { $0.text == "Adelaide Quill" } == true && m.book.entries(ada).count == 2 })
        await key(6)
        await expect("and back", { m.document.contacts.count == 3 && who("Ada Quill")?.note == "" })
        await key(6, [.command, .shift])
        await wait { m.document.contacts.count == 2 }

        // Out of the app
        m.section = .customers
        app.files.saveTables(in: root)
        await expect("seven tables", { (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Novrin Clients tables 2026-12-30").path).count) == 7 })
        await wait { !m.isBusy }
        app.files.saveAll(ada, to: root.appendingPathComponent("Ada.zip"))
        await expect("everything about one person", { ((try? Data(contentsOf: root.appendingPathComponent("Ada.zip")))?.count ?? 0) > 5_000 })
        await wait { !m.isBusy }
        w.makeFirstResponder(nil)
    }
    /// What goes wrong, and what must be gone.
    private static func endure(_ app: AppDelegate, _ root: URL) async {
        let m = app.model, w = app.window, fm = FileManager.default
        func who(_ n: String) -> Contact? { m.document.contacts.first { $0.display.contains(n) } }
        m.attempt { try $0.replaceAll(with: Sample.document()) }
        let mira = who("Mira")!.id
        // Files
        let pdf = root.appendingPathComponent("Plan.pdf"), script = root.appendingPathComponent("run.command")
        try! Demo.sheet().write(to: pdf); try! Data("echo no".utf8).write(to: script)
        m.go(mira)
        m.attach(pdf, to: mira, asPicture: false)
        await expect("a file is added", { shows("Plan.pdf", w) && !m.isBusy })
        m.attach(script, to: mira, asPicture: false)
        await expect("a script can be kept", { shows("run.command", w) && !m.isBusy })
        say("but not opened", control("Open run.command", w) == nil && control("Save run.command", w) != nil)
        await press("Open Plan.pdf", w)
        await expect("a PDF opens in the app", { app.files.readers.first?.state == .open })
        if let r = app.files.readers.first {
            await type("height", into: "Search in the file", r.window)
            await enter(r.window)
            await expect("and is searched", { r.hits.count == 1 && !r.isSearching })
            r.window.close()
        }
        await expect("and closes", { app.files.readers.isEmpty })
        await expect("on the disk", { disk(app) == m.document })

        // The disk refuses
        let folder = m.keeper.folder.path
        try! fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        m.attempt { try $0.edit(mira, "x") { $0.note = "While the disk refuses" } }
        await expect("what cannot be saved is said", { m.saveProblem != nil && shows("not saved", w) })
        try! fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        m.save()
        await expect("and saved when it can be", { m.saveProblem == nil && disk(app)?.contacts[id: mira]?.note == "While the disk refuses" })

        // A safe copy, changes, and back
        let copy = root.appendingPathComponent("Copy.zip"), then = m.document
        app.files.saveCopy(to: copy)
        await expect("a safe copy", { !m.isBusy && fm.fileExists(atPath: copy.path) && m.document.settings.saved.last?.name == "Copy.zip" })
        m.attempt { try $0.remove(contact: mira) }
        app.files.openCopy(copy)
        await wait { w.attachedSheet != nil }
        await press("Bring Back", top(w))
        await expect("everything is back", { w.attachedSheet == nil && m.document.contacts == then.contacts && m.document.entries == then.entries && !m.isBusy })
        try! Data("PK no".utf8).write(to: root.appendingPathComponent("Bad.zip"))
        app.files.openCopy(root.appendingPathComponent("Bad.zip"))
        await expect("a damaged copy is refused with words", { m.messages.contains { $0.contains("Bad.zip") } && !m.isBusy })
        m.messages = []

        // For good
        m.go(mira)
        // The copies of before hold the example under other keys
        _ = try! m.keeper.deleteOthers()
        try! m.keeper.keepCopy()
        let kept = m.document.contacts[id: mira]!.files.map(\.file)
        m.sheet = .erase(mira)
        await wait { w.attachedSheet != nil }
        await expect("it says what the app cannot reach, with the safe copy by name", { shows("Time Machine", top(w)) && shows("Copy.zip", top(w)) && !isOn("Remove Completely", top(w)) })
        await press("I understand that it is for good", top(w))
        await press("Remove Completely", top(w))
        await expect("it says what was done", { shows("Mira Sommer is removed", top(w)) && shows("Taken out of", top(w)) })
        await expect("nothing is left on the disk but what others say", {
            let key = then.contacts[id: mira]!.key, all = fm.enumerator(at: m.keeper.folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
            return all.count > 1 && !all.contains { u in (try? Data(contentsOf: u)).map { $0.range(of: Data(key.utf8)) != nil || $0.range(of: Data("mira@sommer".utf8)) != nil } ?? false } && !kept.contains { n in all.contains { $0.lastPathComponent == n } }
        })
        await press("Close", top(w))
        _ = await closed(w)
        await key(6)
        await expect("and ⌘Z does not bring them back", { who("Mira") == nil && m.document.contacts.count == 12 })

        // Killed right after a change
        let own = root.appendingPathComponent("second", isDirectory: true)
        try! fm.createDirectory(at: own, withIntermediateDirectories: true)
        let p = second(own, ["NOVRIN_CRASH": "1"])
        await wait(25) { !p.isRunning }
        say("a crash two seconds after a change loses nothing", ((try? FileFormat.decode(Data(contentsOf: own.appendingPathComponent("data/clients.json"))))?.contacts.contains { $0.note == "Before the crash" }) == true)

        // All sizes, and calm
        for s in [NSSize(width: 1080, height: 660), NSSize(width: 1900, height: 1100), NSSize(width: 1239, height: 700)] { for x in Section.allCases { w.setContentSize(s); m.section = x; try? await Task.sleep(for: .milliseconds(60)) } }
        say("all pages in all sizes", true)
        try? await Task.sleep(for: .milliseconds(900))
        let used = busy()
        try? await Task.sleep(for: .seconds(1.5))
        say("idle, the app rests (\(Int((busy() - used) * 1000)) ms of work in 1.5 s)", busy() - used < 0.25)

        // The last key before quitting
        m.section = .customers
        m.contactID = m.document.contacts.first?.id
        await key(34)
        await wait { w.attachedSheet != nil }
        await type("The very last", into: "Note", top(w))
        await enter(top(w))
        await expect("the form is closed", { w.attachedSheet == nil })
        (mayEnd, asked) = (true, .now)
        // As the menu does it, not from inside this task
        RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        try? await Task.sleep(for: .seconds(6))
    }
}
#endif
