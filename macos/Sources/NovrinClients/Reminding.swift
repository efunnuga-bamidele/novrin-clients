import ClientsCore
import Foundation
import UserNotifications

@MainActor protocol NoticeBoard: AnyObject {
    func permission() async -> ClientsModel.Permission
    func ask() async
    /// These and no others wait for their day.
    /// Gives back how many macOS did not take.
    func plan(_ all: [Notice], _ zone: TimeZone) async -> Int
}

/// Hands reminders to macOS, only while the user wants it. In the app they are always shown.
@MainActor final class Reminding {
    private let model: ClientsModel, board: any NoticeBoard
    private var line: Task<Void, Never>?, waiting: Task<Void, Never>?
    var delay = Duration.seconds(1)
    init(_ m: ClientsModel, _ b: any NoticeBoard) {
        (model, board) = (m, b)
        m.changed = { [weak self] in self?.soon() }
        soon()
    }
    private var running = 0
    var isAtWork: Bool { isDue || running > 0 }
    private func soon() {
        isDue = true
        waiting?.cancel()
        waiting = Task { [weak self] in
            guard let self, (try? await Task.sleep(for: delay)) != nil else { return }
            look()
        }
    }
    func look() {
        isDue = false
        running += 1
        let before = line
        line = Task { [weak self] in
            await before?.value
            defer { self?.running -= 1 }
            guard let self, model.isReady else { return }
            let isOn = model.document.settings.notices, p = await board.permission()
            model.permission = p
            // At most 50: macOS holds 64 of an app
            let all = isOn && p == .allowed ? model.book.notices(model.now) : []
            let n = await board.plan(all, model.world.zone()), said = "macOS did not take the notices for your follow-ups, so they may not come. The Today page shows everything."
            if n > 0, !model.messages.contains(said) { model.messages.append(said) }
        }
    }
    /// Something changed and is not planned yet.
    private(set) var isDue = false
    /// Only from the switch and its button. The question of macOS may stand on the screen for hours; nothing waits for it.
    func ask() { Task { await board.ask(); look() } }
    func settle() async { waiting?.cancel(); look(); await line?.value }
}

/// For tests, the example and an app with its own data: it only remembers.
@MainActor final class PretendBoard: NoticeBoard {
    var allowed = ClientsModel.Permission.notAsked, asked = 0, planned: [Notice] = []
    func permission() async -> ClientsModel.Permission { allowed }
    func ask() async { asked += 1; if allowed == .notAsked { allowed = .allowed } }
    func plan(_ all: [Notice], _ zone: TimeZone) async -> Int { planned = all; return 0 }
}
@MainActor final class SystemBoard: NSObject, NoticeBoard, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    override init() { super.init(); center.delegate = self }
    func permission() async -> ClientsModel.Permission { switch await center.notificationSettings().authorizationStatus { case .notDetermined: .notAsked; case .denied: .denied; default: .allowed } }
    func ask() async { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
    func plan(_ all: [Notice], _ zone: TimeZone) async -> Int {
        var bad = 0
        let ids = Set(all.map(\.id)), old: [String] = await withCheckedContinuation { c in center.getPendingNotificationRequests { @Sendable in c.resume(returning: $0.map(\.identifier)) } }
        center.removePendingNotificationRequests(withIdentifiers: old.filter { !ids.contains($0) })
        for n in all {
            let c = UNMutableNotificationContent()
            (c.title, c.body, c.sound) = (n.title, n.text, .default)
            do { try await center.add(UNNotificationRequest(identifier: n.id, content: c, trigger: Self.trigger(n))) } catch { bad += 1 }
        }
        return bad
    }
    /// 9 in the morning by the clock on the wall, wherever the Mac is then. macOS reads the numbers in the calendar of the user, which may be Buddhist or Persian; a calendar inside would hold on to the zone of today.
    nonisolated static func moment(_ n: Notice, _ calendar: Calendar = .current) -> DateComponents {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = calendar.timeZone
        let plain = DateComponents(year: n.day.year, month: n.day.month, day: n.day.day, hour: 9, minute: 0)
        guard calendar.identifier != .gregorian, let at = g.date(from: plain) else { return plain }
        var c = calendar.dateComponents([.era, .year, .month, .day], from: at)
        (c.hour, c.minute, c.calendar, c.timeZone) = (9, 0, nil, nil)
        return c
    }
    nonisolated static func trigger(_ n: Notice) -> UNCalendarNotificationTrigger {
        let t = UNCalendarNotificationTrigger(dateMatching: moment(n), repeats: false), g = Calendar(identifier: .gregorian)
        var fixed = DateComponents(year: n.day.year, month: n.day.month, day: n.day.day, hour: 9, minute: 0)
        fixed.calendar = g
        // Should a calendar be read in another way: better tied to the zone of today than on a wrong day
        if let at = t.nextTriggerDate(), at == g.date(from: fixed) { return t }
        return UNCalendarNotificationTrigger(dateMatching: fixed, repeats: false)
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) { done([.banner, .list, .sound]) }
}
