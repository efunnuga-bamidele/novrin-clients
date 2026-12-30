import CoreServices
import CryptoKit
import Foundation

/// The files on the disk. Every method may be called from any thread, one at a time.
public final class Keeper: @unchecked Sendable {
    public enum Loaded: Equatable, Sendable {
        case fresh, document(Document)
        /// Customers were saved here before, but their file is gone.
        case missing
        /// The file is there and stays as it is.
        case trouble(Trouble), unreadable(String)
    }
    public struct Saved: Equatable, Sendable {
        /// Another program had changed the file; that one is kept here.
        public var elsewhere: URL?
        /// Something beside the file could not be written.
        public var warning: String?
    }
    public struct Copy: Equatable, Sendable, Identifiable {
        public let url: URL, stamp: String
        public var id: String { url.lastPathComponent }
    }

    public let folder: URL
    public var file: URL { folder.appendingPathComponent("clients.json") }
    public var earlier: URL { folder.appendingPathComponent("Earlier versions", isDirectory: true) }
    private let now: @Sendable () -> Date, zone: @Sendable () -> TimeZone
    private let turn = NSRecursiveLock(), most: Int
    /// What the file held when this app last read or wrote it.
    private var known: SHA256Digest?
    var moment: Date { now() }
    /// Says that customers were saved here once, also when their file is gone before the first earlier version.
    private static let mark = ".used"
    private var mayWrite = false, lastCopy: Date?, lock: Int32 = -1, lastRevision: Int?
    /// The last version of another program that was kept, so that it is not kept again with every try.
    private var foreign: (digest: SHA256Digest, url: URL)?

    public init(folder: URL, now: @escaping @Sendable () -> Date = { Date() }, zone: @escaping @Sendable () -> TimeZone = { .current }, most: Int = Limits.file) {
        (self.folder, self.now, self.zone, self.most) = (folder, now, zone, most)
    }
    deinit { if lock >= 0 { close(lock) } }

