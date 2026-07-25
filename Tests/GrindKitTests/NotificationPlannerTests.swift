import Foundation
import Testing
@testable import GrindKit

/// §9 — the daily-notification decision logic. Pure, so it's tested without
/// touching `UNUserNotificationCenter`.
struct NotificationPlannerTests {
    private let planner = NotificationPlanner()
    private let url = URL(string: "https://leetcode.com/problems/x/")

    @Test func nothingWhenDailySolved() {
        let plan = planner.dailyPlan(
            solvedDaily: true, currentStreak: 47, atRiskOfLosing: 47, dailyURL: url
        )
        #expect(plan.isEmpty)
    }

    @Test func nudgeAndFinalCallForAStreakWorthDefending() {
        let plan = planner.dailyPlan(
            solvedDaily: false, currentStreak: 47, atRiskOfLosing: 47, dailyURL: url
        )
        #expect(plan.map(\.id) == ["daily-nudge", "final-call"])
        // Copy names the stakes (§8.1: beats "reminder").
        #expect(plan[0].body.contains("47-day streak"))
        #expect(plan[0].hour == 20)
        #expect(plan[1].hour == 22 && plan[1].minute == 30)
    }

    @Test func noFinalCallForShortStreak() {
        let plan = planner.dailyPlan(
            solvedDaily: false, currentStreak: 3, atRiskOfLosing: 3, dailyURL: url
        )
        #expect(plan.map(\.id) == ["daily-nudge"])
    }

    @Test func genericCopyWhenNothingAtRisk() {
        let plan = planner.dailyPlan(
            solvedDaily: false, currentStreak: 0, atRiskOfLosing: 0, dailyURL: url
        )
        #expect(plan.count == 1)
        #expect(!plan[0].body.contains("streak"))
    }

    @Test func staysUnderThreePerDay() {
        // Two daily nudges + at most one event ⇒ ≤ 3/day (§9 coalescing).
        let plan = planner.dailyPlan(
            solvedDaily: false, currentStreak: 100, atRiskOfLosing: 100, dailyURL: url
        )
        #expect(plan.count <= 2)
    }
}
