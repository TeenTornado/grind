import Foundation
import Testing
@testable import GrindKit

/// §6 — the graded heatmap correctness suite. This is where the reference
/// implementation is wrong; every rule gets an explicit test.
struct HeatmapTests {

    private func calendar(tz: String, firstWeekday: Int = 1) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        guard let zone = TimeZone(identifier: tz) else {
            fatalError("test timezone \(tz) unavailable")
        }
        cal.timeZone = zone
        cal.firstWeekday = firstWeekday
        return cal
    }

    private func date(_ cal: Calendar, _ y: Int, _ m: Int, _ d: Int, h: Int = 12) -> Date {
        guard let date = cal.date(from: DateComponents(year: y, month: m, day: d, hour: h)) else {
            fatalError("unconstructable date")
        }
        return date
    }

    // MARK: Structure — every column always has 7 cells, rightmost holds today.

    @Test func gridIsSevenRowsAndTodayIsInLastColumn() {
        let cal = calendar(tz: "UTC")
        let today = date(cal, 2025, 6, 18)
        let model = HeatmapBuilder.build(submissionMap: [:], weeks: 26, today: today, calendar: cal)

        #expect(model.columns.count == 26)
        #expect(model.columns.allSatisfy { $0.cells.count == 7 })

        // Today must appear in the final column.
        let lastColumnDays = model.columns[25].cells.map { cal.startOfDay(for: $0.date) }
        #expect(lastColumnDays.contains(cal.startOfDay(for: today)))
    }

    @Test func futureDaysInCurrentWeekArePaddedEmpty() {
        let cal = calendar(tz: "UTC", firstWeekday: 1) // Sunday
        // Wednesday 2025-06-18 → Thu/Fri/Sat of that week are future padding.
        let today = date(cal, 2025, 6, 18)
        let model = HeatmapBuilder.build(submissionMap: [:], weeks: 4, today: today, calendar: cal)
        let last = model.columns[3].cells
        #expect(last.contains { $0.isFuture })
        #expect(last.filter { !$0.isFuture }.allSatisfy { $0.date <= cal.startOfDay(for: today) })
    }

    // MARK: Leap year — Feb 2024 has 29 days.

    @Test func leapYearFebruaryRenders29Days() {
        let cal = calendar(tz: "UTC")
        let today = date(cal, 2024, 3, 15) // enough weeks to cover all of Feb
        let model = HeatmapBuilder.build(submissionMap: [:], weeks: 12, today: today, calendar: cal)

        let febDays = model.columns
            .flatMap(\.cells)
            .filter { cell in
                let c = cal.dateComponents([.year, .month], from: cell.date)
                return c.year == 2024 && c.month == 2
            }
            .map { cal.component(.day, from: $0.date) }

        #expect(Set(febDays) == Set(1 ... 29))
        #expect(!febDays.contains(30))
    }

    // MARK: DST — spring-forward and fall-back weeks still render exactly 7 days.

    @Test func dstSpringForwardWeekHasSevenDistinctDays() {
        let cal = calendar(tz: "America/New_York")
        // US DST spring-forward: 2025-03-09.
        let today = date(cal, 2025, 3, 12)
        let model = HeatmapBuilder.build(submissionMap: [:], weeks: 3, today: today, calendar: cal)
        for column in model.columns {
            #expect(column.cells.count == 7)
            let uniqueDays = Set(column.cells.map { cal.component(.day, from: $0.date) })
            #expect(uniqueDays.count == 7)
        }
    }

    @Test func dstFallBackWeekHasSevenDistinctDays() {
        let cal = calendar(tz: "America/New_York")
        // US DST fall-back: 2025-11-02.
        let today = date(cal, 2025, 11, 5)
        let model = HeatmapBuilder.build(submissionMap: [:], weeks: 3, today: today, calendar: cal)
        for column in model.columns {
            #expect(column.cells.count == 7)
            #expect(Set(column.cells.map { cal.component(.day, from: $0.date) }).count == 7)
        }
    }

    // MARK: Timezone seam — IST viewer, UTC-keyed feed.

    @Test func istSubmissionMapsToUtcDayLikeLeetCodeSite() {
        // A submission at 03:00 IST on 2025-03-14 is 2025-03-13 21:30 UTC, which
        // LeetCode logs under the UTC date 2025-03-13. Our grid must show it on
        // the 13th, not the 14th.
        let key = HeatmapBuilder.utcMidnightKey(year: 2025, month: 3, day: 13)
        let cal = calendar(tz: "Asia/Kolkata")
        let today = date(cal, 2025, 3, 20)
        let model = HeatmapBuilder.build(
            submissionMap: [key: 7], weeks: 4, today: today, calendar: cal
        )

        func count(_ y: Int, _ m: Int, _ d: Int) -> Int? {
            model.columns.flatMap(\.cells).first {
                let c = cal.dateComponents([.year, .month, .day], from: $0.date)
                return c.year == y && c.month == m && c.day == d
            }?.count
        }
        #expect(count(2025, 3, 13) == 7)
        #expect(count(2025, 3, 14) == 0)
    }

    @Test func utcKeyIsDivisibleByOneDay() {
        let key = HeatmapBuilder.utcMidnightKey(year: 2026, month: 1, day: 1)
        #expect(key % 86_400 == 0)
        #expect(key == 1_767_225_600) // 2026-01-01T00:00:00Z
    }

    // MARK: Year boundary — merge two years without dupes or drops.

    @Test func yearBoundaryWindowMergesTwoYearsCleanly() {
        let y2025 = [HeatmapBuilder.utcMidnightKey(year: 2025, month: 12, day: 20): 3]
        let y2026 = [HeatmapBuilder.utcMidnightKey(year: 2026, month: 1, day: 5): 4]
        let merged = HeatmapBuilder.merge([y2025, y2026])
        #expect(merged.count == 2)

        let cal = calendar(tz: "UTC")
        let today = date(cal, 2026, 1, 10)
        let model = HeatmapBuilder.build(submissionMap: merged, weeks: 52, today: today, calendar: cal)

        // 52 full weeks, all present exactly once — no dropped/duplicated days.
        let nonFuture = model.columns.flatMap(\.cells).filter { !$0.isFuture }
        let dayStamps = nonFuture.map { cal.startOfDay(for: $0.date) }
        #expect(Set(dayStamps).count == dayStamps.count)          // no duplicates
        #expect(model.columns.count == 52)

        // Both submissions survived the merge into the grid.
        let counts = Dictionary(
            uniqueKeysWithValues: nonFuture.map { (cal.startOfDay(for: $0.date), $0.count) }
        )
        #expect(counts[cal.startOfDay(for: date(cal, 2025, 12, 20))] == 3)
        #expect(counts[cal.startOfDay(for: date(cal, 2026, 1, 5))] == 4)
    }

    // MARK: Empty account — no crash, all zero.

    @Test func emptyAccountRendersAllZero() {
        let cal = calendar(tz: "UTC")
        let model = HeatmapBuilder.build(
            submissionMap: [:], weeks: 26, today: date(cal, 2025, 7, 1), calendar: cal
        )
        #expect(model.columns.flatMap(\.cells).filter { !$0.isFuture }.allSatisfy { $0.count == 0 })
    }

    // MARK: Month labels — placed by the week containing the 1st.

    @Test func monthLabelSitsOnWeekContainingTheFirst() {
        let cal = calendar(tz: "UTC")
        let today = date(cal, 2025, 6, 30)
        let model = HeatmapBuilder.build(submissionMap: [:], weeks: 20, today: today, calendar: cal)
        // Each labelled column's week must actually contain a "day == 1".
        for label in model.monthLabels {
            let hasFirst = model.columns[label.column].cells.contains {
                cal.component(.day, from: $0.date) == 1
            }
            #expect(hasFirst)
        }
        #expect(!model.monthLabels.isEmpty)
    }

    // MARK: Quantile palette — readable for both light and heavy users.

    @Test func quantileBucketsSpreadForLightUser() {
        let counts = [1, 2, 3, 4, 5]
        let t = HeatmapPalette.thresholds(for: counts)
        let buckets = Set(counts.map { HeatmapPalette.bucket($0, thresholds: t) })
        #expect(buckets.count >= 3)         // a real gradient, not all one shade
        #expect(HeatmapPalette.bucket(0, thresholds: t) == 0)
    }

    @Test func quantileBucketsSpreadForHeavyUser() {
        let counts = Array(stride(from: 10, through: 50, by: 10))
        let t = HeatmapPalette.thresholds(for: counts)
        let buckets = Set(counts.map { HeatmapPalette.bucket($0, thresholds: t) })
        #expect(buckets.count >= 3)
        #expect(HeatmapPalette.bucket(50, thresholds: t) == 4)
    }

    // MARK: LeetCode style — fixed absolute buckets (not quantile).

    @Test func leetcodeLevelsAreFixedByCount() {
        #expect(HeatmapPalette.leetcodeLevel(0) == 0)
        #expect(HeatmapPalette.leetcodeLevel(1) == 1)
        #expect(HeatmapPalette.leetcodeLevel(2) == 1)
        #expect(HeatmapPalette.leetcodeLevel(3) == 2)
        #expect(HeatmapPalette.leetcodeLevel(5) == 2)
        #expect(HeatmapPalette.leetcodeLevel(8) == 3)
        #expect(HeatmapPalette.leetcodeLevel(25) == 4)
    }

    // MARK: LeetCode month-block layout.

    @Test func monthBlocksAreSelfContainedPerMonth() {
        let cal = calendar(tz: "UTC", firstWeekday: 1) // Sunday-first like LeetCode
        let today = date(cal, 2024, 3, 15)
        let blocks = HeatmapBuilder.monthBlocks(
            submissionMap: [:], monthsBack: 12, today: today, calendar: cal
        )
        #expect(blocks.count == 12)
        // Every column is exactly 7 rows.
        #expect(blocks.allSatisfy { $0.columns.allSatisfy { $0.count == 7 } })

        // The final block is the current month (March 2024).
        let march = try! #require(blocks.last)
        #expect(march.month == 3 && march.year == 2024)

        // Feb 2024 block has exactly 29 real (non-padding) day cells.
        let feb = try! #require(blocks.first { $0.month == 2 && $0.year == 2024 })
        let realDays = feb.columns.flatMap { $0 }.filter { !$0.isPadding }
        #expect(realDays.count == 29)

        // Feb 1 2024 is a Thursday → weekday index 4 (Sun=0). First column's rows
        // 0…3 are padding, row 4 is the 1st.
        #expect(feb.columns[0][0].isPadding)
        #expect(feb.columns[0][3].isPadding)
        #expect(!feb.columns[0][4].isPadding)
    }

    @Test func monthBlocksLeaveFutureDaysBlank() {
        let cal = calendar(tz: "UTC", firstWeekday: 1)
        let today = date(cal, 2024, 3, 10)
        let blocks = HeatmapBuilder.monthBlocks(
            submissionMap: [:], monthsBack: 1, today: today, calendar: cal
        )
        let march = try! #require(blocks.last)
        let realDays = march.columns.flatMap { $0 }.filter { !$0.isPadding }
        // Only Mar 1…10 are real; 11…31 are future → blank.
        #expect(realDays.count == 10)
    }
}
