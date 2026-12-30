import ClientsCore
import Foundation
import UserNotifications

@MainActor protocol NoticeBoard: AnyObject {
    func permission() async -> ClientsModel.Permission
    func ask() async
    /// These and no others wait for their day.
    func plan(_ all: [Notice], _ zone: TimeZone) async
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
    private func soon() {
        waiting?.cancel()
        waiting = Task { [weak self] in
            guard let self, (try? await Task.sleep(for: delay)) != nil else { return }
            look()
        }
    }
    func look() {
        let before = line
        line = Task { [weak self] in
            await before?.value
            guard let self, model.isReady else { return }
            let isOn = model.document.settings.notices, p = await board.permission()
            model.permission = p
            // At most 50: macOS holds 64 of an app
            let all = isOn && p == .allowed ? model.book.notices(model.now) : []
            await board.plan(all, model.world.zone())
        }
    }
    /// Only from the switch and its button. The question of macOS may stand on the screen for hours; nothing waits for it.
    func ask() { Task { await board.ask(); look() } }
    func settle() async { waiting?.cancel(); look(); await line?.value }
}

/// For tests, the example and an app with its own data: it only remembers.
@MainActor final class PretendBoard: NoticeBoard {
    var allowed = ClientsModel.Permission.notAsked, asked = 0, planned: [Notice] = []
    func permission() async -> ClientsModel.Permission { allowed }
    func ask() async { asked += 1; if allowed == .notAsked { allowed = .allowed } }
    func plan(_ all: [Notice], _ zone: TimeZone) async { planned = all }
}
@MainActor final class SystemBoard: NSObject, NoticeBoard, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    override init() { super.init(); center.delegate = self }
    func permission() async -> ClientsModel.Permission { switch await center.notificationSettings().authorizationStatus { case .notDetermined: .notAsked; case .denied: .denied; default: .allowed } }
    func ask() async { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
    func plan(_ all: [Notice], _ zone: TimeZone) async {
        let ids = Set(all.map(\.id)), old: [String] = await withCheckedContinuation { c in center.getPendingNotificationRequests { @Sendable in c.resume(returning: $0.map(\.identifier)) } }
        center.removePendingNotificationRequests(withIdentifiers: old.filter { !ids.contains($0) })
        for n in all {
            let c = UNMutableNotificationContent()
            (c.title, c.body, c.sound) = (n.title, n.text, .default)
            try? await center.add(UNNotificationRequest(identifier: n.id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: Self.moment(n), repeats: false)))
        }
    }
    /// 9 in the morning by the clock on the wall, wherever the Mac is: no calendar in it, because that would bring the zone of today.
    nonisolated static func moment(_ n: Notice) -> DateComponents { DateComponents(year: n.day.year, month: n.day.month, day: n.day.day, hour: 9, minute: 0) }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) { done([.banner, .list, .sound]) }
}
