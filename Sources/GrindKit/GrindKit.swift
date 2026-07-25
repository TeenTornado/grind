import Foundation

/// Marker for the shared framework embedded in both the app and the widget.
/// Real surface area (Networking, Models, Store, Domain, UI) lands across M1–M6.
public enum GrindKit {
    /// Semantic version of the shared framework, surfaced in Settings/About.
    public static let version = "0.1.0-M0"
}
