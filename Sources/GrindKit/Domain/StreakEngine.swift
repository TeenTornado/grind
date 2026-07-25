import Foundation

/// Pure, I/O-free streak computation (§8.1).
///
/// **Day model:** LeetCode's `submissionCalendar` keys are UTC-midnight unix
/// timestamps, and LeetCode rolls the daily challenge + streak at **UTC
/// midnight** — so we count in UTC day-ordinals (`key / 86400`). This is exact
/// (every key is divisible by 86400) and matches what leetcode.com shows.
/// `hoursRemaining` therefore measures time until the next UTC midnight, which
/// is when the streak actually resets. (A future Settings option could shift
/// this to a local cutoff; the engine stays pure either way.)
///
/// **Note on LeetCode's `streak` field:** verified against live data, the
/// per-year `userCalendar(year:).streak` is the *longest consecutive run within
/// that year* — not the current streak (the name misleads). `longestRun`
/// reproduces it exactly, so `current` here is our own honest "are you on a run
/// right now" metric, which can legitimately read 0 while LeetCode shows a big
/// number.
public struct StreakEngine: Sendable {
    public var urgentThresholdHours: Int
    public var criticalThresholdHours: Int

    public init(urgentThresholdHours: Int = 6, criticalThresholdHours: Int = 2) {
        self.urgentThresholdHours = urgentThresholdHours
        self.criticalThresholdHours = criticalThresholdHours
    }

    private static let secondsPerDay = 86_400

    /// Compute the full streak state from a `[unixSeconds: count]` map.
    public func state(from submissionMap: [Int: Int], now: Date = .now) -> StreakState {
        let activeDays = Set(
            submissionMap.lazy.filter { $0.value > 0 }.map { $0.key / Self.secondsPerDay }
        )

        let nowSeconds = Int(now.timeIntervalSince1970)
        let today = nowSeconds / Self.secondsPerDay
        let solvedToday = activeDays.contains(today)

        // Current streak: run of consecutive active days ending today (if solved)
        // or yesterday (streak still alive, just not yet extended).
        let anchor = solvedToday ? today : today - 1
        var current = 0
        if activeDays.contains(anchor) {
            var day = anchor
            while activeDays.contains(day) {
                current += 1
                day -= 1
            }
        }

        let longest = Self.longestRun(in: activeDays)

        // Whole hours until the next UTC midnight (ceil), clamped to [0, 24].
        let secondsIntoDay = nowSeconds - today * Self.secondsPerDay
        let secondsLeft = Self.secondsPerDay - secondsIntoDay
        let hoursRemaining = min(24, max(0, (secondsLeft + 3599) / 3600))

        let urgency: Urgency
        if solvedToday {
            urgency = .safe
        } else if hoursRemaining <= criticalThresholdHours {
            urgency = .critical
        } else if hoursRemaining <= urgentThresholdHours {
            urgency = .urgent
        } else {
            urgency = .pending
        }

        // If today is done there's nothing at risk; otherwise a missed day drops
        // the whole run that's currently alive through yesterday.
        let atRiskOfLosing = solvedToday ? 0 : current

        return StreakState(
            current: current,
            longest: longest,
            solvedToday: solvedToday,
            hoursRemaining: hoursRemaining,
            urgency: urgency,
            atRiskOfLosing: atRiskOfLosing
        )
    }

    /// Longest run of consecutive day-ordinals in the set.
    static func longestRun(in days: Set<Int>) -> Int {
        guard !days.isEmpty else { return 0 }
        var longest = 0
        for day in days where !days.contains(day - 1) {
            // `day` starts a run.
            var length = 1
            var next = day + 1
            while days.contains(next) {
                length += 1
                next += 1
            }
            longest = max(longest, length)
        }
        return longest
    }
}
