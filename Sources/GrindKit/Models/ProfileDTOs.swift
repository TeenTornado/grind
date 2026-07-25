import Foundation

// MARK: - §4.1 Profile + solved breakdown + tag distribution

public struct UserProfileData: Decodable, Sendable {
    public let matchedUser: MatchedUser?
    public let allQuestionsCount: [DifficultyCount]
}

public struct MatchedUser: Decodable, Sendable {
    public let username: String
    public let profile: Profile
    public let submitStats: SubmitStats
    public let languageProblemCount: [LanguageCount]
    public let tagProblemCounts: TagProblemCounts
}

public struct Profile: Decodable, Sendable {
    public let ranking: Int
    public let reputation: Int
    public let userAvatar: String?
}

public struct SubmitStats: Decodable, Sendable {
    /// Accepted problems per difficulty. Includes a synthetic `"All"` bucket.
    public let acSubmissionNum: [DifficultyStat]
    public let totalSubmissionNum: [DifficultyStat]
}

public struct DifficultyStat: Decodable, Sendable {
    public let difficulty: String   // "All" | "Easy" | "Medium" | "Hard"
    public let count: Int
    public let submissions: Int
}

/// Total problems available per difficulty (denominator for the solved rings).
public struct DifficultyCount: Decodable, Sendable {
    public let difficulty: String
    public let count: Int
}

public struct LanguageCount: Decodable, Sendable {
    public let languageName: String
    public let problemsSolved: Int
}

/// Solved-per-tag, bucketed by LeetCode into three skill bands. This is the
/// input to `TagAnalyzer` (M5).
public struct TagProblemCounts: Decodable, Sendable {
    public let advanced: [TagCount]
    public let intermediate: [TagCount]
    public let fundamental: [TagCount]

    /// All tags across every band, flattened.
    public var all: [TagCount] { advanced + intermediate + fundamental }
}

public struct TagCount: Decodable, Sendable {
    public let tagName: String
    public let tagSlug: String
    public let problemsSolved: Int
}

public extension SubmitStats {
    /// Accepted count for a difficulty bucket (`"All"`, `"Easy"`, …), or nil if
    /// the bucket is absent — callers decide whether that's an error.
    func acCount(for difficulty: String) -> Int? {
        acSubmissionNum.first { $0.difficulty == difficulty }?.count
    }
}
