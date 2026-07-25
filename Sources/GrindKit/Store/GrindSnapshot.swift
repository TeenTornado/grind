import Foundation

/// A denormalized, `Sendable` read-model the widget renders from. The app
/// produces one per refresh and writes it to the shared cache; the widget
/// timeline only ever reads it (§5.2: the timeline never touches the network).
public struct GrindSnapshot: Sendable, Codable, Equatable {
    public var username: String
    public var currentStreak: Int
    public var longestStreak: Int
    public var solvedToday: Bool
    public var urgency: String          // Urgency.rawValue
    public var hoursRemaining: Int
    public var solved: [String: Int]    // "All"/"Easy"/"Medium"/"Hard"
    public var totals: [String: Int]
    public var dailyTitle: String
    public var dailySlug: String
    public var dailyDifficulty: String
    public var dailySolved: Bool
    public var refreshedAt: Date
    /// Merged `[unixSeconds: count]` so the widget can rebuild the heatmap via
    /// the same tested `HeatmapBuilder` the app uses.
    public var submissionMap: [Int: Int]

    // Contest (§5.2 large widget countdown). Defaulted so older payloads decode.
    public var contestRating: Int
    public var nextContestTitle: String
    public var nextContestStart: Date?

    public init(
        username: String,
        currentStreak: Int,
        longestStreak: Int,
        solvedToday: Bool,
        urgency: String,
        hoursRemaining: Int,
        solved: [String: Int],
        totals: [String: Int],
        dailyTitle: String,
        dailySlug: String,
        dailyDifficulty: String,
        dailySolved: Bool,
        refreshedAt: Date,
        submissionMap: [Int: Int],
        contestRating: Int = 0,
        nextContestTitle: String = "",
        nextContestStart: Date? = nil
    ) {
        self.username = username
        self.currentStreak = currentStreak
        self.longestStreak = longestStreak
        self.solvedToday = solvedToday
        self.urgency = urgency
        self.hoursRemaining = hoursRemaining
        self.solved = solved
        self.totals = totals
        self.dailyTitle = dailyTitle
        self.dailySlug = dailySlug
        self.dailyDifficulty = dailyDifficulty
        self.dailySolved = dailySolved
        self.refreshedAt = refreshedAt
        self.submissionMap = submissionMap
        self.contestRating = contestRating
        self.nextContestTitle = nextContestTitle
        self.nextContestStart = nextContestStart
    }

    public func solved(_ difficulty: String) -> Int { solved[difficulty] ?? 0 }
    public func total(_ difficulty: String) -> Int { totals[difficulty] ?? 0 }

    /// Progress toward the next 50-solved milestone (for the small widget arc).
    public var nextMilestone: (solved: Int, target: Int) {
        let all = solved("All")
        let target = ((all / 50) + 1) * 50
        return (all, target)
    }

    public var dailyURL: URL? {
        URL(string: "https://leetcode.com/problems/\(dailySlug)/")
    }
}
