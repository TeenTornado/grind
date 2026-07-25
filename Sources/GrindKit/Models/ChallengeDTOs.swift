import Foundation

// MARK: - §4.3 Daily challenge

public struct DailyQuestionData: Decodable, Sendable {
    public let activeDailyCodingChallengeQuestion: DailyChallenge
}

public struct DailyChallenge: Decodable, Sendable {
    public let date: String   // "YYYY-MM-DD" in UTC per LeetCode
    public let link: String   // "/problems/<slug>/"
    public let question: Question
}

public struct Question: Decodable, Sendable {
    public let title: String
    public let titleSlug: String
    public let difficulty: String   // "Easy" | "Medium" | "Hard"
    public let acRate: Double
    public let topicTags: [TopicTag]
}

public struct TopicTag: Decodable, Sendable, Equatable {
    public let name: String
    public let slug: String
}

public extension Question {
    /// Absolute URL to open the problem in a browser.
    var url: URL? { URL(string: "https://leetcode.com/problems/\(titleSlug)/") }
}

// MARK: - §4.4 Recent accepted submissions

public struct RecentAcData: Decodable, Sendable {
    public let recentAcSubmissionList: [RecentSubmission]
}

public struct RecentSubmission: Decodable, Sendable {
    public let id: String
    public let title: String
    public let titleSlug: String
    /// LeetCode returns this as a **string** of unix seconds, not an Int.
    public let timestamp: String
}

public extension RecentSubmission {
    /// Parsed submission time, or nil if the feed sent a non-numeric string
    /// (which the decode test asserts never happens for real data).
    var date: Date? {
        guard let seconds = TimeInterval(timestamp) else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }
}
