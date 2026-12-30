import Foundation
import Testing
@testable import ClientsCore

let today = Sample.today
func day(_ s: String) -> Day { Day(text: s)! }
func editor() -> Editor { Editor(fresh: Style(), currency: "EUR") }
func person(_ first: String, _ last: String = "", mail: String? = nil, phone: String? = nil) -> Contact {
    var c = Contact(.person, first: first, last: last, since: today)
    if let mail { c.emails = [Reach("", mail)] }
    if let phone { c.phones = [Reach("", phone)] }
    return c
}
func firm(_ name: String) -> Contact { Contact(.company, name: name, since: today) }
/// An own folder that goes away again.
final class Place {
    let url: URL
    init() { url = FileManager.default.temporaryDirectory.appendingPathComponent("novrin-clients-tests-\(UUID().uuidString)"); try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
    /// Every byte in the folder, also of hidden files and names.
    func holds(_ s: String) -> [String] {
        let w = Data(s.utf8)
        return (FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []).filter { u in u.lastPathComponent.contains(s) || ((try? Data(contentsOf: u))?.range(of: w) != nil) }.map(\.lastPathComponent)
    }
}
func refusal(_ body: () throws -> Void) -> String { do { try body(); return "" } catch { return error.localizedDescription } }
typealias Attachment = ClientsCore.Attachment