    /// False when another running app has this folder.
    public func claim() throws -> Bool {
        try turn.withLock {
            guard lock < 0 else { return true }
            try make(folder)
            let f = open(folder.appendingPathComponent(".lock").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
            guard f >= 0 else { throw Self.fault() }
            guard flock(f, LOCK_EX | LOCK_NB) == 0 else {
                let code = errno
                close(f)
                if code == EWOULDBLOCK { return false }
                throw Refusal(String(cString: strerror(code)))
            }
            lock = f
            // What a crash left half written holds data too
            for place in [folder, earlier, files] { for n in (try? FileManager.default.contentsOfDirectory(atPath: place.path)) ?? [] where n.hasPrefix(".") && Self.isLeftover(n) { try? FileManager.default.removeItem(at: place.appendingPathComponent(n)) } }
            try? FileManager.default.removeItem(at: opened)
            return true
        }
    }

    // MARK: Reading

    public func load() -> Loaded {
        turn.withLock {
            (mayWrite, lastRevision, known) = (false, nil, nil)
            do {
                let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
                let wasUsed = !copies().isEmpty || names.contains(Self.mark) || names.contains { n in ["clients damaged ", "clients changed elsewhere "].contains(where: n.hasPrefix) }
                guard let data = try read(file) else { mayWrite = !wasUsed; return wasUsed ? .missing : .fresh }
                let d = try FileFormat.decode(data)
                (known, mayWrite) = (SHA256.hash(data: data), true)
                return .document(d)
            } catch let t as Trouble { return .trouble(t) } catch { return .unreadable(error.localizedDescription) }
        }
    }
    // MARK: Writing

    /// `withoutCopy`: the state before does not stay as an older copy.
    public func save(_ d: Document, revision: Int, withoutCopy: Bool = false) throws -> Saved {
        try turn.withLock {
            guard mayWrite else { throw Refusal("The file on the disk could not be read, so it is not overwritten.") }
            // A slow save never lands after a newer one
            if let last = lastRevision, revision < last { return Saved() }
            do throws(Refusal) { try Check.document(d) } catch { throw Refusal("The data has a mistake and is not written: \(error.text)") }
            let data = try FileFormat.encode(d)
            // What is written can be opened again
            guard data.count <= most else { throw Refusal("Your data would be larger than \(most / 1_048_576) MB, and the app could not open it again. Take back the last step, or remove long texts.") }
            var result = Saved()
            if data.count > most / 10 * 9 { result.warning = "Your data is almost as large as it can be: \(data.count / 1_048_576) of \(most / 1_048_576) MB. Beyond that nothing more can be saved." }
            let there = try read(file)
            if let there, SHA256.hash(data: there) != known {
                let digest = SHA256.hash(data: there)
                let kept: URL
                if let f = foreign, f.digest == digest, FileManager.default.fileExists(atPath: f.url.path) { kept = f.url } else {
                    kept = free("clients changed elsewhere")
                    try write(there, to: kept)
                    foreign = (digest, kept)
                }
                result.elsewhere = kept
            }
            let isTime = lastCopy.map { abs(now().timeIntervalSince($0)) >= 3600 } ?? true
            if isTime, !withoutCopy, let there, there != data { do { try keep(there) } catch { result.warning = "The older copy could not be written: \(error.localizedDescription)" } }
            try make(folder)
            try write(data, to: file.resolvingSymlinksInPath())
            // From here on it is on the disk
            (known, lastRevision) = (SHA256.hash(data: data), revision)
            let sign = folder.appendingPathComponent(Self.mark)
            if !FileManager.default.fileExists(atPath: sign.path) { do { try write(Data(), to: sign) } catch { result.warning = result.warning ?? "A small file beside the data could not be written: \(error.localizedDescription)" } }
            return result
        }
    }

    /// The user goes on without a damaged file. It is renamed, never deleted. A newer one stays. Nil when there is no file.
    @discardableResult public func setAside() throws -> URL? {
        try turn.withLock {
            var there: stat = stat()
            if lstat(file.path, &there) != 0, errno == ENOENT { (known, mayWrite, lastRevision) = (nil, true, nil); return nil }
            if let data = try? read(file) {
                do throws(Trouble) { _ = try FileFormat.decode(data) } catch { if case .newer = error { throw Refusal("The file is from a newer version and stays where it is.") } }
            }
            let kept = free("clients damaged")
            guard renamex_np(file.path, kept.path, UInt32(RENAME_EXCL)) == 0 else { throw Self.fault() }
            (known, mayWrite, lastRevision) = (nil, true, nil)
            return kept
        }
    }

    // MARK: Older copies

    /// The file as it is now, before something takes its place.
    public func keepCopy() throws { try turn.withLock { if let d = try read(file) { try keep(d) } } }
    private func keep(_ data: Data) throws {
        try make(earlier)
        try write(data, to: free("clients", in: earlier))
        lastCopy = now()
        try prune()
    }
    /// The newest first.
    public func copies() -> [Copy] {
        turn.withLock {
            ((try? FileManager.default.contentsOfDirectory(at: earlier, includingPropertiesForKeys: nil)) ?? []).compactMap { u in
                let n = u.lastPathComponent
                guard n.hasPrefix("clients "), n.hasSuffix(".json") else { return nil }
                let stamp = String(n.dropFirst(8).dropLast(5))
                guard stamp.count >= 19, Day(text: String(stamp.prefix(10))) != nil else { return nil }
                return Copy(url: u, stamp: stamp)
            }.sorted { $0.stamp.compare($1.stamp, options: .numeric) == .orderedDescending }
        }
    }
    public func read(_ c: Copy) throws -> Document {
        guard let data = try read(c.url) else { throw Refusal("This copy is no longer there.") }
        return try FileFormat.decode(data)
    }
    /// The newest 6, and the last of each of the latest 8 days.
    private func prune() throws {
        let all = copies()
        var days: [String] = [], keep = Set(all.prefix(6).map(\.id))
        for c in all where !days.contains(String(c.stamp.prefix(10))) && days.count < 8 { days.append(String(c.stamp.prefix(10))); keep.insert(c.id) }
        for c in all where !keep.contains(c.id) { try FileManager.default.removeItem(at: c.url) }
    }

    // MARK: Files of customers

    public var files: URL { folder.appendingPathComponent("Files", isDirectory: true) }
    /// Copies for other programs. Emptied when the app starts and ends.
    public var opened: URL { folder.appendingPathComponent("Opened", isDirectory: true) }
    public func file(_ name: String) -> URL? { Attachments.isName(name) ? files.appendingPathComponent(name) : nil }
    /// Kept once, under its checksum. What is there and whole is not written again.
    public func put(_ d: Data, as name: String) throws {
        guard let u = file(name), Attachments.name(d) == name else { throw Refusal("The file does not fit its name.") }
        if let there = try? Data(contentsOf: u, options: .mappedIfSafe), there.count == d.count, Attachments.name(there) == name { return }
        try make(files)
        try write(d, to: u)
    }
    /// Whole, or nil when it is gone or was changed.
    public func get(_ name: String) -> Data? {
        guard let u = file(name), let d = try? Data(contentsOf: u, options: .mappedIfSafe), Attachments.name(d) == name else { return nil }
        return d
    }
    /// A copy with its own name, for the program that it belongs to. Marked as coming from elsewhere, so that macOS looks at it first.
    public func lend(_ a: Attachment) throws -> URL {
        guard let d = get(a.file) else { throw Refusal("The file is gone, or it was changed.") }
        let place = opened.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try make(place)
        var u = place.appendingPathComponent(Attachments.fileName(a.name, 150))
        try write(d, to: u)
        var v = URLResourceValues()
        v.quarantineProperties = [kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherAttachment, kLSQuarantineAgentNameKey as String: "Novrin Clients"]
        try u.setResourceValues(v)
        // Changes in the other program would not come back, so it says that it cannot be changed
        try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: u.path)
        return u
    }
    public func closeOpened() { try? FileManager.default.removeItem(at: opened) }

