import Foundation
import Testing
@testable import ClientsCore

@Suite struct KeeperTests {
    func file(_ k: Keeper, _ s: String, _ name: String = "plan.pdf") throws -> Attachment { let d = Data(s.utf8), a = Attachment(name: name, file: Attachments.name(d), bytes: d.count); try k.put(d, as: a.file); return a }

    @Test func savedAndReadAgain() throws {
        let p = Place(), k = Keeper(folder: p.url), d = Sample.document()
        #expect(try k.claim() && k.load() == .fresh)
        #expect(try k.save(d, revision: 1) == Keeper.Saved())
        #expect(k.load() == .document(d))
        let other = Keeper(folder: p.url)
        #expect(try !other.claim())
        // Only the user can read it
        #expect(try FileManager.default.attributesOfItem(atPath: k.file.path)[.posixPermissions] as? Int == 0o600)
    }
    @Test func aDamagedOrNewerFileStays() throws {
        for (text, isNewer) in [("{\"format\":\"novrin-clients\",\"version\":1", false), ("{\"format\":\"novrin-clients\",\"version\":2}", true), ("{\"format\":\"other\",\"version\":1}", false), ("", false)] {
            let p = Place(), k = Keeper(folder: p.url)
            _ = try k.claim()
            try Data(text.utf8).write(to: k.file)
            guard case .trouble = k.load() else { Issue.record("read: \(text)"); continue }
            #expect(throws: (any Error).self) { try k.save(Document(), revision: 1) }
            #expect(try Data(contentsOf: k.file) == Data(text.utf8))
            if isNewer { #expect(throws: (any Error).self) { try k.setAside() }; #expect(FileManager.default.fileExists(atPath: k.file.path)) } else {
                let u = try #require(try k.setAside())
                #expect(try Data(contentsOf: u) == Data(text.utf8))
                _ = try k.save(Document(), revision: 1)
            }
        }
    }
    @Test func goneAndChangedElsewhere() throws {
        let p = Place(), k = Keeper(folder: p.url), d = Sample.document()
        _ = k.load(); _ = try k.save(d, revision: 1)
        var other = d; other.settings.quiet = 50
        try FileFormat.encode(other).write(to: k.file)
        let r = try k.save(d, revision: 2)
        #expect(try FileFormat.decode(Data(contentsOf: #require(r.elsewhere))) == other)
        try FileManager.default.removeItem(at: k.file)
        #expect(Keeper(folder: p.url).load() == .missing)
    }
    @Test func aFewOlderCopies() throws {
        let p = Place(), clock = Clock(), k = Keeper(folder: p.url, now: { clock.now }, zone: { TimeZone(identifier: "UTC")! })
        _ = k.load()
        var d = Document()
        for n in 0..<120 { d.settings.quiet = n; _ = try k.save(d, revision: n); clock.now += 2 * 3600 }
        let c = k.copies()
        #expect((8...14).contains(c.count) && Set(c.map { $0.stamp.prefix(10) }).count == 8)
        #expect(try k.read(c[0]).settings.quiet == 118)
    }
    @Test func filesAreCheckedByContent() throws {
        let p = Place(), k = Keeper(folder: p.url), a = try file(k, "one", "a:b/../c.pdf")
        #expect(k.get(a.file) == Data("one".utf8) && k.get("../clients.json") == nil && k.file("../../x") == nil)
        #expect(throws: (any Error).self) { try k.put(Data("two".utf8), as: a.file) }
        let u = try k.lend(a)
        let marks = try u.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties
        #expect(u.path.hasPrefix(k.opened.path) && !u.lastPathComponent.contains(":") && marks != nil)
        try Data("changed".utf8).write(to: k.file(a.file)!)
        #expect(k.get(a.file) == nil)
        #expect(throws: (any Error).self) { try k.lend(a) }
        try k.put(Data("one".utf8), as: a.file)
        #expect(k.get(a.file) != nil)
        // A new start empties what was opened and what a crash left behind
        let left = p.url.appendingPathComponent(".clients.json.\(UUID().uuidString)"); try Data("secret".utf8).write(to: left)
        #expect(try k.claim() && !FileManager.default.fileExists(atPath: left.path) && !FileManager.default.fileExists(atPath: k.opened.path))
    }
    @Test func whatRunsIsNotOpened() {
        func w(_ n: String) -> Attachments.Way { Attachments.way(Attachment(name: n, file: "", bytes: 1)) }
        for n in ["a.command", "a.sh", "a.app", "a.pkg", "a.dmg", "a.webloc", "a.py", "a.exe", "a.html", "a.svg", "a", "a.zip", "a.mobileconfig", "a.unknownending", "a.js", "a.terminal", "a.scpt", "a.workflow", "a.PDF.command"] { #expect(w(n) == .onlySave, "\(n)") }
        #expect(w("a.pdf") == .pdf && w("a.JPG") == .picture && w("a.txt") == .text && w("a.docx") == .elsewhere && w("a.xlsx") == .elsewhere)
    }

    // MARK: Removing for good

    /// Somebody with everything, in several older copies; then nothing of them is left in the folder.
    @Test func removedWithoutATrace() throws {
        let p = Place(), clock = Clock(), k = Keeper(folder: p.url, now: { clock.now })
        _ = try k.claim(); _ = k.load()
        var e = editor(), revision = 0
        func save(_ without: Bool = false) throws { revision += 1; clock.now += 4_000; _ = try k.save(e.document, revision: revision, withoutCopy: without) }
        let stay = try e.put(person("Stay", "Here")), shared = try file(k, "shared"), own = try file(k, "own-content"), old = try file(k, "old-content")
        var c = person("Xaveria", "Quillfeather", mail: "xq@quill.example", phone: "+49 77 7777777")
        c.files = [shared, own, old]; c.note = "Zebrawood"
        var t = Contact(.person, first: "X.", last: "Quillfeather", since: today); t.note = "Zebrawood too"
        let id = try e.put(c), twin = try e.put(t)
        try e.edit(stay, "x") { $0.files = [shared] }
        try e.put(Link(from: id, to: stay, role: "Quillsister"))
        try e.put(Entry(contact: id, .call, at: Stamp(today), "Zebrawood call"), today: today)
        try e.put(FollowUp(contact: twin, "Zebrawood again", day: today)); try e.put(Deal(contact: id, "Zebrawood table", step: e.document.steps[0].id, currency: "EUR", since: today), today: today)
        try save(); try e.edit(id, "x") { $0.files = [shared, own] }; try save()
        // Merged: older copies still have the two
        try e.merge(id, twin); try save(); try e.edit(id, "x") { $0.tags = ["Zebra"] }; try save()
        #expect(k.copies().count == 3 && !p.holds("Quillfeather").isEmpty)

        let gone = e.document.contacts[id: id]!
        try e.erase(contact: id)
        #expect(e.undoTitle == nil && e.redoTitle == nil)
        try save(true)
        #expect(k.copies().count == 3)
        // First only here: the copies still have them, and their files stay for the copies
        var r = k.clean(Erasure(gone, isAlso: false), present: e.document)
        #expect(r.stay.count == 3 && r.changed == 0 && k.get(own.file) != nil && r.deleted == 0)
        r = k.clean(Erasure(gone, isAlso: true), present: e.document)
        #expect(r.changed == 3 && r.stay.isEmpty && r.unread.isEmpty && r.problems.isEmpty && r.deleted == 2 && r.kept == 1)
        for s in ["Quillfeather", "Zebra", "xq@quill", "7777777", "Quillsister", own.file, old.file, "own-content", "old-content", gone.key] { #expect(p.holds(s).isEmpty, "\(s)") }
        // The other one is untouched, also in the copies
        #expect(k.get(shared.file) != nil && k.copies().allSatisfy { (try? k.read($0))?.contacts[id: stay]?.display == "Stay Here" })
        #expect(k.load() == .document(e.document))
    }
    /// The same person was there before under another card: that copy is not changed by itself, but it is said.
    @Test func copiesWithAnotherCardOfTheSameAreNamed() throws {
        let p = Place(), clock = Clock(), k = Keeper(folder: p.url, now: { clock.now })
        _ = try k.claim(); _ = k.load()
        var e = editor()
        let first = try e.put(person("Xaveria", "Quillfeather"))
        _ = try k.save(e.document, revision: 1); clock.now += 4_000
        try e.remove(contact: first)
        _ = try k.save(e.document, revision: 2); clock.now += 4_000
        let again = try e.put(person("Xaveria", "Quillfeather")), c = e.document.contacts[id: again]!
        try e.erase(contact: again)
        _ = try k.save(e.document, revision: 3, withoutCopy: true)
        let r = k.clean(Erasure(c, isAlso: true), present: e.document)
        #expect(r.changed == 0 && r.named.count == 1)
        // The name is never written into the note about it
        try k.remember([Erasure(c, isAlso: true)])
        #expect(p.holds("Quillfeather").allSatisfy { r.named.contains($0) })
    }
    @Test func aRemovalThatWasInterruptedIsFinished() throws {
        let p = Place(), k = Keeper(folder: p.url)
        _ = k.load()
        var e = editor()
        let id = try e.put(person("Ada", "Quill")), c = e.document.contacts[id: id]!, x = Erasure(c, isAlso: true)
        #expect(k.unfinished(e.document).isEmpty)
        try k.remember([x])
        #expect(p.holds("Quill").isEmpty)
        // The app ended before it was saved: nobody was removed
        #expect(k.unfinished(e.document).isEmpty)
        try k.remember([x]); try e.erase(contact: id)
        #expect(k.unfinished(e.document).map(\.keys) == [x.keys])
        try k.remember([])
        #expect(k.unfinished(e.document).isEmpty)
    }
    @Test func copiesThatCannotBeReadAreNamed() throws {
        let p = Place(), clock = Clock(), k = Keeper(folder: p.url, now: { clock.now })
        _ = k.load()
        var e = editor(), c = person("Ada", "Quill"); c.files = [try file(k, "x")]
        let id = try e.put(c)
        _ = try k.save(e.document, revision: 1); try e.edit(id, "x") { $0.note = "1" }; _ = try k.save(e.document, revision: 2)
        try Data("broken Ada Quill".utf8).write(to: p.url.appendingPathComponent("clients damaged 2026-01-01 10.00.00.json"))
        c = e.document.contacts[id: id]!
        try e.erase(contact: id); _ = try k.save(e.document, revision: 3, withoutCopy: true)
        let r = k.clean(Erasure(c, isAlso: true), present: e.document)
        #expect(r.unread == ["clients damaged 2026-01-01 10.00.00.json"] && r.changed == 1)
        #expect(try k.deleteOthers().isEmpty && p.holds("Quill").isEmpty)
    }
    @Test func unusedFilesGoOnlyWhenAllCopiesCanBeRead() throws {
        let p = Place(), k = Keeper(folder: p.url)
        _ = k.load()
        var e = editor(), c = person("Ada")
        let used = try file(k, "used"), inCopy = try file(k, "in copy"), unused = try file(k, "unused")
        c.files = [used, inCopy]
        let id = try e.put(c); _ = try k.save(e.document, revision: 1)
        try e.edit(id, "x") { $0.files = [used] }; _ = try k.save(e.document, revision: 2)
        let bad = k.earlier.appendingPathComponent("clients 2020-01-01 10.00.00.json"); try Data("?".utf8).write(to: bad)
        #expect(k.sweep(present: e.document) == 0)
        try FileManager.default.removeItem(at: bad)
        #expect(k.sweep(present: e.document) == 1 && k.get(unused.file) == nil && k.get(inCopy.file) != nil && k.get(used.file) != nil)
    }
    @Test func whereOthersNameThem() throws {
        var e = editor()
        let a = try e.put(person("Ada", "Quill", mail: "ada@x.example", phone: "+49 30 5550101")), b = try e.put(person("Ben", "Alt"))
        try e.edit(b, "x") { $0.note = "Friend of ada  QUILL" }
        try e.put(Entry(contact: b, .note, at: Stamp(today), "Adaquillo and Quill Ada"), today: today)
        try e.put(Entry(contact: b, .note, at: Stamp(today), "Write", agreed: "to ada@x.example."), today: today)
        try e.put(Entry(contact: a, .note, at: Stamp(today), "Ada Quill"), today: today)
        let c = e.document.contacts[id: a]!, m = Traces.mentions(of: c, in: e.document)
        #expect(m.count == 2 && m.some.map(\.place) == ["Note", "History"] && m.some.allSatisfy { $0.contact == b })
        try e.erase(contact: a)
        #expect(Traces.mentions(of: c, in: e.document).count == 2)
        // A short first name alone is not looked for
        #expect(Traces.mentions(of: person("Ben"), in: e.document).count == 0)
    }

    // MARK: Safe copies and the file about one person

    @Test func safeCopy() throws {
        let p = Place(), k = Keeper(folder: p.url), u = p.url.appendingPathComponent("copy.zip")
        var e = editor(), c = person("Ada"); c.files = [try file(k, "one"), Attachment(name: "gone.pdf", file: Attachments.name(Data("gone".utf8)), bytes: 4)]
        try e.put(c)
        #expect(try Archive.write(e.document, files: k.get, to: u) == [c.files[1].file])
        let r = try Archive.open(Data(contentsOf: u))
        #expect(r.document == e.document && r.missing == 1 && r.files == [c.files[0].file])
        #expect(try r.file(c.files[0].file) == Data("one".utf8))
        // One wrong letter, wherever it is, is noticed or changes nothing
        let good = try Data(contentsOf: u)
        for n in stride(from: 0, to: good.count, by: 3) {
            var b = good; b[n] ^= 1
            if let x = try? Archive.open(b), let f = try? x.files.map({ try x.file($0) }) { #expect(x.document == e.document && f.allSatisfy { $0 == Data("one".utf8) }) }
        }
    }
    @Test func everythingAboutOnePerson() throws {
        let p = Place(), k = Keeper(folder: p.url), u = p.url.appendingPathComponent("ada.zip")
        var e = editor(), c = person("Ada", "Quill"); c.files = [try file(k, "one"), try file(k, "two", "PLAN.pdf"), try file(k, "three", "../../evil.pdf")]
        let a = try e.put(c), b = try e.put(person("Ben", "Alt")); try e.put(Link(from: a, to: b, role: "Sister"))
        try e.put(Entry(contact: a, .call, at: Stamp(today, 70), "Mine"), today: today); try e.put(Entry(contact: b, .call, at: Stamp(today), "Private to Ben"), today: today)
        let x = try Dossier(a, e.document, Book(e.document), today: today)
        #expect(try x.write(sheet: Data("pdf".utf8), card: Data("card".utf8), files: k.get, to: u) == [])
        let q = Process(); q.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); q.arguments = ["-q", u.path, "-d", p.url.appendingPathComponent("out").path]
        try q.run(); q.waitUntilExit()
        #expect(q.terminationStatus == 0)
        let names = (FileManager.default.enumerator(atPath: p.url.appendingPathComponent("out").path)?.allObjects as? [String] ?? []).sorted()
        #expect(names.count == 7 && names.contains("Files/PLAN 2.pdf") && !names.contains { $0.contains("..") && $0.contains("/evil") && $0.contains("../") })
        let j = String(decoding: try Data(contentsOf: p.url.appendingPathComponent("out/data.json")), as: UTF8.self)
        #expect(j.contains("Mine") && j.contains("Sister") && !j.contains("Private to Ben"))
    }
}
final class Clock: @unchecked Sendable { var now = Date(timeIntervalSince1970: 1_798_000_000) }
