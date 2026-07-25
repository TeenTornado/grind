import SwiftUI

/// How the heatmap colors its cells.
public enum HeatmapStyle: String, Sendable, CaseIterable {
    /// Quantile buckets over the visible window, tinted to the chosen color.
    case grind
    /// LeetCode's fixed-level green palette — matches leetcode.com exactly.
    case leetcode
}

/// GitHub-style contribution heatmap, drawn with a hand-rolled `Canvas` (§2).
/// The grid math lives in `HeatmapBuilder` (pure + tested); this view only
/// paints it, colors by quantile bucket, and handles hover/accessibility.
public struct HeatmapView: View {
    private let model: HeatmapModel
    private let thresholds: [Int]
    private let cell: CGFloat
    private let spacing: CGFloat
    private let tint: Color
    private let style: HeatmapStyle

    @State private var hovered: HeatmapCell?

    public init(
        model: HeatmapModel,
        cell: CGFloat = 11,
        spacing: CGFloat = 3,
        tint: Color = .green,
        style: HeatmapStyle = .grind
    ) {
        self.model = model
        self.cell = cell
        self.spacing = spacing
        self.tint = tint
        self.style = style
        let counts = model.columns.flatMap { $0.cells.map(\.count) }
        thresholds = HeatmapPalette.thresholds(for: counts)
    }

