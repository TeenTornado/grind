import Foundation
import Testing
@testable import GrindKit

/// Deterministic RNG (SplitMix64) so recommendation picks are reproducible.
private struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - §8.2 TagAnalyzer

struct TagAnalyzerTests {
    private func tag(_ slug: String, _ solved: Int) -> TagCount {
        TagCount(tagName: slug.capitalized, tagSlug: slug, problemsSolved: solved)
    }

    @Test func flagsUnderInvestedTagsWithinBand() {
        let counts = TagProblemCounts(
            advanced: [],
            intermediate: [],
            fundamental: [tag("array", 300), tag("string", 250), tag("dp", 5)]
        )
        let weak = TagAnalyzer().weakest(counts, limit: 3)
        #expect(weak.first?.tagSlug == "dp")       // far below the fundamental mean
        #expect(weak.first!.zScore < 0)
    }

    @Test func doesNotFlagBalancedProfile() {
        let counts = TagProblemCounts(
            advanced: [], intermediate: [],
            fundamental: [tag("a", 100), tag("b", 100), tag("c", 100)]
        )
        // Zero variance → nobody is below the mean → no weak tags.
        #expect(TagAnalyzer().weakest(counts).isEmpty)
    }

    @Test func decodesAndAnalyzesRealProfile() throws {
        let data = try Fixture.decode("userProfile", as: UserProfileData.self)
        let counts = try #require(data.matchedUser).tagProblemCounts
        let weak = TagAnalyzer().weakest(counts, limit: 5)
        #expect(weak.count <= 5)
        #expect(weak == weak.sorted { $0.zScore < $1.zScore })
    }
}

// MARK: - §8.3 Recommender (pure planner)

struct RecommendationPlannerTests {
    private let planner = RecommendationPlanner()

    private func problem(_ slug: String, ac: Double, solved: Bool = false, paid: Bool = false)
        -> ProblemSummary {
        ProblemSummary(
            title: slug, titleSlug: slug, difficulty: "Medium", acRate: ac,
            status: solved ? "ac" : nil, isPaidOnly: paid, topicTags: []
        )
    }

    @Test func difficultyIsEasyForBeginnersOnly() {
        #expect(planner.pickDifficulty(totalSolved: 40, mediumSolved: 10, hardSolved: 0) == .easy)
        #expect(planner.pickDifficulty(totalSolved: 200, mediumSolved: 100, hardSolved: 5) == .medium)
        #expect(planner.pickDifficulty(totalSolved: 200, mediumSolved: 100, hardSolved: 60) == .hard)
    }

    @Test func selectionExcludesSolvedPaidAndRecent() {
        var rng = SeededRNG(seed: 1)
        let candidates = [
            problem("solved", ac: 90, solved: true),
            problem("paid", ac: 88, paid: true),
            problem("recent", ac: 80),
            problem("good", ac: 70),
        ]
        let pick = planner.selectProblem(
            from: candidates, excluding: ["recent"], includePaid: false, using: &rng
        )
        #expect(pick?.titleSlug == "good")
    }

    @Test func selectionCanIncludePaidWhenAllowed() {
        var rng = SeededRNG(seed: 2)
        let candidates = [problem("paid", ac: 90, paid: true)]
        let pick = planner.selectProblem(
            from: candidates, excluding: [], includePaid: true, using: &rng
        )
        #expect(pick?.titleSlug == "paid")
    }

    @Test func selectionReturnsNilWhenNothingEligible() {
        var rng = SeededRNG(seed: 3)
        let pick = planner.selectProblem(
            from: [problem("solved", ac: 90, solved: true)],
            excluding: [], includePaid: false, using: &rng
        )
        #expect(pick == nil)
    }

    @Test func tagPickFavoursLargerDeficitAcrossManyDraws() {
        let weak = [
            TagCoverage(tagName: "A", tagSlug: "a", band: .fundamental, solved: 1, zScore: -2.0),
            TagCoverage(tagName: "B", tagSlug: "b", band: .fundamental, solved: 5, zScore: -0.2),
        ]
        var rng = SeededRNG(seed: 42)
        var aCount = 0
        for _ in 0 ..< 400 {
            if planner.pickTag(from: weak, using: &rng)?.tagSlug == "a" { aCount += 1 }
        }
        #expect(aCount > 250)   // ~-2.0 vs -0.2 weight ⇒ heavily favours "a"
    }
}

// MARK: - §8.4 RatingProjector

struct RatingProjectorTests {
    private func history(_ ratings: [Double]) -> [ContestHistoryEntry] {
        ratings.enumerated().map { i, r in
            ContestHistoryEntry(
                attended: true, rating: r, ranking: 1000, trendDirection: "UP",
                problemsSolved: 3, totalProblems: 4,
                contest: ContestInfo(title: "WC \(i)", startTime: 1_600_000_000 + i * 604_800)
            )
        }
    }

    @Test func projectsCleanUptrend() {
        let projector = RatingProjector()
        let signal = projector.project(
            history: history([1800, 1820, 1840, 1860, 1880, 1900, 1920]),
            attendedCount: 7
        )
        guard case let .projection(p) = signal else {
            Issue.record("expected a projection")
            return
        }
        #expect(p.slope > 0)
        #expect(p.rSquared > 0.9)
        #expect(p.nextThreshold == 2100)      // already past 1900
        #expect((p.contestsToThreshold ?? 0) > 0)
    }

    @Test func refusesThinData() {
        let signal = RatingProjector().project(history: history([1800, 1850, 1900]), attendedCount: 3)
        #expect(signal == .notEnoughSignal(reason: "Need 6+ contests"))
    }

    @Test func refusesNoisyData() {
        let projector = RatingProjector()
        let signal = projector.project(
            history: history([1800, 1500, 1900, 1400, 2000, 1300, 1950]),
            attendedCount: 7
        )
        #expect(signal == .notEnoughSignal(reason: "Trend too noisy"))
    }

    @Test func handlesRealContestFixture() throws {
        let data = try Fixture.decode("contest", as: ContestData.self)
        let ranking = try #require(data.userContestRanking)
        let signal = RatingProjector().project(
            history: data.userContestRankingHistory ?? [],
            attendedCount: ranking.attendedContestsCount
        )
        // 20 real contests → must produce *some* honest verdict, never crash.
        switch signal {
        case let .projection(p): #expect(p.currentRating > 1000)
        case let .notEnoughSignal(reason): #expect(!reason.isEmpty)
        }
    }
}
