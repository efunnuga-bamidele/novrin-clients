import Foundation

/// What stays of somebody who was removed for good, and taking them out of the older copies too.
public struct Traces: Sendable {
    /// A place in the records of others where the name, e-mail or number still stands.
    public struct Mention: Identifiable, Equatable, Sendable { public var id: Int, contact: ID, place: String, text: String }

    public typealias Found = (some: [Mention], count: Int)
    /// What the texts of others are searched for.
    static func words(_ c: Contact) -> [String] {
        let name = Words.fold(c.kind == .company ? c.name : [c.first, c.last].filter { !$0.isEmpty }.joined(separator: " "))
        // As whole words, so also a short one: BMW. One letter would be found everywhere
        return ((name.count >= 2 ? [name] : []) + c.emails.map { Words.fold($0.text) }).filter { !$0.isEmpty }
    }
    /// The digits of the numbers in a text, without what differs at home and abroad.
    static func numbers(_ t: [UInt8]) -> [String] {
        var out: [String] = [], run: [UInt8] = [], n = 0
        func end() { let d = run.drop { $0 == 48 }; if d.count >= 7 { out.append(String(decoding: d, as: UTF8.self)) }; run = [] }
        while n < t.count {
            let b = t[n]
            if b == 40, n + 2 < t.count, t[n + 1] == 48, t[n + 2] == 41 { n += 3; continue }
            if (48...57).contains(b) { run.append(b) } else if ![32, 43, 40, 41, 45, 46, 47].contains(b) { end() } else if b == 43 { end() }
            n += 1
        }
        end()
        return out
    }
    /// The first 200, and how many there are. Before or after the removal: what belongs to them does not count.
    public static func mentions(of c: Contact, in d: Document) -> Found {
        let words = Self.words(c).map { Array($0.utf8) }, own = c.phones.compactMap { Doubles.number($0.text)?.digits }
        guard !words.isEmpty || !own.isEmpty else { return ([], 0) }
        var out: [Mention] = [], count = 0
        func isWord(_ b: UInt8) -> Bool { (65...90).contains(b) || (48...57).contains(b) || b >= 128 }
        func holds(_ s: String) -> Bool {
            guard !s.isEmpty else { return false }
            let t = Array(Words.fold(s).utf8)
            // However it is written: 030 5550101, +49 30 5550101. Two numbers side by side count too
            if !own.isEmpty, t.lazy.filter({ (48...57).contains($0) }).prefix(7).count == 7, numbers(t).contains(where: { x in own.contains { Doubles.isSame($0, x) || x.contains($0) } }) { return true }
            return words.contains { w in
                guard t.count >= w.count else { return false }
                var from = 0
                while from + w.count <= t.count {
                    guard let at = t.withUnsafeBytes({ b in w.withUnsafeBytes { memmem(b.baseAddress! + from, t.count - from, $0.baseAddress!, w.count).map { $0 - UnsafeMutableRawPointer(mutating: b.baseAddress!) } } }) else { return false }
                    if (at == 0 || !isWord(t[at - 1])) && (at + w.count == t.count || !isWord(t[at + w.count])) { return true }
                    from = at + 1
                }
                return false
            }
        }
        func look(_ id: ID, _ place: String, _ s: String) { if holds(s) { count += 1; if out.count < 200 { out.append(Mention(id: count, contact: id, place: place, text: Words.short(s, 120))) } } }
        d.contacts.forEach { x in
            guard x.id != c.id, x.key != c.key else { return }
            look(x.id, "Name", x.display); look(x.id, "Note", x.note); look(x.id, "How they came", x.source)
            for f in x.fields { look(x.id, f.name, f.text) }
            for r in x.emails + x.phones + x.webs { look(x.id, "Number or address", r.text) }
            for a in x.addresses { look(x.id, "Address", a.lines.joined(separator: " ")) }
            for t in x.tags { look(x.id, "Tag", t) }
            for f in x.files { look(x.id, "Name of a file", f.name) }
        }
        d.links.forEach { if $0.from != c.id, $0.to != c.id { look($0.from, "Link", $0.role) } }
        d.entries.forEach { e in if e.contact != c.id { look(e.contact, "History", e.text + (e.agreed.isEmpty ? "" : " · " + e.agreed)) } }
        d.followUps.forEach { f in if f.contact != c.id { look(f.contact, "Follow-up", f.text) } }
        d.deals.forEach { w in if w.contact != c.id { look(w.contact, "Work", w.title + (w.note.isEmpty ? "" : " · " + w.note)) } }
        return (out, count)
    }
}
/// What has to be done after somebody was removed for good. Kept on the disk until it is done, without any name.
public struct Erasure: Codable, Equatable, Sendable {
    /// Whether this is the person, also when they were merged.
    public func isAbout(_ x: Contact) -> Bool { keys.contains(x.key) || x.former.contains(where: keys.contains) }
    public var keys: [String], files: [String], isAlso: Bool
    /// To look for the name in the older copies. Only in memory, never written.
    public private(set) var who: Contact?
    private enum CodingKeys: CodingKey { case keys, files, isAlso }
    /// `isAlso`: out of the older copies too.
    public init(_ c: Contact, isAlso: Bool) { (keys, files, self.isAlso) = ([c.key] + c.former, c.stored, isAlso); who = c; who?.id = -1 }
}
extension Keeper {
    private var note: URL { folder.appendingPathComponent(".erasing") }
    /// Before the file is saved without them: then it can be finished also after a crash.
    public func remember(_ all: [Erasure]) throws { try alone { if all.isEmpty { try? FileManager.default.removeItem(at: note) } else { try Self.write(JSONEncoder().encode(all), to: note) } } }
    /// Those that were begun and not finished.
    public func unfinished() -> [Erasure] { alone { (try? Data(contentsOf: note)).flatMap { try? JSONDecoder().decode([Erasure].self, from: $0) } ?? [] } }
    /// What was done with the files on this Mac.
    public struct Cleaned: Equatable, Sendable {
        /// Older copies out of which the person was taken.
        public var changed = 0
        /// Those that still hold the person, because the user wanted it so, or because writing failed.
        public var stay: [String] = []
        /// Those without this person, where another card or a text still has the name, e-mail or number.
        public var named: [String] = []
        /// Files that this app cannot look into.
        public var unread: [String] = []
        /// Files of the person that were deleted, and those that stay because another customer has the same.
        public var deleted = 0, kept = 0, problems: [String] = []
        public init() {}
        /// Something is still to be done, and is tried again at the next start.
        public var isOwed: Bool { !problems.isEmpty }
        public mutating func add(_ x: Cleaned) {
            func join(_ a: [String], _ b: [String]) -> [String] { a + b.filter { !a.contains($0) } }
            (changed, deleted, kept) = (max(changed, x.changed), deleted + x.deleted, kept + x.kept)
            (stay, named, unread, problems) = (join(stay, x.stay), join(named, x.named), join(unread, x.unread), join(problems, x.problems))
        }
    }
    /// Everything beside the present file that may hold customers: older copies, versions of other programs, damaged files.
    func others() throws -> [URL] {
        let here = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { u in ["clients damaged ", "clients changed elsewhere "].contains { u.lastPathComponent.hasPrefix($0) } }
        let old = FileManager.default.fileExists(atPath: earlier.path) ? try FileManager.default.contentsOfDirectory(at: earlier, includingPropertiesForKeys: nil).filter { !$0.lastPathComponent.hasPrefix(".DS_Store") } : []
        return (here + old).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    /// After the person is out of the present file. `isAlso`: out of the older copies too. Files go only when nobody else has them, also not in an older copy.
    public func clean(_ e: Erasure, present d: Document) -> Cleaned {
        alone {
            var out = Cleaned(), used = d.files
            let keys = Set(e.keys), own = Set(e.files), isAlso = e.isAlso
            func has(_ x: Contact) -> Bool { keys.contains(x.key) || x.former.contains(where: keys.contains) }
            var files = own
            let all: [URL]
            do { all = try others() } catch { out.problems.append("The older copies could not be listed: \(error.localizedDescription)"); return out }
            for u in all {
                autoreleasepool {
                    let name = u.lastPathComponent
                    guard let data = try? Data(contentsOf: u), var x = try? FileFormat.decode(data) else { out.unread.append(name); return }
                    let ids = Set(x.contacts.lazy.filter(has).map(\.id))
                    if !ids.isEmpty {
                        // In an older copy they may have had files that they have no more
                        for i in ids { files.formUnion(x.contacts[id: i]?.stored ?? []) }
                        if isAlso {
                            x.cut(ids)
                            do { try Check.document(x); try Keeper.write(FileFormat.encode(x), to: u); out.changed += 1 } catch { out.stay.append(name); out.problems.append("“\(name)” could not be changed: \(error.localizedDescription)") }
                        } else { out.stay.append(name) }
                    }
                    used.formUnion(x.files)
                    if ids.isEmpty || isAlso, let who = e.who, Traces.mentions(of: who, in: x).count > 0 { out.named.append(name) }
                }
            }
            for f in files {
                guard let u = file(f), FileManager.default.fileExists(atPath: u.path) else { continue }
                // An older copy that still has the person needs the file too, if the user wants to keep it
                if used.contains(f) { out.kept += 1; continue }
                do { try FileManager.default.removeItem(at: u); out.deleted += 1 } catch { out.problems.append("A file of the person could not be deleted: \(error.localizedDescription)") }
            }
            closeOpened()
            return out
        }
    }
    /// Files that nothing uses, not even an older copy. Only when all of them can be read; otherwise nothing goes. For the start of the app, when there is no step for undo.
    @discardableResult public func sweep(present d: Document) -> Int {
        alone {
            let there = ((try? FileManager.default.contentsOfDirectory(atPath: files.path)) ?? []).filter(Attachments.isName)
            var used = d.files
            guard there.contains(where: { !used.contains($0) }), let all = try? others() else { return 0 }
            for u in all { guard let data = try? Data(contentsOf: u), let x = try? FileFormat.decode(data) else { return 0 }; used.formUnion(x.files) }
            var n = 0
            for f in there where !used.contains(f) { if let u = file(f), (try? FileManager.default.removeItem(at: u)) != nil { n += 1 } }
            return n
        }
    }
    /// All older copies, and what other programs or damage left. Gives back those that stay.
    public func deleteOthers() throws -> [String] {
        try alone { try others().filter { u in do { try FileManager.default.removeItem(at: u); return false } catch { return true } }.map(\.lastPathComponent) }
    }
}
