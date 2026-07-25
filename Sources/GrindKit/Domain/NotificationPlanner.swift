import Foundation

/// A notification the app intends to schedule. Pure data so the decision logic
/// (§9) is testable without touching `UNUserNotificationCenter`.
public struct PlannedNotification: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let body: String
    public let hour: Int
    public let minute: Int
    public let url: URL?

    public init(id: String, title: String, body: String, hour: Int, minute: Int, url: URL?) {
        self.id = id
        self.title = title
        self.body = body
        self.hour = hour
        self.minute = minute
        self.url = url
    }
}

/// Decides which daily notifications to schedule from the current state.
/// Event notifications (contest-starting, rating-updated) are handled directly
/// by the scheduler since they're one-shot.
public struct NotificationPlanner: Sendable {
    public var nudgeHour: Int
    public var nudgeMinute: Int
    public var finalCallHour: Int
    public var finalCallMinute: Int
    public var finalCallMinStreak: Int

    public init(
        nudgeHour: Int = 20, nudgeMinute: Int = 0,
        finalCallHour: Int = 22, finalCallMinute: Int = 30,
        finalCallMinStreak: Int = 7
    ) {
        self.nudgeHour = nudgeHour
        self.nudgeMinute = nudgeMinute
        self.finalCallHour = finalCallHour
        self.finalCallMinute = finalCallMinute
        self.finalCallMinStreak = finalCallMinStreak
    }

    /// Daily nudges to schedule. Empty once the daily is solved. Never more than
    /// two, so with contest/rating events we stay under the 3/day cap (§9).
    public func dailyPlan(
        solvedDaily: Bool,
        currentStreak: Int,
        atRiskOfLosing: Int,
        dailyURL: URL?
    ) -> [PlannedNotification] {
        guard !solvedDaily else { return [] }

        var plan: [PlannedNotification] = [
            PlannedNotification(
                id: "daily-nudge",
                title: "Today's LeetCode isn't done",
                body: atRiskOfLosing > 0
                    ? "You're about to drop a \(atRiskOfLosing)-day streak. Solve today's daily."
                    : "Keep the habit going — solve today's daily.",
                hour: nudgeHour, minute: nudgeMinute, url: dailyURL
            ),
        ]

        // Final call only defends a streak worth defending.
        if currentStreak >= finalCallMinStreak {
            plan.append(PlannedNotification(
                id: "final-call",
                title: "Last chance tonight",
                body: "Your \(currentStreak)-day streak ends at midnight. Don't lose it.",
                hour: finalCallHour, minute: finalCallMinute, url: dailyURL
            ))
        }
        return plan
    }
}
