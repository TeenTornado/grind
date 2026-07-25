import Testing
@testable import GrindKit

/// M0 smoke tests: prove the framework links, `make test` runs, and the icon
/// mapping (§5.1) is locked before any UI depends on it. The heavy suites
/// (StreakEngine, HeatmapView, TagAnalyzer…) arrive at M2+.
struct StreakStateTests {
    @Test func versionIsExposed() {
        #expect(GrindKit.version.hasPrefix("0.1.0"))
    }

    @Test func placeholderIsPending() {
        #expect(StreakState.placeholder.urgency == .pending)
        #expect(StreakState.placeholder.current == 0)
    }

    @Test(arguments: [
        (Urgency.safe, "flame.fill"),
        (Urgency.pending, "flame"),
        (Urgency.urgent, "exclamationmark.triangle.fill"),
        (Urgency.critical, "exclamationmark.triangle.fill"),
        (Urgency.stale, "wifi.slash"),
    ])
    func symbolMapping(urgency: Urgency, expected: String) {
        let state = StreakState(
            current: 5, longest: 10, solvedToday: urgency == .safe,
            hoursRemaining: 3, urgency: urgency
        )
        #expect(state.symbolName == expected)
    }

    @Test func everyUrgencyHasAnAccessibilityLabel() {
        for urgency in Urgency.allCases {
            let state = StreakState(
                current: 1, longest: 1, solvedToday: false,
                hoursRemaining: 1, urgency: urgency
            )
            #expect(!state.accessibilityLabel.isEmpty)
        }
    }
}
