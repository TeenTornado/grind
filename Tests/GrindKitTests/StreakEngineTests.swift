import Foundation
import Testing
@testable import GrindKit

/// §8.1 — pure streak logic. All fixtures are built in UTC day-ordinals to
/// match LeetCode's `submissionCalendar` keying.
struct StreakEngineTests {
    private let engine = StreakEngine()
    private let day = 86_400

    /// Helper: build a submission map from UTC day-ordinals (days since epoch).
    private func map(days: [Int], count: Int = 1) -> [Int: Int] {
        Dictionary(uniqueKeysWithValues: days.map { ($0 * day, count) })
    }

    /// A `now` that sits `hoursIntoDay` past UTC midnight of `dayOrdinal`.
    private func now(dayOrdinal: Int, hoursIntoDay: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(dayOrdinal * day + hoursIntoDay * 3600))
    }

    @Test func countsCurrentStreakEndingToday() {
        let state = engine.state(from: map(days: [100, 101, 102, 103]),
                                 now: now(dayOrdinal: 103, hoursIntoDay: 10))
        #expect(state.solvedToday)
        #expect(state.current == 4)
        #expect(state.urgency == .safe)
        #expect(state.atRiskOfLosing == 0)
    }

    @Test func streakAliveThroughYesterdayWhenTodayNotDone() {
        // Solved 100–102, today is 103 and not yet done.
        let state = engine.state(from: map(days: [100, 101, 102]),
                                 now: now(dayOrdinal: 103, hoursIntoDay: 12))
        #expect(!state.solvedToday)
        #expect(state.current == 3)          // still counts through yesterday
        #expect(state.atRiskOfLosing == 3)   // miss today → lose all three
    }

    @Test func brokenStreakResetsToZero() {
        // Gap: last active day was two days ago.
        let state = engine.state(from: map(days: [100, 101]),
                                 now: now(dayOrdinal: 104, hoursIntoDay: 5))
        #expect(state.current == 0)
        #expect(state.atRiskOfLosing == 0)
    }

    @Test func longestSpansHistoricalRun() {
        // Old run of 5, current run of 2.
        let state = engine.state(from: map(days: [10, 11, 12, 13, 14, 200, 201]),
                                 now: now(dayOrdinal: 201, hoursIntoDay: 8))
        #expect(state.current == 2)
        #expect(state.longest == 5)
    }

    @Test func urgencyEscalatesAsUtcMidnightApproaches() {
        let notDone = map(days: [99])   // yesterday only
        // 12h into the day → plenty of time.
        #expect(engine.state(from: notDone, now: now(dayOrdinal: 100, hoursIntoDay: 12)).urgency == .pending)
        // 19h in → 5h left → urgent.
        #expect(engine.state(from: notDone, now: now(dayOrdinal: 100, hoursIntoDay: 19)).urgency == .urgent)
        // 23h in → 1h left → critical.
        #expect(engine.state(from: notDone, now: now(dayOrdinal: 100, hoursIntoDay: 23)).urgency == .critical)
    }

    @Test func emptyAccountIsZeroedAndNeverCrashes() {
        let state = engine.state(from: [:], now: now(dayOrdinal: 100, hoursIntoDay: 3))
        #expect(state.current == 0)
        #expect(state.longest == 0)
        #expect(!state.solvedToday)
    }

    @Test func matchesRealProfileFixture() throws {
        // Sanity against the recorded calendar: streak logic runs on real data.
        let cal = try Fixture.decode("userCalendar", as: UserCalendarData.self)
        let map = try #require(cal.matchedUser?.userCalendar).submissionMap()
        let state = engine.state(from: map)
        #expect(state.longest >= 1)
        #expect(state.current >= 0)
    }

    /// Discovery from live data: LeetCode's per-year `userCalendar.streak` field
    /// is the **longest consecutive run within that year**, not the current
    /// streak (its name is misleading). Our `longestRun` must reproduce it — so
    /// the app can trust its own math and still agree with leetcode.com's number.
    @Test func longestRunMatchesLeetCodePerYearStreakField() throws {
        let calendar = try #require(
            try Fixture.decode("userCalendar", as: UserCalendarData.self).matchedUser?.userCalendar
        )
        let ordinals = Set(try calendar.submissionMap().keys.map { $0 / 86_400 })
        // The 2025 fixture reports streak = 174.
        #expect(calendar.streak == 174)
        #expect(StreakEngine.longestRun(in: ordinals) == calendar.streak)
    }
}
