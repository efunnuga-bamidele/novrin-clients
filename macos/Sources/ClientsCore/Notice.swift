import Foundation

/// What macOS shows on the morning of a day. Only a number, never a name: it can appear on a locked screen.
public struct Notice: Equatable, Sendable {
    public var day: Day, count: Int
    public var id: String { "due " + day.text }
    public var title: String { "Follow-ups" }
    public var text: String { count == 1 ? "1 follow-up is due today." : "\(count) follow-ups are due today." }
}
extension Book {
    /// One for each of the next 50 days with something to do. Today only before 9 in the morning.
    public func notices(_ now: Stamp) -> [Notice] {
        var n: [Day: Int] = [:]
        for f in open where f.day > now.day || f.day == now.day && (now.minute ?? 0) < 540 { n[f.day, default: 0] += 1 }
        return n.sorted { $0.key < $1.key }.prefix(50).map { Notice(day: $0.key, count: $0.value) }
    }
}
