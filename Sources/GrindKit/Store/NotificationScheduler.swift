import Foundation
import OSLog
import UserNotifications

/// Bridges `NotificationPlanner` to `UNUserNotificationCenter` (§9). Opens the
/// relevant URL when an action is tapped; coalesces to ≤3/day by only ever
/// scheduling the two daily nudges plus at most one event notification.
public struct NotificationScheduler: Sendable {
    public static let openActionID = "GRIND_OPEN"
    public static let categoryID = "GRIND_ALERT"

    private static let log = Logger(subsystem: "com.grind", category: "notify")
    private let planner: NotificationPlanner

    public init(planner: NotificationPlanner = NotificationPlanner()) {
        self.planner = planner
    }

    /// Request authorization once, during onboarding (§9 — never from the widget).
    public func requestAuthorization() async -> Bool {
        registerCategory()
        do {
            return try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound])
        } catch {
            Self.log.error("auth request failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    private func registerCategory() {
        let open = UNNotificationAction(
            identifier: Self.openActionID, title: "Open", options: [.foreground]
        )
        let category = UNNotificationCategory(
            identifier: Self.categoryID, actions: [open],
            intentIdentifiers: [], options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// Reconcile the scheduled daily notifications against current state.
    public func syncDaily(
        solvedDaily: Bool, currentStreak: Int, atRiskOfLosing: Int, dailyURL: URL?
    ) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["daily-nudge", "final-call"])

        let plan = planner.dailyPlan(
            solvedDaily: solvedDaily, currentStreak: currentStreak,
            atRiskOfLosing: atRiskOfLosing, dailyURL: dailyURL
        )
        for item in plan {
            var components = DateComponents()
            components.hour = item.hour
            components.minute = item.minute
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            await add(item, trigger: trigger)
        }
    }

    /// Fire a one-shot "rating changed" alert (§9).
    public func notifyRatingChange(delta: Int, newRating: Int) async {
        guard delta != 0 else { return }
        let sign = delta > 0 ? "+" : ""
        let item = PlannedNotification(
            id: "rating-updated",
            title: "Contest rating updated",
            body: "\(sign)\(delta) → \(newRating).",
            hour: 0, minute: 0, url: URL(string: "https://leetcode.com/contest/")
        )
        await add(item, trigger: nil)
    }

    /// Schedule a "contest starting soon" alert 30 minutes before start (§9).
    public func scheduleContestReminder(title: String, startsAt: Date, url: URL?) async {
        let fireAt = startsAt.addingTimeInterval(-30 * 60)
        guard fireAt > .now else { return }
        let components = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute], from: fireAt
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let item = PlannedNotification(
            id: "contest-\(title)", title: "\(title) starts in 30 min",
            body: "Get ready.", hour: 0, minute: 0, url: url
        )
        await add(item, trigger: trigger)
    }

    private func add(_ item: PlannedNotification, trigger: UNNotificationTrigger?) async {
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = item.body
        content.sound = .default
        content.categoryIdentifier = Self.categoryID
        if let url = item.url { content.userInfo = ["url": url.absoluteString] }

        let request = UNNotificationRequest(
            identifier: item.id, content: content, trigger: trigger
        )
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            Self.log.error("schedule \(item.id, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        }
    }
}
