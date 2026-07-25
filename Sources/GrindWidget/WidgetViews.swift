import GrindKit
import SwiftUI
import WidgetKit

// MARK: - systemSmall — streak + solved ring + milestone arc

struct SmallWidget: View {
    let snapshot: GrindSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: snapshot.solvedToday ? "flame.fill" : "flame")
                    .foregroundStyle(.orange)
                Text("\(snapshot.currentStreak)")
                    .font(.system(.title, design: .rounded)).bold()
                Text("day").font(.caption2).foregroundStyle(.secondary)
                Spacer()
            }
            Spacer()
            let milestone = snapshot.nextMilestone
            Gauge(value: Double(milestone.solved), in: 0 ... Double(milestone.target)) {
                EmptyView()
            } currentValueLabel: {
                Text("\(milestone.solved)").font(.caption2).monospacedDigit()
            }
            .gaugeStyle(.accessoryLinearCapacity)
            .tint(.green)
            Text("\(milestone.target - milestone.solved) to \(milestone.target)")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(4)
    }
}

// MARK: - systemMedium — 17-week heatmap + E/M/H counts

struct MediumWidget: View {
    let snapshot: GrindSnapshot

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill").foregroundStyle(.orange)
                    Text("\(snapshot.currentStreak)").font(.title2).bold()
                }
                CountRow("Easy", snapshot.solved("Easy"), .green)
                CountRow("Med", snapshot.solved("Medium"), .yellow)
                CountRow("Hard", snapshot.solved("Hard"), .red)
            }
            .frame(width: 92, alignment: .leading)

            HeatmapView(model: heatmap(weeks: 17), fittingWidth: 205, spacing: 2)
        }
        .padding(4)
    }

    private func heatmap(weeks: Int) -> HeatmapModel {
        HeatmapBuilder.build(
            submissionMap: snapshot.submissionMap, weeks: weeks,
            today: .now, calendar: .current
        )
    }
}

// MARK: - systemLarge — 26-week heatmap + daily card

struct LargeWidget: View {
    let snapshot: GrindSnapshot
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "flame.fill").foregroundStyle(.orange)
                Text("\(snapshot.currentStreak) day streak").font(.headline)
                Spacer()
                Text("\(snapshot.solved("All")) solved")
                    .font(.subheadline).foregroundStyle(.secondary)
            }

            HeatmapView(
                model: HeatmapBuilder.build(
                    submissionMap: snapshot.submissionMap, weeks: 26,
                    today: now, calendar: .current
                ),
                fittingWidth: 330, spacing: 3
            )

            Divider()

            if !snapshot.dailyTitle.isEmpty {
                Link(destination: snapshot.dailyURL ?? placeholderURL) {
                    HStack {
                        Image(systemName: snapshot.dailySolved
                            ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(snapshot.dailySolved ? .green : .secondary)
                        VStack(alignment: .leading) {
                            Text("Daily").font(.caption2).foregroundStyle(.secondary)
                            Text(snapshot.dailyTitle).font(.callout).lineLimit(1)
                        }
                        Spacer()
                        Text(snapshot.dailyDifficulty).font(.caption2).bold()
                    }
                }
            }

            if let start = snapshot.nextContestStart, !snapshot.nextContestTitle.isEmpty {
                HStack {
                    Image(systemName: "trophy.fill").foregroundStyle(.orange)
                    Text(snapshot.nextContestTitle).font(.caption2).lineLimit(1)
                    Spacer()
                    Text(start, format: .relative(presentation: .named))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .padding(6)
    }

    private var placeholderURL: URL {
        URL(string: "https://leetcode.com") ?? URL(fileURLWithPath: "/")
    }
}

// MARK: - Shared

private struct CountRow: View {
    let label: String
    let count: Int
    let color: Color
    init(_ label: String, _ count: Int, _ color: Color) {
        self.label = label
        self.count = count
        self.color = color
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Spacer()
            Text("\(count)").font(.caption).monospacedDigit().bold()
        }
    }
}
