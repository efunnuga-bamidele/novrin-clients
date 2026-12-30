import ClientsCore
import Foundation
import Testing
@testable import NovrinClients

/// Only when asked: NOVRIN_MEASURE=1. 20,000 customers and 200,000 entries. It prints, and expects only what is far from any limit.
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["NOVRIN_MEASURE"] != nil)) struct SizeTests {
    @Test func largeData() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("novrin-clients-size-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let clock = ContinuousClock()
        func say(_ s: String, _ t: Duration) { print("SIZE", s, t.formatted(.units(allowed: [.milliseconds], width: .abbreviated))) }
        func time<T>(_ s: String, _ go: () throws -> T) rethrows -> T { var r: T!; say(s, try clock.measure { r = try go() }); return r }
        let d = time("make") { Sample.many(20_000, entries: 200_000) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let k = Keeper(folder: folder), data = try time("encode") { try FileFormat.encode(d) }
        print("SIZE file", data.count / 1_000_000, "MB")
        try data.write(to: k.file)
        let m = time("model, until the window is there") { ClientsModel(keeper: k, world: Demo.world) }
        let from = clock.now
        while m.isLoading || m.isBusy { try await Task.sleep(for: .milliseconds(5)) }
        say("until the data is there", clock.now - from)
        let id = m.document.contacts.first!.id
        time("an entry") { _ = m.attempt { try $0.put(Entry(contact: id, .call, at: m.now, "Talked about the table"), today: m.today) } }
        time("a change of a customer") { _ = m.attempt { try $0.edit(id, "x") { $0.note = "New" } } }
        time("undo") { m.undo() }
        for q in ["t", "ta", "table", "zzzz", "+49 1555"] { time("search \(q)") { m.query = q } }
        m.query = ""
        time("sort by heard") { m.sorting = .heard }
        time("find in a form") { _ = m.findContacts("an") }
        time("notices") { _ = m.book.notices(m.now) }
        time("save, waited for") { _ = m.saveNow() }
        let look = clock.now
        await m.lookForDoubles()
        say("doubles, \(m.doubles?.pairs.count ?? -1)", clock.now - look)
        for _ in 0..<3 { try k.keepCopy() }
        let gone = clock.now
        time("erase, in the window") { m.erase(id, isAlso: true) }
        while m.isBusy { try await Task.sleep(for: .milliseconds(5)) }
        say("erase with \(k.copies().count) older copies", clock.now - gone)
        #expect(clock.now - gone < .seconds(120))
        #expect(m.saveProblem == nil)
    }
}