    func alone<T>(_ body: () throws -> T) rethrows -> T { try turn.withLock(body) }

    // MARK: The disk

    private func read(_ u: URL) throws -> Data? {
        do { return try Data(contentsOf: u) } catch CocoaError.fileReadNoSuchFile { return nil }
    }
    private func make(_ u: URL) throws { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
    private func free(_ name: String, in place: URL? = nil) -> URL {
        let c = Day.calendar(zone()).dateComponents([.hour, .minute, .second], from: now())
        let stamp = "\(Day(now(), in: zone()).text) \(Day.pad(c.hour ?? 0, 2)).\(Day.pad(c.minute ?? 0, 2)).\(Day.pad(c.second ?? 0, 2))"
        var n = 1
        while true {
            let u = (place ?? folder).appendingPathComponent("\(name) \(stamp)\(n == 1 ? "" : " \(n)").json")
            if !FileManager.default.fileExists(atPath: u.path) { return u }
            n += 1
        }
    }
    private func write(_ data: Data, to u: URL) throws { try Self.write(data, to: u) }
    /// Beside the file, on the disk for certain, then in its place: a crash or a power cut leaves the old one or the new one.
    public static func write(_ data: Data, to u: URL) throws {
        let temporary = u.deletingLastPathComponent().appendingPathComponent(".\(u.lastPathComponent).\(UUID().uuidString)")
        let f = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard f >= 0 else { throw fault() }
        var isDone = false
        defer { if !isDone { unlink(temporary.path) } }
        do {
            defer { close(f) }
            try data.withUnsafeBytes { b in
                var at = 0
                while at < b.count {
                    let n = Darwin.write(f, b.baseAddress! + at, b.count - at)
                    if n < 0 { if errno == EINTR { continue }; throw fault() }
                    at += n
                }
            }
            if fcntl(f, F_FULLFSYNC) != 0, fsync(f) != 0 { throw fault() }
        }
        guard rename(temporary.path, u.path) == 0 else { throw fault() }
        isDone = true
        // The new name too, so that what was saved is there after a power cut
        let place = open(u.deletingLastPathComponent().path, O_RDONLY | O_CLOEXEC)
        if place >= 0 { if fcntl(place, F_FULLFSYNC) != 0 { fsync(place) }; close(place) }
    }
    /// `.clients.json.<number>`, as `write` makes them.
    private static func isLeftover(_ n: String) -> Bool { UUID(uuidString: String(n.suffix(36))) != nil && n.count > 38 }
    private static func fault() -> any Error { Refusal(String(cString: strerror(errno))) }
}
