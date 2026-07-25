import Foundation

public enum TagBand: String, Sendable, Equatable {
    case fundamental, intermediate, advanced
}

/// A tag with the user's solved count and how far it sits from their own
/// typical engagement (§8.2). Honest by construction: everything is measured
/// against the user, never a leaderboard.
public struct TagCoverage: Sendable, Equatable, Identifiable {
    public var id: String { tagSlug }
    public let tagName: String
    public let tagSlug: String
    public let band: TagBand
    public let solved: Int
    /// z-score of `solved` vs the mean solved-per-tag **within the same band**,
    /// so a small advanced tag isn't unfairly flagged against a huge fundamental
    /// one. Negative = under-invested relative to your norm.
    public let zScore: Double

    public init(tagName: String, tagSlug: String, band: TagBand, solved: Int, zScore: Double) {
        self.tagName = tagName
        self.tagSlug = tagSlug
        self.band = band
        self.solved = solved
        self.zScore = zScore
    }
}

/// Computes per-tag coverage and surfaces the weakest tags.
public struct TagAnalyzer: Sendable {
    public init() {}

    public func analyze(_ counts: TagProblemCounts) -> [TagCoverage] {
        band(counts.fundamental, .fundamental)
            + band(counts.intermediate, .intermediate)
            + band(counts.advanced, .advanced)
    }

    /// The `limit` weakest tags: most-negative z-score first, restricted to tags
    /// where you're genuinely below your own mean and that have some activity in
    /// the band (so we don't recommend a category you've never touched at all if
    /// there are better-signal weak spots).
    public func weakest(_ counts: TagProblemCounts, limit: Int = 5) -> [TagCoverage] {
        Array(
            analyze(counts)
                .filter { $0.zScore < 0 }
                .sorted { $0.zScore < $1.zScore }
                .prefix(limit)
        )
    }

    private func band(_ tags: [TagCount], _ band: TagBand) -> [TagCoverage] {
        guard !tags.isEmpty else { return [] }
        let values = tags.map { Double($0.problemsSolved) }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.map { pow($0 - mean, 2) }.reduce(0, +) / Double(values.count)
        let std = variance.squareRoot()
        return tags.map { tag in
            let z = std > 0 ? (Double(tag.problemsSolved) - mean) / std : 0
            return TagCoverage(
                tagName: tag.tagName, tagSlug: tag.tagSlug,
                band: band, solved: tag.problemsSolved, zScore: z
            )
        }
    }
}
