import GrindKit
import SwiftUI
import WidgetKit

/// Grind's desktop + Notification Center widgets. The timeline **only reads**
/// the SwiftData cache the app writes (§5.2); it never touches the network.
@main
struct GrindWidgetBundle: WidgetBundle {
    var body: some Widget {
        GrindStreakWidget()
    }
}

// MARK: - Timeline

struct GrindEntry: TimelineEntry {
    let date: Date
    let snapshot: GrindSnapshot?
}

struct GrindProvider: TimelineProvider {
    private func loadSnapshot() -> GrindSnapshot? {
        (try? SharedCache()).flatMap { try? $0.load() }
    }

    func placeholder(in _: Context) -> GrindEntry {
        GrindEntry(date: .now, snapshot: nil)
    }

    func getSnapshot(in _: Context, completion: @escaping (GrindEntry) -> Void) {
        completion(GrindEntry(date: .now, snapshot: loadSnapshot()))
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<GrindEntry>) -> Void) {
        let snapshot = loadSnapshot()
        let now = Date.now
        var dates: [Date] = []

        // Next three quarter-hours so the "stale" state and relative time update…
        let cal = Calendar.current
        for step in 1 ... 3 {
            if let d = cal.date(byAdding: .minute, value: 15 * step, to: now) {
                dates.append(d)
            }
        }
        // …plus local midnight, so the streak state flips exactly at day rollover.
        if let midnight = cal.nextDate(
            after: now, matching: DateComponents(hour: 0, minute: 0),
            matchingPolicy: .nextTime
        ) {
            dates.append(midnight)
        }

        let entries = ([now] + dates).map { GrindEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - Widget configuration

struct GrindStreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GrindStreak", provider: GrindProvider()) { entry in
            GrindWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Grind")
        .description("Your LeetCode streak, solved counts, heatmap and daily.")
        // Note: the accessory families (accessoryRectangular etc.) are
        // iOS/watchOS-only; on macOS the system families serve Notification
        // Center too, so we ship the three system sizes.
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Family router

struct GrindWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GrindEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            switch family {
            case .systemSmall: SmallWidget(snapshot: snapshot)
            case .systemMedium: MediumWidget(snapshot: snapshot)
            case .systemLarge: LargeWidget(snapshot: snapshot, now: entry.date)
            default: SmallWidget(snapshot: snapshot)
            }
        } else {
            ConnectPrompt()
        }
    }
}

/// Shown until the app has run at least once (§5.2).
private struct ConnectPrompt: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "flame.fill").font(.title).foregroundStyle(.orange)
            Text("Open Grind and enter your username")
                .font(.caption2).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(8)
    }
}
