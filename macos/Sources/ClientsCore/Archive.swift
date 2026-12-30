import Foundation

/// Everything in one ordinary ZIP file, not compressed: `clients.json`, and the files of the customers in `Files/`.
public enum Archive {
    static let main = "clients.json"
    /// Gives back the names of files that were gone.
    @discardableResult public static func write(_ d: Document, files: (String) -> Data?, to u: URL, most: Int = Limits.archive) throws -> [String] {
        do throws(Refusal) { try Check.document(d) } catch { throw Refusal("The data has a mistake and is not written: \(error.text)") }
        var gone: [String] = []
        try pack(to: u, most: most) { add in
            let data = try FileFormat.encode(d)
            guard data.count <= Limits.file else { throw Refusal("The data is larger than \(Limits.file / 1_048_576) MB. The app could not read such a copy.") }
            try add(main, data)
            for f in d.files.sorted() { try autoreleasepool { if let x = files(f) { try add("Files/" + f, x) } else { gone.append(f) } } }
        }
        return gone
    }
    private final class Begun: @unchecked Sendable { private let lock = NSLock(); private var all: Set<URL> = []; func change(_ go: (inout Set<URL>) -> Void) { lock.withLock { go(&all) } } }
    private static let begun = Begun()
    /// When the app ends in the middle: half a copy has everything of the customers and does not stay.
    public static func giveUp() { begun.change { for u in $0 { try? FileManager.default.removeItem(at: u) } } }
    /// A new folder that is there as a whole or not at all. When the name is taken, it gets a number.
    public static func folder(_ name: String, in place: URL, _ body: (URL) throws -> Void) throws -> URL {
        let f = FileManager.default, temporary = place.appendingPathComponent(".\(name).\(UUID().uuidString)", isDirectory: true)
        begun.change { $0.insert(temporary) }
        defer { begun.change { $0.remove(temporary) }; try? f.removeItem(at: temporary) }
        try f.createDirectory(at: temporary, withIntermediateDirectories: false)
        try body(temporary)
        var u = place.appendingPathComponent(name, isDirectory: true), n = 2
        while f.fileExists(atPath: u.path), n < 1_000 { u = place.appendingPathComponent("\(name) (\(n))", isDirectory: true); n += 1 }
        // Does not write over anything either
        try f.moveItem(at: temporary, to: u)
        return u
    }
    /// Beside the wanted place, then renamed: never half a file under the right name.
    static func pack(to u: URL, most: Int = Limits.archive, _ body: ((String, Data) throws -> Void) throws -> Void) throws {
        let temporary = u.deletingLastPathComponent().appendingPathComponent(".\(u.lastPathComponent).\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: temporary.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw Refusal("Nothing can be written there.") }
        begun.change { $0.insert(temporary) }
        defer { begun.change { $0.remove(temporary) } }
        var isDone = false
        defer { if !isDone { try? FileManager.default.removeItem(at: temporary) } }
        let h = try FileHandle(forWritingTo: temporary)
        defer { try? h.close() }
        var at = 0, list = Data(), count = 0
        func add(_ name: String, _ data: Data) throws {
            guard at + data.count + list.count + 100_000 < most, count < 65_000 else { throw Refusal("Such a file can have at most 4 GB and 65,000 files.") }
            let n = Data(name.utf8), sum = CRC.of(data)
            // Stored, names in UTF-8, 1 January 1980: nothing about when and where it was made
            var common = Data()
            common.add16(20); common.add16(0x0800); common.add16(0); common.add16(0); common.add16(0x21); common.add32(sum); common.add32(UInt32(data.count)); common.add32(UInt32(data.count)); common.add16(UInt16(n.count)); common.add16(0)
            var head = Data([0x50, 0x4B, 3, 4])
            head += common; head += n
            try h.write(contentsOf: head)
            try h.write(contentsOf: data)
            list += Data([0x50, 0x4B, 1, 2]); list.add16(20); list += common
            list.add16(0); list.add16(0); list.add16(0); list.add32(0); list.add32(UInt32(at)); list += n
            at += head.count + data.count
            count += 1
        }
        try body(add)
        var end = Data([0x50, 0x4B, 5, 6])
        end.add16(0); end.add16(0); end.add16(UInt16(count)); end.add16(UInt16(count)); end.add32(UInt32(list.count)); end.add32(UInt32(at)); end.add16(0)
        try h.write(contentsOf: list + end)
        try h.synchronize()
        guard rename(temporary.path, u.path) == 0 else { throw Refusal(String(cString: strerror(errno))) }
        isDone = true
    }

    /// A copy that was opened and looked through. Nothing of it is used yet.
    public struct Opened: Sendable {
        public let document: Document
        private let data: Data, places: [String: Range<Int>]
        init(_ d: Document, _ data: Data, _ places: [String: Range<Int>]) { (document, self.data, self.places) = (d, data, places) }
        /// Customers have it, but it is not in the copy.
        public var missing: Int { document.files.count { places[$0] == nil } }
        public var files: [String] { document.files.filter { places[$0] != nil }.sorted() }
        public func file(_ n: String) throws -> Data {
            guard let r = places[n] else { throw Refusal("A file is missing.") }
            let d = data.subdata(in: r)
            guard Attachments.name(d) == n else { throw Refusal("A file in the copy is damaged: \(n.prefix(12))…") }
            return d
        }
    }
    /// The whole copy, or an error.
    public static func open(_ data: Data) throws -> Opened {
        let other = Refusal("This is not a safe copy of Novrin Clients, or it is damaged.")
        guard data.count >= 22, data.count <= Limits.archive, data.startIndex == 0 else { throw other }
        guard let end = stride(from: data.count - 22, through: max(0, data.count - 22 - 65_535), by: -1).first(where: { data.get32($0) == 0x0605_4B50 }) else { throw other }
        let count = Int(data.get16(end + 10)), size = Int(data.get32(end + 12)), start = Int(data.get32(end + 16))
        guard count > 0, start + size <= end else { throw other }
        var at = start, places: [String: Range<Int>] = [:], json: Range<Int>?
        for _ in 0..<count {
            guard at + 46 <= start + size, data.get32(at) == 0x0201_4B50 else { throw other }
            let method = data.get16(at + 10), flags = data.get16(at + 8), sum = data.get32(at + 16), packed = Int(data.get32(at + 20)), full = Int(data.get32(at + 24)), n = Int(data.get16(at + 28)), more = Int(data.get16(at + 30)) + Int(data.get16(at + 32)), head = Int(data.get32(at + 42))
            guard at + 46 + n + more <= start + size, let name = String(data: data.subdata(in: at + 46..<at + 46 + n), encoding: .utf8) else { throw other }
            at += 46 + n + more
            // Anything else in it is not looked at
            let file = name.hasPrefix("Files/") ? String(name.dropFirst(6)) : ""
            guard name == main || Attachments.isName(file) else { continue }
            guard method == 0, packed == full, flags & 1 == 0 else { throw Refusal("This copy was packed again by another program. Only a copy as Novrin Clients saved it can be read.") }
            guard head + 30 <= start, data.get32(head) == 0x0403_4B50 else { throw other }
            let from = head + 30 + Int(data.get16(head + 26)) + Int(data.get16(head + 28))
            guard from + full <= start else { throw other }
            if name == main {
                guard json == nil, full <= Limits.file, CRC.of(data.subdata(in: from..<from + full)) == sum else { throw other }
                json = from..<from + full
            } else {
                guard full <= Limits.sheet, places.updateValue(from..<from + full, forKey: file) == nil else { throw other }
            }
        }
        guard let json else { throw other }
        return Opened(try FileFormat.decode(data.subdata(in: json)), data, places)
    }
}
private extension Data {
    mutating func add16(_ n: UInt16) { append(contentsOf: [UInt8(n & 255), UInt8(n >> 8)]) }
    mutating func add32(_ n: UInt32) { add16(UInt16(n & 0xFFFF)); add16(UInt16(n >> 16)) }
    func get16(_ i: Int) -> UInt16 { UInt16(self[i]) | UInt16(self[i + 1]) << 8 }
    func get32(_ i: Int) -> UInt32 { UInt32(get16(i)) | UInt32(get16(i + 2)) << 16 }
}
/// The checksum of ZIP files.
enum CRC {
    private static let table: [UInt32] = (0..<256).map { n in (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 } }
    static func of(_ d: Data) -> UInt32 {
        table.withUnsafeBufferPointer { t in d.withUnsafeBytes { b in var c = UInt32.max; for x in b { c = t[Int((c ^ UInt32(x)) & 255)] ^ (c >> 8) }; return ~c } }
    }
}
