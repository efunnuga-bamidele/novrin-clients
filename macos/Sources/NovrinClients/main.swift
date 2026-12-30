import AppKit
import NovrinKit
import NovrinUI
import ClientsCore
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private static let call = Notification.Name("org.novrin.clients.show")
    let model: ClientsModel, files: Files, board: any NoticeBoard
    private var isEnding = false
    private var reminding: Reminding?, watching: [any NSObjectProtocol] = []
    private var appearance: NSKeyValueObservation?
    private(set) lazy var window: NSWindow = {
        let w = AppWindow.make(title: "Novrin Clients", minimum: NSSize(width: 1080, height: 660), content: RootView(model: model, files: files))
        // What was entered is not kept by the Mac as a picture of the window
        w.isRestorable = false
        files.window = w
        w.delegate = self
        return w
    }()

    override init() {
        var folder = AppFolder(app: "Novrin Clients"), world = World()
        #if DEBUG
        // A debug build without a folder of its own never opens the real data
        if let own = Demo.folder { (folder, world) = (own, Demo.world); Demo.fill(own) } else if ProcessInfo.processInfo.environment["NOVRIN_DATA"]?.isEmpty != false { print("A debug build needs NOVRIN_DATA, NOVRIN_DEMO, NOVRIN_SNAPSHOT or NOVRIN_SELFTEST."); exit(2) }
        #endif
        // First the claim, then the file: another running app may still be saving
        let keeper = Keeper(folder: folder.url)
        var problem: String?
        do {
            if try !keeper.claim() {
                DistributedNotificationCenter.default().postNotificationName(Self.call, object: folder.url.path, userInfo: nil, deliverImmediately: true)
                exit(0)
            }
        } catch { problem = "The folder of the app cannot be used: \(error.localizedDescription)" }
        model = ClientsModel(keeper: keeper, world: world)
        if let problem { model.messages.append(problem) }
        files = Files(model)
        #if DEBUG
        // Only the real app speaks with macOS about notices
        board = PretendBoard()
        #else
        board = SystemBoard()
        #endif
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = menu()
        #if DEBUG
        if let look = ProcessInfo.processInfo.environment["NOVRIN_LOOK"] { NSApp.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua) }
        #endif
        appearance = NSApp.observe(\.effectiveAppearance, options: [.initial, .new]) { [model] app, _ in
            MainActor.assumeIsolated { model.isLight = app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua }
        }
        reminding = Reminding(model, board)
        watch()
        #if DEBUG
        if Snapshot.runIfAsked(self) || SelfTest.runIfAsked(self) { return }
        #endif
        DistributedNotificationCenter.default().addObserver(forName: Self.call, object: model.keeper.folder.path, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.window.makeKeyAndOrderFront(nil); self?.window.orderFrontRegardless(); NSApp.activate() } }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
    func ask() { reminding?.ask() }
    /// A new day: at midnight, after sleep, when the clock or the zone was changed, and when the user comes back.
    private func watch() {
        let look: @Sendable (Notification) -> Void = { [model] _ in MainActor.assumeIsolated { model.tick() } }
        for n in [Notification.Name.NSCalendarDayChanged, .NSSystemClockDidChange, NSApplication.didBecomeActiveNotification] { watching.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main, using: look)) }
        for n in [Notification.Name.NSSystemTimeZoneDidChange, NSLocale.currentLocaleDidChangeNotification] { watching.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [model] _ in MainActor.assumeIsolated { model.zoneChanged() } }) }
        watching.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: look))
        // Should one of them not come: a follow-up must not be missed
        let t = Timer(timeInterval: 60, repeats: true) { [model] _ in MainActor.assumeIsolated { model.tick() } }
        t.tolerance = 20
        RunLoop.main.add(t, forMode: .common)
    }
    /// Quitting works while a question is open; nothing in it is done then.
    func windowWillBeginSheet(_ n: Notification) { Task { window.attachedSheet?.preventsApplicationTerminationWhenModal = false } }
    /// The files that are open go with the window; then the app ends.
    func windowWillClose(_ n: Notification) { files.closeReaders() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.sheet != nil, let loss = model.loss {
            let a = NSAlert()
            (a.messageText, a.informativeText) = (loss, "If you quit now, they are lost.")
            for t in ["Do Not Quit", "Quit Without Them"] { a.addButton(withTitle: t) }
            if a.runModal() == .alertFirstButtonReturn { window.makeKeyAndOrderFront(nil); return .terminateCancel }
        }
        if model.isAtWork {
            let a = NSAlert()
            (a.messageText, a.informativeText) = ("Something is still being read or written", "If you quit now, it is not finished: a file is not added, or a copy is not made. Your customers are safe.")
            for t in ["Do Not Quit", "Quit Anyway"] { a.addButton(withTitle: t) }
            if a.runModal() == .alertFirstButtonReturn { window.makeKeyAndOrderFront(nil); return .terminateCancel }
        }
        while !model.saveNow() {
            let a = NSAlert()
            (a.messageText, a.informativeText) = ("Your last changes are not saved", (model.saveProblem ?? "") + " If you quit now, they are lost.")
            for t in ["Try Again", "Do Not Quit", "Quit Anyway"] { a.addButton(withTitle: t) }
            switch a.runModal() {
            case .alertFirstButtonReturn: continue
            case .alertSecondButtonReturn: window.makeKeyAndOrderFront(nil); return .terminateCancel
            default: return .terminateNow
            }
        }
        // What was just changed also changes the notices. macOS may take its time, but not for ever
        guard let r = reminding, r.isAtWork, !isEnding else { return .terminateNow }
        isEnding = true
        let answer = { @MainActor [weak self] in if self?.isEnding == true { self?.isEnding = false; NSApp.reply(toApplicationShouldTerminate: true) } }
        Task { await r.settle(); answer() }
        // Not a task: should quitting come from inside of one, no other would run any more
        let t = Timer(timeInterval: 3, repeats: false) { _ in MainActor.assumeIsolated { answer() } }
        for m in [RunLoop.Mode.common, .modalPanel] { RunLoop.main.add(t, forMode: m) }
        return .terminateLater
    }
    func applicationWillTerminate(_ notification: Notification) {
        // The copies that were lent to other programs
        model.keeper.closeOpened()
        Archive.giveUp()
        #if DEBUG
        Demo.cleanUp()
        #endif
    }

    private func menu() -> NSMenu {
        func holder(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let h = NSMenuItem(), m = NSMenu(title: title)
            items.forEach(m.addItem)
            h.submenu = m
            return h
        }
        let m = model, f = files
        /// Not behind a question, and not while nothing can be opened.
        func when(_ go: @escaping @MainActor () -> Void) -> @MainActor () -> Void { { if m.isReady, m.sheet == nil { go() } } }
        func one(_ go: @escaping @MainActor (Contact) -> Void) -> @MainActor () -> Void { when { m.section = .customers; if let c = m.contact { go(c) } else { m.say("Choose a customer first.") } } }
        let file = holder("File", [
            ActionItem("Read Customers from a File…", key: "o", run: when { f.pickImport() }),
            ActionItem("Add a File to the Customer…", key: "a", [.command, .shift], run: one { f.pickFile($0.id) }), .separator(),
            ActionItem("Save a Safe Copy…", key: "s", run: when { f.saveCopy() }),
            ActionItem("Save Everything as CSV…", run: when { f.saveTables() }),
            ActionItem("Save All as vCard…", run: when { f.saveCards() }), .separator(),
            ActionItem("Pass On or Print…", key: "p", run: one { m.sheet = .pass($0.id) }),
        ])
        let customer = holder("Customer", [
            ActionItem("New Person…", key: "n", run: when { m.section = .customers; m.sheet = .contact(Contact(.person, since: m.today), link: 0) }),
            ActionItem("New Company…", key: "n", [.command, .shift], run: when { m.section = .customers; m.sheet = .contact(Contact(.company, since: m.today), link: 0) }), .separator(),
            ActionItem("Write Down…", key: "e", run: when { m.writeDown() }),
            ActionItem("New Follow-Up…", key: "t", run: when { m.plan() }),
            ActionItem("New Work…", key: "d", run: when { m.offer() }), .separator(),
            ActionItem("Change…", key: "i", run: one { m.sheet = .contact($0, link: 0) }),
            ActionItem("Link with Another…", key: "l", run: one { m.sheet = .link($0.id) }),
            ActionItem("Merge with Another…", run: one { m.sheet = .findDouble($0.id) }), .separator(),
            ActionItem("Search", key: "f", run: when { m.startSearch() }),
        ])
        let view = holder("View", Section.allCases.enumerated().map { n, s in ActionItem(s.title, key: s == .settings ? "," : "\(n + 1)") { if m.sheet == nil { m.section = s } } })
        let main = MainMenu.make(app: "Novrin Clients", extra: [file, customer, view])
        if let edit = main.items.compactMap(\.submenu).first(where: { $0.title == "Edit" }) { for i in edit.items.prefix(2) { (i.target, i.action) = (self, i.title == "Undo" ? #selector(undo) : #selector(redo)) } }
        return main
    }
    /// While something is typed the field takes back its own typing first.
    private var typing: UndoManager? { (NSApp.keyWindow?.firstResponder as? NSTextView)?.undoManager }
    @objc private func undo() { if let t = typing, t.canUndo { t.undo() } else if model.sheet == nil { model.undo() } }
    @objc private func redo() { if let t = typing, t.canRedo { t.redo() } else if model.sheet == nil { model.redo() } }
}

IconExport.runIfAsked(emblem: .app, palette: .blue)
let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApp.setActivationPolicy(.regular)
NSApp.run()
