import Foundation
import UserNotifications

@MainActor
final class PlanScheduler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PlanScheduler()

    var onTriggerPlan: ((String) -> Void)?
    var onReview: ((String) -> Void)?
    private var installed = false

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

    func sync(plans: [PlanItem]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let prefix = "wandot.plan."
        let existingIDs = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
        if !existingIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: existingIDs)
        }
        let enabled = plans.filter(\.enabled)
        guard !enabled.isEmpty else { return }
        let granted = await requestPermissionIfNeeded()
        guard granted else { return }

        for plan in enabled {
            let content = UNMutableNotificationContent()
            content.title = plan.title
            content.body = String(plan.prompt.prefix(120))
            content.sound = .default
            content.userInfo = ["planID": plan.id]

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
            let req = UNNotificationRequest(identifier: prefix + plan.id, content: content, trigger: trigger)
            try? await center.add(req)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let planID = response.notification.request.content.userInfo["planID"] as? String
        if let thread = response.notification.request.content.userInfo["reviewThread"] as? String {
            Task { @MainActor in PlanScheduler.shared.onReview?(thread) }
        } else if let planID {
            Task { @MainActor in
                PlanScheduler.shared.onTriggerPlan?(planID)
            }
        }
        completionHandler()
    }
}
