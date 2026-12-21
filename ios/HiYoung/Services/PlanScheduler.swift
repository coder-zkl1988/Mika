import Foundation
import UserNotifications

@MainActor
final class PlanScheduler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PlanScheduler()

    var onTriggerPlan: ((String, String) -> Void)?
    var onReview: ((String) -> Void)?
    private var installed = false
    private var owner: String?
    private(set) var refresh: Task<Void, Never>?

    func installDelegate() {
        guard !installed else { return }
        installed = true
        UNUserNotificationCenter.current().delegate = self
    }

    func requestPermissionIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    func sync(plans: [PlanItem], owner: String, report: @escaping @MainActor (String?) -> Void) {
        self.owner = owner
        let previous = refresh
        previous?.cancel()
        report(nil)
        refresh = Task {
            // Let an already submitted add() finish before enumerating and removing old requests.
            await previous?.value
            guard !Task.isCancelled else { return }
            do {
                try await replace(plans: plans, owner: owner)
            } catch {
                guard !Task.isCancelled else { return }
                report(L10n.text("提醒未设置成功，请检查系统通知权限。计划仍可手动运行。",
                                 "提醒未設定成功，請檢查系統通知權限。計畫仍可手動執行。",
                                 "Reminders could not be scheduled. Check notification permissions. You can still run plans manually."))
            }
        }
    }

    private func replace(plans: [PlanItem], owner: String) async throws {
        let center = UNUserNotificationCenter.current()
        let prefix = "wandot.plan."
        let pending = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        try Task.checkCancellation()
        let enabled = plans.filter(\.enabled)
        let activeIDs = Set(enabled.map { prefix + owner + "." + $0.id })
        let obsolete = delivered.map(\.request.identifier).filter { $0.hasPrefix(prefix) && !activeIDs.contains($0) }
        center.removeDeliveredNotifications(withIdentifiers: obsolete)
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
        guard !enabled.isEmpty else { return }
        guard await requestPermissionIfNeeded() else { throw HiError.refused }

        for plan in enabled {
            try Task.checkCancellation()
            let content = UNMutableNotificationContent()
            content.title = plan.title
            content.body = String(plan.prompt.prefix(120))
            content.sound = .default
            content.userInfo = ["planID": plan.id, "owner": owner]

            let trigger: UNCalendarNotificationTrigger
            switch plan.schedule {
            case .once:
                guard plan.onceDate > Date() else { continue }
                let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: plan.onceDate)
                trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            case .daily:
                var comps = DateComponents()
                comps.hour = plan.hour
                comps.minute = plan.minute
                trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
            case .weekly:
                var comps = DateComponents()
                comps.weekday = plan.weekday
                comps.hour = plan.hour
                comps.minute = plan.minute
                trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
            }
            let req = UNNotificationRequest(identifier: prefix + owner + "." + plan.id, content: content, trigger: trigger)
            try await center.add(req)
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        guard let target = notification.request.content.userInfo["owner"] as? String,
              await owner == target else { return [] }
        return [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let target = info["owner"] as? String else { return }
        if let thread = info["reviewThread"] as? String {
            await MainActor.run {
                guard self.owner == target else { return }
                self.onReview?(thread)
            }
        } else if let id = info["planID"] as? String {
            await MainActor.run { self.onTriggerPlan?(id, target) }
        }
    }
}
