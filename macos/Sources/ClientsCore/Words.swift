import Foundation

public enum Words {
    /// For comparing: capitals, no accents, single spaces.
    public static func fold(_ s: String) -> String {
        var isPlain = true
        for b in s.utf8 where b >= 128 { isPlain = false; break }
        var out: [UInt8] = []
        out.reserveCapacity(s.utf8.count)
        var wantsSpace = false
        func add(_ b: UInt8) {
            if b == 32 || (9...13).contains(b) { wantsSpace = !out.isEmpty; return }
            if wantsSpace { out.append(32); wantsSpace = false }
            out.append((97...122).contains(b) ? b - 32 : b)
        }
        if isPlain { for b in s.utf8 { add(b) } } else {
            let t = s.replacingOccurrences(of: "ß", with: "ss").folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).uppercased()
            for u in t.unicodeScalars { if u.properties.isWhitespace { add(32) } else { for b in String(u).utf8 { add(b) } } }
        }
        return String(decoding: out, as: UTF8.self)
    }
    /// A text from a file, safe to show: no control signs, none that turn the direction of writing, single spaces, not longer than `most` letters.
    public static func clean(_ s: String, most: Int = Limits.text) -> String {
        var out = "", n = 0, wantsSpace = false
        for c in s {
            if c.unicodeScalars.allSatisfy({ $0.properties.isWhitespace || $0.properties.generalCategory == .control }) { wantsSpace = !out.isEmpty; continue }
            let kept = c.unicodeScalars.filter { u in
                switch u.properties.generalCategory { case .control, .privateUse, .surrogate, .unassigned, .lineSeparator, .paragraphSeparator: false
                case .format: u.value == 0x200D || u.value == 0x200C
                default: true }
            }
            // A letter with hundreds of accents would cover the lines around it
            guard !kept.isEmpty else { continue }
            if wantsSpace { out.append(" "); n += 1; wantsSpace = false }
            let more = kept.prefix(12)
            // The same limit in bytes as when the document is checked
            guard out.utf8.count + more.reduce(0, { $0 + String($1).utf8.count }) <= most * 4 else { break }
            out.unicodeScalars.append(contentsOf: more)
            n += 1
            if n >= most { break }
        }
        return out
    }
    /// The same for a text with lines.
    public static func lines(_ s: String, most: Int = Limits.note) -> String {
        var out = "", left = most, room = most * 4, blank = 0
        s.enumerateSubstrings(in: s.startIndex..., options: .byLines) { l, _, _, stop in
            let x = clean(l ?? "", most: max(1, left))
            if x.isEmpty { blank += 1; return }
            let gap = out.isEmpty ? "" : String(repeating: "\n", count: min(blank, 1) + 1)
            guard left > gap.count, room > gap.count + x.utf8.count else { stop = true; return }
            out += gap + x
            blank = 0
            left -= gap.count + x.count; room -= gap.count + x.utf8.count
            if left <= 0 { stop = true }
        }
        return out
    }
    public static func fits(_ s: String, _ most: Int) -> Bool { s.utf8.count <= most * 4 && (s.utf8.count <= most || s.count <= most) }
    /// Short text, for one line of a list.
    public static func short(_ s: String, _ most: Int = 160) -> String { let c = clean(String(s.prefix(most * 2)), most: most); return c.count >= most ? c + "…" : c }
}
