import Foundation

/// How close the user is to losing today's daily / streak.
/// Drives the menu bar icon and notification copy. Thresholds are configurable
/// so the full `StreakEngine` (M2) can tune them without touching the UI.
public enum Urgency: String, Sendable, CaseIterable {
    case safe      // daily solved today
    case pending   // not solved, plenty of time left
    case urgent    // < 6h until local midnight
    case critical  // < 2h until local midnight
    case stale     // data is stale (last refresh too old / offline)
}

/// The menu bar's visual state. At M0 this is a small, fully-tested value type;
/// `StreakEngine` (M2) computes it from the submission calendar.
public struct StreakState: Sendable, Equatable {
    public let current: Int
    public let longest: Int
    public let solvedToday: Bool
    public let hoursRemaining: Int
    public let urgency: Urgency
    /// Days you'd forfeit if you miss today — drives notification copy
    /// ("about to drop a 47-day streak" beats "reminder"). §8.1.
    public let atRiskOfLosing: Int

    public init(
        current: Int,
        longest: Int,
        solvedToday: Bool,
        hoursRemaining: Int,
        urgency: Urgency,
        atRiskOfLosing: Int = 0
    ) {
        self.current = current
        self.longest = longest
        self.solvedToday = solvedToday
        self.hoursRemaining = hoursRemaining
        self.urgency = urgency
        self.atRiskOfLosing = atRiskOfLosing
    }

    /// Neutral placeholder used before the first refresh completes.
    public static let placeholder = StreakState(
        current: 0, longest: 0, solvedToday: false, hoursRemaining: 24, urgency: .pending
    )

    /// SF Symbol name for the menu bar icon. Rendered as a template image so it
    /// tints correctly in light/dark and under Reduce Transparency (§5.1).
    public var symbolName: String {
        switch urgency {
        case .safe: return "flame.fill"
        case .pending: return "flame"
        case .urgent, .critical: return "exclamationmark.triangle.fill"
        case .stale: return "wifi.slash"
        }
    }

    /// VoiceOver / tooltip description of the current state.
    public var accessibilityLabel: String {
        switch urgency {
        case .safe: return "Daily solved. \(current) day streak."
        case .pending: return "Daily not solved yet. \(hoursRemaining) hours left."
        case .urgent: return "Daily not solved. Under 6 hours left."
        case .critical: return "Daily not solved. Under 2 hours left — streak at risk."
        case .stale: return "Data is stale. Refresh to update."
        }
    }
}
