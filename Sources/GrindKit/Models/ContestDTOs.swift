import Foundation

// MARK: - §4.5 Contest rating + history

public struct ContestData: Decodable, Sendable {
    /// Null for users who have never entered a rated contest.
    public let userContestRanking: ContestRanking?
    /// Null (or empty) for users with no contest history.
    public let userContestRankingHistory: [ContestHistoryEntry]?
}

public struct ContestRanking: Decodable, Sendable {
    public let attendedContestsCount: Int
    public let rating: Double
    public let globalRanking: Int
    public let totalParticipants: Int
    public let topPercentage: Double
}

public struct ContestHistoryEntry: Decodable, Sendable {
    public let attended: Bool
    public let rating: Double
    public let ranking: Int
    public let trendDirection: String   // "UP" | "DOWN" | "NONE"
    public let problemsSolved: Int
    public let totalProblems: Int
    public let contest: ContestInfo
}

public struct ContestInfo: Decodable, Sendable {
    public let title: String
    public let startTime: Int   // unix seconds
}

public extension ContestData {
    /// Contests the user actually attended, oldest → newest. This is the input
    /// series for `RatingProjector` (M6).
    var attendedHistory: [ContestHistoryEntry] {
        (userContestRankingHistory ?? [])
            .filter(\.attended)
            .sorted { $0.contest.startTime < $1.contest.startTime }
    }
}

// MARK: - §4.6 Upcoming contests

public struct UpcomingContestsData: Decodable, Sendable {
    public let upcomingContests: [UpcomingContest]
}

public struct UpcomingContest: Decodable, Sendable {
    public let title: String
    public let titleSlug: String
    public let startTime: Int   // unix seconds
    public let duration: Int    // seconds
}

public extension UpcomingContest {
    var startDate: Date { Date(timeIntervalSince1970: TimeInterval(startTime)) }
}
