import Foundation

public enum Difficulty: String, Sendable, Equatable {
    case easy = "EASY"
    case medium = "MEDIUM"
    case hard = "HARD"
}

/// Pure recommendation decisions (§8.3), factored out of the network so every
/// choice is testable with a seeded RNG.
public struct RecommendationPlanner: Sendable {
    public init() {}

    /// Weighted-random pick over weak tags, weight ∝ deficit (`-zScore`), so it
    /// leans on the weakest without ever fixating on one.
    public func pickTag<G: RandomNumberGenerator>(
        from weak: [TagCoverage], using rng: inout G
    ) -> TagCoverage? {
        guard !weak.isEmpty else { return nil }
        let weights = weak.map { max(0.01, -$0.zScore) }
        let total = weights.reduce(0, +)
        var r = Double.random(in: 0 ..< total, using: &rng)
        for (index, weight) in weights.enumerated() {
            if r < weight { return weak[index] }
            r -= weight
        }
        return weak.last
    }

    /// Adaptive difficulty: Easy only for beginners (<100 solved); otherwise
    /// Medium, escalating to Hard for users who already clear Hards at a healthy
    /// rate relative to their Mediums (§8.3: never serve Easy past 100).
    public func pickDifficulty(totalSolved: Int, mediumSolved: Int, hardSolved: Int) -> Difficulty {
        guard totalSolved >= 100 else { return .easy }
        let hardRatio = mediumSolved > 0 ? Double(hardSolved) / Double(mediumSolved) : 0
        return hardRatio >= 0.4 ? .hard : .medium
    }

    /// From a candidate list: drop solved / paid (unless allowed) / recently
    /// recommended, sort by acceptance descending (approachable first), and pick
    /// randomly from the top `topN` to avoid staleness.
    public func selectProblem<G: RandomNumberGenerator>(
        from candidates: [ProblemSummary],
        excluding recentlyShown: Set<String>,
        includePaid: Bool,
        topN: Int = 20,
        using rng: inout G
    ) -> ProblemSummary? {
        let eligible = candidates.filter { problem in
            !problem.isSolved
                && (includePaid || !problem.isPaidOnly)
                && !recentlyShown.contains(problem.titleSlug)
        }
        guard !eligible.isEmpty else { return nil }
        let ranked = eligible.sorted { $0.acRate > $1.acRate }
        return Array(ranked.prefix(topN)).randomElement(using: &rng)
    }
}

/// Ties the planner to the network: picks a weak tag + difficulty, fetches
/// candidates, and returns one unsolved problem.
public struct Recommender: Sendable {
    private let client: GraphQLClient
    private let planner = RecommendationPlanner()

    public init(client: GraphQLClient) {
        self.client = client
    }

    public func recommend(
        weakTags: [TagCoverage],
        totalSolved: Int,
        mediumSolved: Int,
        hardSolved: Int,
        recentlyShown: Set<String>,
        includePaid: Bool
    ) async throws -> ProblemSummary? {
        var rng = SystemRandomNumberGenerator()
        guard let tag = planner.pickTag(from: weakTags, using: &rng) else { return nil }
        let difficulty = planner.pickDifficulty(
            totalSolved: totalSolved, mediumSolved: mediumSolved, hardSolved: hardSolved
        )
        let list = try await client.problemList(
            limit: 50,
            filters: ProblemListFilters(tags: [tag.tagSlug], difficulty: difficulty.rawValue)
        )
        return planner.selectProblem(
            from: list.problemsetQuestionList.questions,
            excluding: recentlyShown, includePaid: includePaid, using: &rng
        )
    }
}
