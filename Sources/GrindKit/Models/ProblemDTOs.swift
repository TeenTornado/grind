import Foundation

// MARK: - §4.7 Recommendation candidates

public struct ProblemListData: Decodable, Sendable {
    public let problemsetQuestionList: ProblemList
}

public struct ProblemList: Decodable, Sendable {
    public let total: Int
    public let questions: [ProblemSummary]
}

public struct ProblemSummary: Decodable, Sendable {
    public let title: String
    public let titleSlug: String
    public let difficulty: String   // "Easy" | "Medium" | "Hard"
    public let acRate: Double
    /// "ac" once solved. **Null for anonymous requests** — solved-status
    /// filtering (§8.3) therefore requires the optional session cookie.
    public let status: String?
    /// NOTE: the live schema calls this `isPaidOnly`, not the spec's `paidOnly`.
    public let isPaidOnly: Bool
    public let topicTags: [TopicTag]
}

public extension ProblemSummary {
    /// True when the signed-in user has already solved this problem.
    var isSolved: Bool { status == "ac" }

    var url: URL? { URL(string: "https://leetcode.com/problems/\(titleSlug)/") }
}
