import Foundation

/// One day cell in the heatmap grid.
public struct HeatmapCell: Sendable, Equatable {
    /// Start-of-day in the display calendar's timezone.
    public let date: Date
    public let count: Int
    /// True for days after today that pad out the current (rightmost) week.
    public let isFuture: Bool
}

/// A single week — exactly 7 cells, row 0 = the calendar's `firstWeekday`.
public struct HeatmapColumn: Sendable, Equatable {
    public let cells: [HeatmapCell]
}

public struct MonthLabel: Sendable, Equatable {
    public let column: Int
    public let text: String
}

public struct HeatmapModel: Sendable, Equatable {
    public let columns: [HeatmapColumn]
    public let monthLabels: [MonthLabel]
}

/// Builds the heatmap grid.
///
/// **The seam (§6):** the grid is laid out in the *user's local calendar*
/// (which day is "today", `firstWeekday`, DST-correct day stepping), but each
/// day's count is looked up by the **UTC-midnight** key for that calendar date
/// — because that's how `submissionCalendar` is keyed. So a cell labelled
/// "13 Mar" always reads `utcMidnight(2025-03-13)`, regardless of the viewer's
/// timezone, which is exactly what leetcode.com shows.
public enum HeatmapBuilder {
    /// UTC-midnight unix key for a calendar date — the `submissionCalendar` key.
    public static func utcMidnightKey(year: Int, month: Int, day: Int) -> Int {
        var utc = Calendar(identifier: .gregorian)
        guard let tz = TimeZone(identifier: "UTC") else {
            preconditionFailure("UTC timezone unavailable")
        }
        utc.timeZone = tz
        let comps = DateComponents(year: year, month: month, day: day)
        guard let date = utc.date(from: comps) else {
            preconditionFailure("Unconstructable date \(year)-\(month)-\(day)")
        }
        return Int(date.timeIntervalSince1970)
    }

    /// Merge per-year calendars (from separate `userCalendar(year:)` calls) into
    /// one map. Keys are unique UTC days across years, so a plain union suffices;
    /// on the off chance of overlap we sum (§6: no dropped or duplicated days).
    public static func merge(_ maps: [[Int: Int]]) -> [Int: Int] {
        var merged: [Int: Int] = [:]
        for map in maps {
            merged.merge(map) { $0 + $1 }
        }
        return merged
    }

    public static func build(
        submissionMap: [Int: Int],
        weeks: Int,
        today: Date,
        calendar: Calendar
    ) -> HeatmapModel {
        let todayStart = calendar.startOfDay(for: today)

        // Row of `today` within its week (0 = firstWeekday).
        let weekday = calendar.component(.weekday, from: todayStart)
        let todayRow = (weekday - calendar.firstWeekday + 7) % 7

        // First cell = firstWeekday of the leftmost week.
        let daysBack = todayRow + (weeks - 1) * 7
        guard let gridStart = calendar.date(byAdding: .day, value: -daysBack, to: todayStart) else {
            return HeatmapModel(columns: [], monthLabels: [])
        }

        var columns: [HeatmapColumn] = []
        columns.reserveCapacity(weeks)
        var monthLabels: [MonthLabel] = []
        var lastLabeledMonth = -1

        for column in 0 ..< weeks {
            var cells: [HeatmapCell] = []
            cells.reserveCapacity(7)
            for row in 0 ..< 7 {
                // Step by day components so DST weeks still yield 7 distinct days.
                guard let day = calendar.date(
                    byAdding: .day, value: column * 7 + row, to: gridStart
                ) else { continue }

                let isFuture = day > todayStart
                let comps = calendar.dateComponents([.year, .month, .day], from: day)
                let count: Int
                if isFuture, let y = comps.year, let m = comps.month, let d = comps.day {
                    _ = (y, m, d)
                    count = 0
                } else if let y = comps.year, let m = comps.month, let d = comps.day {
                    count = submissionMap[utcMidnightKey(year: y, month: m, day: d)] ?? 0
                } else {
                    count = 0
                }
                cells.append(HeatmapCell(date: day, count: count, isFuture: isFuture))

                // Month label sits above the first column whose week contains a
                // day-of-month == 1 (never assume 4.33 weeks/month, §6).
                if comps.day == 1, comps.month != lastLabeledMonth {
                    lastLabeledMonth = comps.month ?? -1
                    monthLabels.append(
                        MonthLabel(column: column, text: Self.monthAbbrev(comps.month ?? 0))
                    )
                }
            }
            columns.append(HeatmapColumn(cells: cells))
        }

        return HeatmapModel(columns: columns, monthLabels: monthLabels)
    }

    private static let monthNames = [
        "", "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ]

    static func monthAbbrev(_ month: Int) -> String {
        (1 ... 12).contains(month) ? monthNames[month] : ""
    }
}

/// Quantile-based color bucketing (§6): thresholds come from the *nonzero*
/// counts in the visible window, so both a 5-a-day and a 50-a-day user get a
/// readable gradient rather than everything slamming into the top bucket.
public enum HeatmapPalette {
    /// The three interior cut points (q25, q50, q75) of the nonzero counts.
    public static func thresholds(for counts: [Int]) -> [Int] {
        let nonzero = counts.filter { $0 > 0 }.sorted()
        guard !nonzero.isEmpty else { return [0, 0, 0] }
        func quantile(_ p: Double) -> Int {
            let idx = Int((Double(nonzero.count - 1) * p).rounded())
            return nonzero[idx]
        }
        return [quantile(0.25), quantile(0.50), quantile(0.75)]
    }

    /// Bucket 0 (empty) … 4 (hottest).
    public static func bucket(_ count: Int, thresholds: [Int]) -> Int {
        guard count > 0 else { return 0 }
        guard thresholds.count == 3 else { return 1 }
        if count <= thresholds[0] { return 1 }
        if count <= thresholds[1] { return 2 }
        if count <= thresholds[2] { return 3 }
        return 4
    }

    /// LeetCode-style **fixed** intensity levels (0…4) by absolute submission
    /// count, so the heatmap matches what leetcode.com shows rather than adapting
    /// to the visible window. Used by the "LeetCode" heatmap style.
    public static func leetcodeLevel(_ count: Int) -> Int {
        switch count {
        case ..<1: 0
        case 1 ... 2: 1
        case 3 ... 5: 2
        case 6 ... 9: 3
        default: 4
        }
    }
}
