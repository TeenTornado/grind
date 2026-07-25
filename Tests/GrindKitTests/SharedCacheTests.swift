import Foundation
import Testing
@testable import GrindKit

/// §5.2 — the app writes a snapshot, the widget reads it. Verified over an
/// in-memory SwiftData container so there's no filesystem or App Group needed.
@MainActor
struct SharedCacheTests {
    private func sampleSnapshot() -> GrindSnapshot {
        GrindSnapshot(
            username: "Sreeram_Kumar",
            currentStreak: 0,
            longestStreak: 212,
            solvedToday: false,
            urgency: "pending",
            hoursRemaining: 9,
            solved: ["All": 709, "Easy": 230, "Medium": 377, "Hard": 102],
            totals: ["All": 3999, "Easy": 900, "Medium": 2100, "Hard": 999],
            dailyTitle: "Number of Unique XOR Triplets II",
            dailySlug: "number-of-unique-xor-triplets-ii",
            dailyDifficulty: "Medium",
            dailySolved: false,
            refreshedAt: Date(timeIntervalSince1970: 1_785_000_000),
            submissionMap: [1_736_035_200: 4, 1_736_640_000: 8]
        )
    }

    @Test func roundTripsThroughSwiftData() throws {
        let cache = try SharedCache.inMemory()
        try cache.save(sampleSnapshot())

        let loaded = try #require(try cache.load())
        #expect(loaded == sampleSnapshot())
        #expect(loaded.solved("Hard") == 102)
        #expect(loaded.submissionMap[1_736_640_000] == 8)
    }

    @Test func keepsOnlyTheLatestSnapshot() throws {
        let cache = try SharedCache.inMemory()
        var first = sampleSnapshot()
        first.currentStreak = 5
        try cache.save(first)

        var second = sampleSnapshot()
        second.currentStreak = 6
        second.refreshedAt = first.refreshedAt.addingTimeInterval(60)
        try cache.save(second)

        let loaded = try #require(try cache.load())
        #expect(loaded.currentStreak == 6)
    }

    @Test func emptyCacheLoadsNil() throws {
        let cache = try SharedCache.inMemory()
        #expect(try cache.load() == nil)
    }

    @Test func nextMilestoneRoundsUpToFifty() {
        let snap = sampleSnapshot()
        #expect(snap.nextMilestone.target == 750)   // 709 → next 50 is 750
        #expect(snap.nextMilestone.solved == 709)
    }
}
