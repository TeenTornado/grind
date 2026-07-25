import Foundation

/// The exact GraphQL query documents (§4). Kept as string constants so every
/// query has a matching recorded fixture and decode test — if LeetCode changes
/// a shape, the fixture test fails, not the UI.
public enum LeetCodeQuery {
    public static let userProfile = """
    query userProfile($username: String!) {
      matchedUser(username: $username) {
        username
        profile { ranking reputation userAvatar }
        submitStats {
          acSubmissionNum { difficulty count submissions }
          totalSubmissionNum { difficulty count submissions }
        }
        languageProblemCount { languageName problemsSolved }
        tagProblemCounts {
          advanced { tagName tagSlug problemsSolved }
          intermediate { tagName tagSlug problemsSolved }
          fundamental { tagName tagSlug problemsSolved }
        }
      }
      allQuestionsCount { difficulty count }
    }
    """

    public static let userCalendar = """
    query userCalendar($username: String!, $year: Int) {
      matchedUser(username: $username) {
        userCalendar(year: $year) {
          activeYears streak totalActiveDays submissionCalendar
        }
      }
    }
    """

    public static let dailyQuestion = """
    query dailyQuestion {
      activeDailyCodingChallengeQuestion {
        date link
        question { title titleSlug difficulty acRate topicTags { name slug } }
      }
    }
    """

    public static let recentAc = """
    query recentAc($username: String!, $limit: Int!) {
      recentAcSubmissionList(username: $username, limit: $limit) {
        id title titleSlug timestamp
      }
    }
    """

    public static let contest = """
    query contest($username: String!) {
      userContestRanking(username: $username) {
        attendedContestsCount rating globalRanking totalParticipants topPercentage
      }
      userContestRankingHistory(username: $username) {
        attended rating ranking trendDirection problemsSolved totalProblems
        contest { title startTime }
      }
    }
    """

    public static let upcomingContests = """
    query upcoming { upcomingContests { title titleSlug startTime duration } }
    """

    // NOTE: `isPaidOnly`, not the spec's `paidOnly` — corrected against the live schema.
    public static let problemList = """
    query problemList($categorySlug: String, $limit: Int, $skip: Int, $filters: QuestionListFilterInput) {
      problemsetQuestionList: questionList(
        categorySlug: $categorySlug, limit: $limit, skip: $skip, filters: $filters
      ) {
        total: totalNum
        questions: data {
          title titleSlug difficulty acRate status isPaidOnly
          topicTags { name slug }
        }
      }
    }
    """
}

/// A problem-list filter (`QuestionListFilterInput`).
public struct ProblemListFilters: Encodable, Sendable {
    public var tags: [String]?
    public var difficulty: String?   // "EASY" | "MEDIUM" | "HARD"

    public init(tags: [String]? = nil, difficulty: String? = nil) {
        self.tags = tags
        self.difficulty = difficulty
    }
}

/// Typed call sites over `GraphQLClient`. The app and refresh layer (M3) use
/// these; each maps 1:1 to a query + DTO + fixture.
public extension GraphQLClient {
    private struct UsernameVars: Encodable { let username: String }
    private struct CalendarVars: Encodable { let username: String; let year: Int? }
    private struct RecentAcVars: Encodable { let username: String; let limit: Int }
    private struct ProblemListVars: Encodable {
        let categorySlug: String
        let limit: Int
        let skip: Int
        let filters: ProblemListFilters
    }

    func userProfile(username: String) async throws -> UserProfileData {
        try await execute(
            query: LeetCodeQuery.userProfile,
            operationName: "userProfile",
            variables: UsernameVars(username: username)
        )
    }

    func userCalendar(username: String, year: Int? = nil) async throws -> UserCalendarData {
        try await execute(
            query: LeetCodeQuery.userCalendar,
            operationName: "userCalendar",
            variables: CalendarVars(username: username, year: year)
        )
    }

    func dailyQuestion() async throws -> DailyQuestionData {
        try await execute(query: LeetCodeQuery.dailyQuestion, operationName: "dailyQuestion")
    }

    func recentAcceptedSubmissions(
        username: String, limit: Int = 20
    ) async throws -> RecentAcData {
        try await execute(
            query: LeetCodeQuery.recentAc,
            operationName: "recentAc",
            variables: RecentAcVars(username: username, limit: limit)
        )
    }

    func contest(username: String) async throws -> ContestData {
        try await execute(
            query: LeetCodeQuery.contest,
            operationName: "contest",
            variables: UsernameVars(username: username)
        )
    }

    func upcomingContests() async throws -> UpcomingContestsData {
        try await execute(query: LeetCodeQuery.upcomingContests, operationName: "upcoming")
    }

    func problemList(
        categorySlug: String = "",
        limit: Int = 50,
        skip: Int = 0,
        filters: ProblemListFilters = .init()
    ) async throws -> ProblemListData {
        try await execute(
            query: LeetCodeQuery.problemList,
            operationName: "problemList",
            variables: ProblemListVars(
                categorySlug: categorySlug, limit: limit, skip: skip, filters: filters
            )
        )
    }
}
