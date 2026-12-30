import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Files and pictures of customers, made ready before they are kept.
public enum Attachments {
    /// 64 letters of the checksum.
    public static func isName(_ s: String) -> Bool { s.utf8.count == 64 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }
    public static func name(_ d: Data) -> String { SHA256.hash(data: d).map { let s = String($0, radix: 16); return s.count == 1 ? "0" + s : s }.joined() }
    public static func read(_ u: URL, most: Int) throws -> Data {
        let v = try u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard v.isRegularFile == true else { throw Refusal("This is not a single file.") }
        guard (v.fileSize ?? 0) <= most else { throw Refusal("It is larger than \(most / 1_048_576) MB.") }
        return try Data(contentsOf: u)
    }
    /// The file as it is.
    public static func file(_ u: URL) throws -> (Attachment, Data) {
        let d = try read(u, most: Limits.sheet)
        guard !d.isEmpty else { throw Refusal("This file is empty.") }
        let ending = Words.clean(u.pathExtension, most: 20), name = Words.clean(u.deletingPathExtension().lastPathComponent, most: 150)
        return (Attachment(name: (name.isEmpty ? "File" : name) + (ending.isEmpty ? "" : "." + ending), file: Self.name(d), bytes: d.count), d)
    }
    /// Smaller, and written anew: nothing stays of where and with what it was taken.
    public static func picture(_ u: URL) throws -> (Attachment, Data) { var p = Int.max; return try picture(read(u, most: Limits.picture), name: Words.clean(u.deletingPathExtension().lastPathComponent, most: 150), points: &p) }
    /// `points` is what may still be drawn.
    public static func picture(_ d: Data, name: String, points: inout Int) throws -> (Attachment, Data) {
        guard let s = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(s) > 0,
              let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { throw Refusal("This is not a picture that the Mac can open.") }
        // A small file can hold a picture that fills the memory
        guard w <= 30_000, h <= 30_000, w * h <= 150_000_000, w * h <= points else { throw Refusal("This picture is too large.") }
        points -= w * h
        guard let small = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 600, kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { throw Refusal("This picture cannot be opened.") }
        // On white: a JPEG has no clear parts
        guard let c = CGContext(data: nil, width: small.width, height: small.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Refusal("This picture cannot be opened.") }
        let r = CGRect(x: 0, y: 0, width: small.width, height: small.height)
        c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(r); c.draw(small, in: r)
        let out = NSMutableData()
        guard let i = c.makeImage(), let to = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { throw Refusal("This picture cannot be written.") }
        CGImageDestinationAddImage(to, i, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(to) else { throw Refusal("This picture cannot be written.") }
        return (Attachment(name: (name.isEmpty ? "Picture" : name) + ".jpg", file: self.name(out as Data), bytes: out.length), out as Data)
    }

    /// To look at in the app, not larger than a screen.
    public static func look(_ d: Data) throws -> CGImage {
        guard let s = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { throw Refusal("This is not a picture that the Mac can open.") }
        guard w <= 30_000, h <= 30_000, w * h <= 150_000_000 else { throw Refusal("This picture is too large to be shown here. Save it and open it in another program.") }
        guard let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2_400] as CFDictionary) else { throw Refusal("This picture cannot be opened.") }
        return i
    }
    /// The first 300,000 letters.
    public static func text(_ d: Data) throws -> String {
        let t = try Letters.read(d.count > 2_000_000 ? Data(d.prefix(2_000_000)) : d).text
        return t.utf8.count > 300_000 ? String(t.prefix(300_000)) + "\n\n…" : t
    }

    public enum Way: Equatable, Sendable { case pdf, picture, text, elsewhere, onlySave }
    /// How a file is opened. Nothing that runs is opened.
    public static func way(_ a: Attachment) -> Way {
        let e = (fileName(a.name, 150) as NSString).pathExtension.lowercased()
        guard !e.isEmpty, let t = UTType(filenameExtension: e) else { return .onlySave }
        let runs: [UTType] = [.executable, .script, .application, .applicationBundle, .bundle, .framework, .diskImage, .systemPreferencesPane, .internetLocation, .urlBookmarkData, .aliasFile, .symbolicLink, .archive]
        if runs.contains(where: { t.conforms(to: $0) }) || ["command", "tool", "terminal", "workflow", "action", "pkg", "mpkg", "mobileconfig", "webloc", "inetloc", "fileloc", "ftploc", "scpt", "scptd", "applescript", "jar", "exe", "msi", "bat", "cmd", "js", "html", "htm", "xhtml", "svg", "shtml", "webarchive", "dylib", "kext", "plugin", "prefpane", "saver", "qlgenerator", "service", "shortcut", "itermcommand", "savedsearch", "url", "desktop", "vncloc", "afploc", "provisionprofile", "mobileprovision", "sketchplugin", "xcodeproj", "xcworkspace", "playground", "class", "py", "pyw", "rb", "pl", "php", "ps1", "vbs", "wsf", "lnk", "reg", "crx", "safariextz"].contains(e) { return .onlySave }
        if t.conforms(to: .pdf) { return .pdf }
        if t.conforms(to: .image) { return .picture }
        if t.conforms(to: .plainText) { return .text }
        return t.isDynamic ? .onlySave : .elsewhere
    }
    /// A name that is safe as the name of a file. A long one is shortened in front of its ending: the ending says what it is.
    public static func fileName(_ s: String, _ most: Int = 80) -> String {
        func safe(_ x: String) -> String { x.map { "/:\\".contains($0) ? "-" : String($0) }.joined() }
        let whole = Words.clean(s, most: 1_000), e = (whole as NSString).pathExtension, isEnding = !e.isEmpty && e.count <= 20 && !e.contains(" ")
        let ending = isEnding ? "." + safe(e) : ""
        var t = safe(Words.clean(isEnding ? String(whole.dropLast(e.count + 1)) : whole, most: max(1, most - ending.count)))
        while t.first == "." { t.removeFirst() }
        while t.utf8.count + ending.utf8.count > 200, !t.isEmpty { t.removeLast() }
        return (t.isEmpty ? "Unnamed" : t) + ending
    }
}