    /// Fit the whole grid into `width` by sizing cells to the column count, so
    /// the heatmap never overflows its container (popover / widget) regardless
    /// of the selected week range.
    public init(
        model: HeatmapModel,
        fittingWidth: CGFloat,
        spacing: CGFloat = 2,
        tint: Color = .green,
        style: HeatmapStyle = .grind
    ) {
        let columns = max(1, model.columns.count)
        let cell = max(3, (fittingWidth - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        self.init(model: model, cell: cell, spacing: spacing, tint: tint, style: style)
    }

    private var step: CGFloat { cell + spacing }
    private let labelStrip: CGFloat = 14

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            canvas
            if let hovered {
                Text(tooltip(for: hovered))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var canvas: some View {
        Canvas { context, _ in
            // Month labels.
            for label in model.monthLabels {
                let x = CGFloat(label.column) * step
                context.draw(
                    Text(label.text).font(.system(size: 9)).foregroundStyle(.secondary),
                    at: CGPoint(x: x + cell / 2, y: labelStrip / 2),
                    anchor: .center
                )
            }
            // Day cells.
            for (col, column) in model.columns.enumerated() {
                for (row, dayCell) in column.cells.enumerated() {
                    let rect = CGRect(
                        x: CGFloat(col) * step,
                        y: labelStrip + CGFloat(row) * step,
                        width: cell, height: cell
                    )
                    let path = Path(roundedRect: rect, cornerRadius: 2)
                    context.fill(path, with: .color(color(for: dayCell)))
                }
            }
        }
        .frame(
            // Exact content width (no trailing spacing) so it never overflows.
            width: max(0, CGFloat(model.columns.count) * step - spacing),
            height: labelStrip + 7 * step - spacing
        )
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case let .active(location): hovered = cellAt(location)
            case .ended: hovered = nil
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Submission heatmap")
        .accessibilityChildren { accessibilityGrid }
    }

    /// Clear per-cell overlay carrying the accessibility labels (§6).
    private var accessibilityGrid: some View {
        ForEach(Array(model.columns.enumerated()), id: \.offset) { col, column in
            ForEach(Array(column.cells.enumerated()), id: \.offset) { row, dayCell in
                Rectangle()
                    .fill(.clear)
                    .frame(width: cell, height: cell)
                    .position(
                        x: CGFloat(col) * step + cell / 2,
                        y: labelStrip + CGFloat(row) * step + cell / 2
                    )
                    .accessibilityLabel(dayCell.isFuture ? "" : tooltip(for: dayCell))
            }
        }
    }

    private func color(for cell: HeatmapCell) -> Color {
        if cell.isFuture { return .clear }
        switch style {
        case .leetcode:
            return LeetCodeColors.color(cell.count)
        case .grind:
            let bucket = HeatmapPalette.bucket(cell.count, thresholds: thresholds)
            switch bucket {
            case 0: return Color.secondary.opacity(0.12)
            case 1: return tint.opacity(0.30)
            case 2: return tint.opacity(0.50)
            case 3: return tint.opacity(0.75)
            default: return tint
            }
        }
    }


    private func cellAt(_ point: CGPoint) -> HeatmapCell? {
        let col = Int(point.x / step)
        let row = Int((point.y - labelStrip) / step)
        guard row >= 0, row < 7, col >= 0, col < model.columns.count else { return nil }
        let cell = model.columns[col].cells[row]
        return cell.isFuture ? nil : cell
    }

    private func tooltip(for cell: HeatmapCell) -> String {
        let n = cell.count
        let noun = n == 1 ? "submission" : "submissions"
        return "\(n) \(noun) on \(Self.dateFormatter.string(from: cell.date))"
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d MMMM"
        return f
    }()
}

/// LeetCode's dark-mode green ramp: empty gray → bright lime (levels 0…4).
enum LeetCodeColors {
    static let palette: [Color] = [
        Color(red: 0.19, green: 0.19, blue: 0.20), // 0 empty
        Color(red: 0.20, green: 0.42, blue: 0.28), // 1
        Color(red: 0.24, green: 0.60, blue: 0.35), // 2
        Color(red: 0.33, green: 0.78, blue: 0.45), // 3
        Color(red: 0.44, green: 0.92, blue: 0.55), // 4 hottest
    ]

    static func color(_ count: Int) -> Color {
        palette[HeatmapPalette.leetcodeLevel(count)]
    }
}

/// The exact leetcode.com heatmap: each month is its own 7-row block, with the
/// 1st placed at its weekday, blank padding for partial weeks, and a visible gap
/// between months. Fixed cell size (a "slider" via a horizontal ScrollView).
public struct LeetCodeHeatmapView: View {
    private let months: [HeatmapMonth]
    private let cell: CGFloat
    private let spacing: CGFloat
    private let monthGap: CGFloat

    public init(
        months: [HeatmapMonth],
        cell: CGFloat = 11,
        spacing: CGFloat = 3,
        monthGap: CGFloat = 12
    ) {
        self.months = months
        self.cell = cell
        self.spacing = spacing
        self.monthGap = monthGap
    }

    private var step: CGFloat { cell + spacing }
    private var gridHeight: CGFloat { 7 * step - spacing }
    private let labelStrip: CGFloat = 16

    private func monthWidth(_ month: HeatmapMonth) -> CGFloat {
        max(0, CGFloat(month.columns.count) * step - spacing)
    }

    private var totalWidth: CGFloat {
        guard !months.isEmpty else { return 0 }
        return months.reduce(0) { $0 + monthWidth($1) + monthGap } - monthGap
    }

    public var body: some View {
        Canvas { context, _ in
            var x: CGFloat = 0
            for month in months {
                for (columnIndex, column) in month.columns.enumerated() {
                    for (rowIndex, dayCell) in column.enumerated() where !dayCell.isPadding {
                        let rect = CGRect(
                            x: x + CGFloat(columnIndex) * step,
                            y: CGFloat(rowIndex) * step,
                            width: cell, height: cell
                        )
                        context.fill(
                            Path(roundedRect: rect, cornerRadius: 2),
                            with: .color(LeetCodeColors.color(dayCell.count))
                        )
                    }
                }
                let width = monthWidth(month)
                context.draw(
                    Text(month.label).font(.system(size: 9)).foregroundStyle(.secondary),
                    at: CGPoint(x: x + width / 2, y: gridHeight + labelStrip / 2),
                    anchor: .center
                )
                x += width + monthGap
            }
        }
        .frame(width: max(0, totalWidth), height: gridHeight + labelStrip)
        .accessibilityLabel("LeetCode-style submission heatmap, \(months.count) months")
    }
}
