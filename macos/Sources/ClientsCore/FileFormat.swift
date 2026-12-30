import Foundation

/// Why a file cannot be used, in words for the user.
public enum Trouble: Error, Equatable, Sendable, LocalizedError {
    case notClients, newer(Int), damaged(String), large
    public var text: String {
        switch self {
        case .notClients: "This is not a file of Novrin Clients."
        case .newer(let v): "It was made by a newer version of Novrin Clients (format \(v)). Update the app to open it."
        case .large: "It is larger than \(Limits.file / 1_048_576) MB, more than the app reads."
        case .damaged(let why): "It is damaged: \(why)"
        }
    }
    public var errorDescription: String? { text }
}

public enum FileFormat {
    public static let name = "novrin-clients", version = 1
    private struct Head: Codable { var format: String?, version: Int? }
    private struct File: Encodable {
        var head: Head, body: Document
        func encode(to e: any Encoder) throws { try head.encode(to: e); try body.encode(to: e) }
    }
    public static func encode(_ d: Document) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try e.encode(File(head: Head(format: name, version: version), body: d))
    }
    /// The whole file or an error; never a part of it.
    public static func decode(_ data: Data) throws(Trouble) -> Document {
        if data.isEmpty { throw .damaged("the file is empty.") }
        guard data.count <= Limits.file else { throw .large }
        guard let head = try? JSONDecoder().decode(Head.self, from: data) else { throw .damaged("it is not complete, or something else was written into it.") }
        guard head.format == name else { throw .notClients }
        guard let v = head.version, v >= 1 else { throw .damaged("it does not say its version.") }
        guard v <= version else { throw .newer(v) }
        let d: Document
        do { d = try JSONDecoder().decode(Document.self, from: data) } catch let e as DecodingError { throw .damaged(words(e)) } catch { throw .damaged("it cannot be read.") }
        try check(d)
        return d
    }
    /// Also before every saving: what is written can be read again.
    public static func check(_ d: Document) throws(Trouble) { do { try Check.document(d) } catch { throw .damaged(error.text) } }

    private static func words(_ e: DecodingError) -> String {
        let path: [any CodingKey], what: String
        switch e {
        case .keyNotFound(let k, let c): (path, what) = (c.codingPath, "“\(k.stringValue)” is missing")
        case .typeMismatch(_, let c), .valueNotFound(_, let c): (path, what) = (c.codingPath, "something of the wrong kind is written")
        case .dataCorrupted(let c): (path, what) = (c.codingPath, "something cannot be read")
        @unknown default: (path, what) = ([], "something cannot be read")
        }
        let place = path.map { $0.intValue.map { "number \($0 + 1)" } ?? $0.stringValue }.joined(separator: ", ")
        return what + (place.isEmpty ? "." : " at \(place).")
    }
}

