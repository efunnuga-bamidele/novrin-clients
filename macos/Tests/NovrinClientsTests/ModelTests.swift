import AppKit
import ClientsCore
import PDFKit
import Testing
@testable import NovrinClients

/// The app's side of the promises: nothing is lost on the way, nothing is added that was not seen, and who is removed is gone.
@MainActor struct ModelTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("novrin-clients-model-\(UUID().uuidString)")
    private var world: World { World(now: { Date(timeIntervalSince1970: 1_798_622_100) }, zone: { TimeZone(identifier: "Europe/Berlin")! }, open: { _ in true }) }
    private var file: URL { folder.appendingPathComponent("clients.json") }
    private var other: URL { folder.appendingPathExtension("files") }
    private func bare(_ d: ClientsCore.Document? = Sample.document()) throws -> ClientsModel {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let k = Keeper(folder: folder)
        if let d, !FileManager.default.fileExists(atPath: k.file.path) { try FileFormat.encode(d).write(to: k.file) }
        return ClientsModel(keeper: k, world: world)
    }
    /// Ready: what is tidied up at the start is done.
    private func model(_ d: ClientsCore.Document? = Sample.document()) async throws -> ClientsModel { let m = try bare(d); #expect(await wait { !m.isBusy && !m.isLoading }); return m }
    private func disk() throws -> ClientsCore.Document { try FileFormat.decode(Data(contentsOf: file)) }
    private func lock(_ on: Bool) throws { try FileManager.default.setAttributes([.posixPermissions: on ? 0o500 : 0o700], ofItemAtPath: folder.path) }
    private func clean() { try? lock(false); try? FileManager.default.removeItem(at: folder); try? FileManager.default.removeItem(at: other) }
    private func wait(_ check: () -> Bool) async -> Bool { for _ in 0..<1_500 { if check() { return true }; try? await Task.sleep(for: .milliseconds(10)) }; return check() }
    private func write(_ name: String, _ data: Data) throws -> URL {
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let u = other.appendingPathComponent(name)
        try data.write(to: u)
        return u
    }
    private func who(_ m: ClientsModel, _ n: String) -> ID { m.document.contacts.first { $0.display.contains(n) }?.id ?? 0 }
    private func note(_ m: ClientsModel, _ s: String) { let id = who(m, "Mira"); m.attempt { try $0.edit(id, "Note") { $0.note = s } } }
    /// Every file in the folder of the app that has the text.
    private func holds(_ s: String) -> [String] { (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []).filter { (try? Data(contentsOf: $0))?.range(of: Data(s.utf8)) != nil }.map(\.lastPathComponent) }

    @Test func changesAreSavedByThemselves() async throws {
        defer { clean() }
        let m = try await model()
        (m.saveDelay, m.longestDelay) = (.milliseconds(300), .milliseconds(400))
        for n in 0..<30 { note(m, "Note \(n)"); try await Task.sleep(for: .milliseconds(25)) }
        #expect(await wait { (try? disk())?.contacts.contains { $0.note.hasPrefix("Note ") } == true })
        #expect(await wait { m.isSaved })
        #expect(try disk() == m.document)
    }
    @Test func aFailedSaveIsSaidAndTriedAgain() async throws {
        defer { clean() }
        let m = try await model()
        try lock(true)
        note(m, "New")
        #expect(!m.saveNow())
        #expect(m.saveProblem != nil && !m.isSaved)
        try lock(false)
        #expect(m.saveNow() && m.saveProblem == nil)
        #expect(try disk() == m.document)
    }
    @Test func aDamagedOrNewerFileIsNotTouched() async throws {
        defer { clean() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bytes = Data("{\"format\":\"novrin-clients\"".utf8)
        try bytes.write(to: file)
        let m = try bare(nil)
        #expect(m.fault?.mayReplace == true)
        m.addExample(); m.undo(); m.save(); m.erase(1, isAlso: true)
        #expect(await !m.restore(.init(name: "x", document: Sample.document())))
        #expect(m.saveNow())
        #expect(try Data(contentsOf: file) == bytes)
        m.goOn(with: nil)
        #expect(m.isReady && holds("{\"format\":\"novrin-clients\"").count >= 1)
        #expect(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).contains { try !$0.hasDirectoryPath && Data(contentsOf: $0) == bytes })
        try Data("{\"format\":\"novrin-clients\",\"version\":99}".utf8).write(to: file)
        #expect(try bare(nil).fault?.mayReplace == false)
    }
    @Test func theUndoButtonTakesBackOnlyItsOwnStep() async throws {
        defer { clean() }
        let m = try await model(), f = m.book.open[0]
        m.finish(f)
        let mine = m.toast, after = m.document
        note(m, "Later")
        let later = m.document
        mine?.run?()
        #expect(m.document == later)
        m.undo(); #expect(m.document == after)
        m.undo(); #expect(m.document.followUps[id: f.id]?.done == nil)
    }
    /// What the pages show is worked out anew with every change, and is the same as made afresh.
    @Test func theListsFollowEveryChange() async throws {
        defer { clean() }
        let m = try await model(), mira = who(m, "Mira")
        func same() -> Bool { let b = Book(m.document); return m.book.open == b.open && m.shown == b.sorted(b.find(m.query, kind: m.kind, tag: m.tag), by: m.sorting, up: m.isUp) }
        m.query = "sommer"
        #expect(same() && m.shown.contains { $0.id == mira })
        m.contactID = mira
        m.attempt { try $0.remove(contact: mira) }
        #expect(same() && m.contactID != mira && !m.shown.contains { $0.id == mira })
        m.undo()
        #expect(same() && m.shown.contains { $0.id == mira })
        m.query = ""; m.sorting = .heard; m.isUp = false
        m.attempt { try $0.put(Entry(contact: mira, .visit, at: m.now, "Seen"), today: m.today) }
        // Her company counts with her
        #expect(same() && m.shown.prefix(2).contains { $0.id == mira })
    }
    /// Return takes the first: it has to be the person, not a company in which there is one.
    @Test func whoIsMeantComesFirst() async throws {
        defer { clean() }
        let m = try await model()
        #expect(m.findContacts("mira").some.first?.id == who(m, "Mira"))
        #expect(m.findContacts("som mir").some.first?.id == who(m, "Mira"))
        let all = m.findContacts("")
        #expect(all.count == 13 && Set(all.some.map(\.id)).count == 13)
        // Two of the same name can be told apart
        let toms = m.findContacts("tom berger").some
        #expect(toms.count == 2 && toms[0].text != toms[1].text)
    }

    // MARK: Gone for good

    @Test func whoIsRemovedForGoodIsNowhere() async throws {
        defer { clean() }
        let m = try await model(), id = who(m, "Ines"), f = Files(m)
        m.attach(try write("Plan.pdf", Demo.sheet()), to: id, asPicture: false)
        #expect(await wait { !m.isBusy && m.document.contacts[id: id]?.files.count == 1 })
        m.saveNow(); try m.keeper.keepCopy()
        let c = m.document.contacts[id: id]!
        _ = f
        #expect(holds("ines@carvalho").count >= 2)
        m.erase(id, isAlso: true)
        #expect(await wait { if case .erased(let e)? = m.sheet { e.done != nil } else { false } })
        #expect(holds("ines@carvalho").isEmpty && holds(c.key).isEmpty && m.keeper.get(c.files[0].file) == nil)
        #expect(m.editor.undoTitle == nil && !FileManager.default.fileExists(atPath: folder.appendingPathComponent(".erasing").path))
        #expect(!m.isBusy)
    }
    /// The disk refuses: that is said, and it goes on as soon as it can. Quitting in between does not lose it.
    @Test func aRemovalThatCannotBeSavedGoesOn() async throws {
        defer { clean() }
        let m = try await model(), id = who(m, "Ines")
        try m.keeper.keepCopy()
        try lock(true)
        m.erase(id, isAlso: true)
        // It cannot even be written down: nothing happens
        #expect(m.document.contacts[id: id] != nil && m.messages.count == 1 && m.sheet == nil)
        try lock(false)
        // Killed after it was written down and saved, before the copies were cleaned
        var e = m.editor
        let c = m.document.contacts[id: id]!
        try m.keeper.remember([Erasure(c, isAlso: true)])
        try e.erase(contact: id)
        try FileFormat.encode(e.document).write(to: file)
        #expect(!holds("ines@carvalho").isEmpty)
        let n = try await model()
        #expect(holds("ines@carvalho").isEmpty && n.messages.isEmpty && n.document.contacts.count == 12)
        // The result is shown as always, and that nobody could look for the name
        guard case .erased(let x)? = n.sheet else { Issue.record("Nothing is said"); return }
        #expect(x.resumed == .nameless && x.done?.changed == 1 && x.done?.isOwed == false && n.keeper.unfinished().isEmpty)
    }
    /// Killed after it was written down, before the file was saved: the user had confirmed it, so it is done, and said.
    @Test func aRemovalKilledBeforeSavingIsDone() async throws {
        defer { clean() }
        var m: ClientsModel? = try await model()
        let c = m!.document.contacts[id: who(m!, "Ines")]!
        try m!.keeper.keepCopy(); try m!.keeper.remember([Erasure(c, isAlso: true)])
        m = nil
        // One more older copy, damaged: it cannot be looked into, and that is said
        try Data("Ines Carvalho {".utf8).write(to: folder.appendingPathComponent("Earlier versions/clients 2020-01-01 10.00.00.json"))
        let n = try await model()
        guard case .erased(let x)? = n.sheet else { Issue.record("Nothing is said"); return }
        #expect(x.resumed == .named && x.name == c.display && x.done?.unread.count == 1 && x.done?.changed == 1)
        #expect(n.document.contacts[id: c.id] == nil && holds("ines@carvalho").isEmpty && n.keeper.unfinished().isEmpty)
    }
    /// The same, but the file was damaged too and the user goes on with an older copy that still has the person.
    @Test func aRemovalIsNotForgottenWithAnOlderCopy() async throws {
        defer { clean() }
        var m: ClientsModel? = try await model()
        let c = m!.document.contacts[id: who(m!, "Ines")]!
        try m!.keeper.keepCopy(); try m!.keeper.remember([Erasure(c, isAlso: true)])
        m = nil
        try Data("{".utf8).write(to: file)
        let n = try bare(nil)
        #expect(await wait { n.fault != nil })
        n.goOn(with: n.copies.first)
        #expect(await wait { !n.isBusy })
        #expect(n.document.contacts[id: c.id] == nil && holds("ines@carvalho").isEmpty)
    }
    /// An older copy that cannot be written: said, noted, and tried again at the next start.
    @Test func whatCouldNotBeWrittenIsTriedAgain() async throws {
        defer { clean() }
        let old = folder.appendingPathComponent("Earlier versions")
        func close(_ on: Bool) throws { try FileManager.default.setAttributes([.posixPermissions: on ? 0o500 : 0o700], ofItemAtPath: old.path) }
        defer { try? close(false) }
        var m: ClientsModel? = try await model()
        let id = who(m!, "Ines")
        try m!.keeper.keepCopy(); try close(true)
        m!.erase(id, isAlso: true)
        #expect(await wait { !m!.isBusy })
        if case .erased(let x)? = m!.sheet { #expect(x.done?.isOwed == true && x.done?.stay.count == 1) } else { Issue.record("Nothing is said") }
        #expect(m!.keeper.unfinished().count == 1 && !holds("ines@carvalho").isEmpty)
        m = nil
        try close(false)
        let n = try await model()
        #expect(holds("ines@carvalho").isEmpty && n.keeper.unfinished().isEmpty)
    }
    /// The window with a file of the person goes too.
    @Test func openFilesOfTheRemovedAreClosed() async throws {
        defer { clean() }
        let m = try await model(), id = who(m, "Ines"), f = Files(m)
        m.attach(try write("Note.txt", Data("Secret".utf8)), to: id, asPicture: false)
        #expect(await wait { !m.isBusy && m.document.contacts[id: id]?.files.count == 1 })
        let a = m.document.contacts[id: id]!.files[0]
        var closed: [String] = []
        let old = m.closing; m.closing = { closed += $0; old($0) }
        m.erase(id, isAlso: false)
        #expect(await wait { !m.isBusy })
        #expect(closed.contains(a.file) && f.readers.isEmpty)
    }

    // MARK: Copies and files

    @Test func aSafeCopyBringsBackEverythingWithItsFiles() async throws {
        defer { clean() }
        let m = try await model(), id = who(m, "Mira"), f = Files(m), pdf = Demo.sheet()
        m.attach(try write("sheet.pdf", pdf), to: id, asPicture: false)
        #expect(await wait { !m.isBusy && m.document.contacts[id: id]?.files.count == 1 })
        m.attach(try write("picture.png", Demo.picture()), to: id, asPicture: true)
        #expect(await wait { !m.isBusy && m.document.contacts[id: id]?.picture != nil })
        let full = m.document, zip = other.appendingPathComponent("copy.zip"), c = full.contacts[id: id]!
        f.saveCopy(to: zip)
        #expect(await wait { !m.isBusy && FileManager.default.fileExists(atPath: zip.path) })
        // The other Mac: nothing is there
        let k = Keeper(folder: other.appendingPathComponent("there")), n = ClientsModel(keeper: k, world: world), g = Files(n)
        #expect(await wait { !n.isBusy })
        g.openCopy(zip)
        #expect(await wait { n.sheet != nil && !n.isBusy })
        guard case .restore(let r)? = n.sheet else { Issue.record("no form"); return }
        #expect(await n.restore(r))
        #expect(n.document.contacts == full.contacts && n.document.entries == full.entries && n.document.followUps == full.followUps && n.document.deals == full.deals && n.document.links == full.links)
        #expect(k.get(c.files[0].file) == pdf && k.get(c.picture!.file) != nil)
        n.undo()
        #expect(n.document.isEmpty)
        // Not into the app's own folder
        f.saveCopy(to: m.keeper.file)
        #expect(m.messages.count == 1)
        #expect(try disk().contacts.count == full.contacts.count)
    }
    @Test func nothingIsRestoredWhenThePresentCannotBeSaved() async throws {
        defer { clean() }
        let m = try await model()
        note(m, "x")
        let now = m.document
        try lock(true)
        #expect(await !m.restore(.init(name: "x", document: Document())))
        #expect(m.document == now && !m.messages.isEmpty)
    }
    @Test func everythingAboutOnePersonAndNobodyElse() async throws {
        defer { clean() }
        let m = try await model(), f = Files(m), id = who(m, "Mira"), u = other.appendingPathComponent("a.zip"), t = other.appendingPathComponent("t")
        try FileManager.default.createDirectory(at: t, withIntermediateDirectories: true)
        f.saveAll(id, to: u)
        #expect(await wait { !m.isBusy && FileManager.default.fileExists(atPath: u.path) })
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); p.arguments = ["-xk", u.path, t.path]; try p.run(); p.waitUntilExit()
        let all = FileManager.default.enumerator(at: t, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        let pdf = all.first { $0.pathExtension == "pdf" }.flatMap(PDFDocument.init(url:))?.string ?? ""
        #expect(pdf.contains("mira@sommer.example") && pdf.contains("Offer until 8 January"))
        for x in all where !x.hasDirectoryPath { #expect((try? Data(contentsOf: x))?.range(of: Data("carvalho".utf8)) == nil) }
        f.saveTables(in: other)
        #expect(await wait { !m.isBusy && ((try? FileManager.default.contentsOfDirectory(atPath: other.path).count) ?? 0) == 3 })
    }

    // MARK: Import and notices

    @Test func aTableIsSeenBeforeItIsAdded() async throws {
        defer { clean() }
        let m = try await model(), before = m.document
        m.bring(try write("list.csv", Data(Demo.table.utf8)))
        #expect(await wait { m.sheet != nil })
        guard case .bring(let j)? = m.sheet else { Issue.record("no form"); return }
        #expect(await wait { !j.isWorking })
        #expect(m.document == before && j.counts.add == 3 && j.counts.join == 1)
        j.chosen[1] = .leave
        await m.take(j)
        #expect(m.sheet == nil && who(m, "Oskar") == 0 && who(m, "Pia Neu") != 0)
        // Nothing of Mira is lost
        let mira = m.document.contacts[id: who(m, "Mira")]!
        #expect(mira.phones.count == 2 && mira.phones[0] == before.contacts[id: mira.id]!.phones[0])
        m.undo()
        #expect(m.document.contacts == before.contacts && m.document.links == before.links)
    }
    /// Off until it is wanted, and then only through the question of macOS.
    @Test func noticesOnlyWhenTheyAreWanted() async throws {
        defer { clean() }
        let m = try await model(), b = PretendBoard(), r = Reminding(m, b)
        await r.settle()
        #expect(b.planned.isEmpty && b.asked == 0)
        m.attempt { try $0.note { $0.notices = true } }
        await r.settle()
        #expect(b.planned.isEmpty && m.permission == .notAsked)
        b.allowed = .allowed
        await r.settle()
        #expect(!b.planned.isEmpty && !b.planned.contains { n in m.document.contacts.contains { n.text.contains($0.last.isEmpty ? $0.name : $0.last) } })
        // Finished: its day is not told any more
        let first = b.planned[0]
        for f in m.book.open where f.day == first.day { m.finish(f) }
        await r.settle()
        #expect(!b.planned.contains { $0.day == first.day })
        #expect(SystemBoard.moment(first).hour == 9)
    }
    /// Whatever calendar the Mac has, and wherever it is.
    @Test func noticesComeInEveryCalendar() throws {
        let n = try #require(Book(Sample.document()).notices(Stamp(Day(2026, 12, 30)!, 0)).last)
        for i in [Calendar.Identifier.gregorian, .buddhist, .persian, .japanese, .islamicUmmAlQura, .hebrew, .indian] {
            var c = Calendar(identifier: i), g = Calendar(identifier: .gregorian)
            (c.timeZone, g.timeZone) = (TimeZone(identifier: "Asia/Tokyo")!, TimeZone(identifier: "Asia/Tokyo")!)
            let m = SystemBoard.moment(n, c)
            #expect(m.calendar == nil && m.timeZone == nil)
            let at = try #require(c.date(from: m)), k = g.dateComponents([.year, .month, .day, .hour], from: at)
            #expect(k.year == n.day.year && k.month == n.day.month && k.day == n.day.day && k.hour == 9, "\(i)")
        }
        let t = SystemBoard.trigger(n), k = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour], from: try #require(t.nextTriggerDate()))
        #expect(k.year == n.day.year && k.month == n.day.month && k.day == n.day.day && k.hour == 9)
    }
    /// Quitting right after a change waits for the notices.
    @Test func whatIsNotPlannedYetIsKnown() async throws {
        defer { clean() }
        let m = try await model(), b = PretendBoard(), r = Reminding(m, b)
        b.allowed = .allowed; r.delay = .seconds(600)
        #expect(r.isAtWork); await r.settle(); #expect(!r.isAtWork)
        m.attempt { try $0.note { $0.notices = true } }
        #expect(r.isAtWork); await r.settle(); #expect(!r.isAtWork && !b.planned.isEmpty)
        m.zoneChanged(); #expect(r.isAtWork)
    }
    /// The file with the data was moved away; the user goes on, finds it and puts it back. Its files are still there.
    @Test func filesStayWhenTheDataMayComeBack() async throws {
        defer { clean() }
        var m: ClientsModel? = try await model()
        let id = who(m!, "Ines")
        m!.attach(try write("Plan.pdf", Demo.sheet()), to: id, asPicture: false)
        #expect(await wait { !m!.isBusy && m!.document.contacts[id: id]?.files.count == 1 })
        m!.saveNow()
        let a = m!.document.contacts[id: id]!.files[0], away = other.appendingPathComponent("clients.json")
        m = nil
        try FileManager.default.moveItem(at: file, to: away)
        m = try bare(nil)
        #expect(await wait { m!.fault?.isGone == true })
        m!.goOn(with: nil)
        #expect(await wait { !m!.isBusy })
        m = nil; m = try await model(nil); m = nil
        try FileManager.default.removeItem(at: file); try FileManager.default.moveItem(at: away, to: file)
        let n = try await model(nil)
        #expect(n.document.contacts[id: id]?.files == [a] && n.keeper.get(a.file) != nil)
    }
    /// Reading the same file again has nothing to take back, so the button for it is not there.
    @Test func undoAfterAnEmptyImportIsNotTheOneBefore() async throws {
        defer { clean() }
        let m = try await model(), u = try write("a.csv", Data("First name,Last name,E-mail\nAda,Quill,ada@quill.example\n".utf8))
        for n in 0..<2 {
            m.bring(u)
            #expect(await wait { if case .bring(let j)? = m.sheet { !j.isWorking && !m.isBusy } else { false } })
            guard case .bring(let j)? = m.sheet else { return }
            await m.take(j)
            #expect((m.toast?.button == nil) == (n == 1) && (n == 0 || m.toast?.text.contains("1 with nothing new") == true))
        }
        #expect(who(m, "Quill") != 0)
    }
}
