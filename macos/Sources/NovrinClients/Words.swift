import ClientsCore
import Foundation

/// How things are said in the window.
extension ClientsModel {
    /// Near days in words, for narrow places.
    func near(_ d: Day) -> String {
        let n = d.number - today.number
        switch n {
        case 0: return "today"
        case 1: return "tomorrow"
        case -1: return "yesterday"
        case 2...60: return "in \(n) days"
        case -60 ... -2: return "\(-n) days ago"
        default: return "\(Style.months[d.month - 1].prefix(3)) \(d.year)"
        }
    }
    func late(_ d: Day) -> String { let n = today.number - d.number; return n == 1 ? "1 day late" : "\(n) days late" }
    func weekday(_ d: Day) -> String { ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"][((d.number + 3) % 7 + 7) % 7] }
    func when(_ s: Stamp) -> String { day(s.day) + (s.minute.map { ", \(Stamp.clock($0))" } ?? "") }
    func words(_ y: Yearly) -> String {
        if let n = y.year, let d = Day(n, y.month, y.day) { return day(d) }
        return style.days == .monthFirst ? "\(Style.months[y.month - 1]) \(y.day)" : "\(y.day) \(Style.months[y.month - 1])"
    }
    func size(_ n: Int) -> String { n < 1_000 ? "\(n) bytes" : n < 1_000_000 ? "\(n / 1_000) KB" : "\(style.numbers.write(Money(n / 100_000, places: 1))) MB" }
    /// Both sorts of money that are chosen first, and those that are used already.
    var currencies: [(String, String)] { (Set(Currency.common + [document.settings.currency]).union(document.deals.map(\.currency))).sorted().map { ($0, $0) } }
    static let quiets = [0, 14, 30, 60, 90, 120, 180, 365]
    static func quiet(_ n: Int) -> String { n == 0 ? "Never" : n == 365 ? "After a year" : "After \(n) days" }

    // MARK: From the menu and its keys

    /// The customer that is seen, if one is.
    private var seen: ID { section == .customers ? contact?.id ?? 0 : 0 }
    func writeDown(_ id: ID? = nil) { guard !document.isEmpty else { say("Add a customer first."); return }; sheet = .entry(Entry(contact: id ?? seen, .call, at: now, "")) }
    func plan(_ id: ID? = nil) { guard !document.isEmpty else { say("Add a customer first."); return }; sheet = .followUp(FollowUp(contact: id ?? seen, "", day: today.adding(days: 7))) }
    func offer(_ id: ID? = nil) {
        guard !document.isEmpty else { say("Add a customer first."); return }
        sheet = .deal(Deal(contact: id ?? seen, "", step: document.steps.first { $0.kind == .open }?.id ?? 0, currency: document.settings.currency, since: today))
    }
}
func some(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n) \(n == 1 ? one : many ?? one + "s")" }
extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
