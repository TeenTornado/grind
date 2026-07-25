import GrindKit
import SwiftUI

/// The menu bar popover: onboarding until a username is set, then the live
/// coaching stack — streak header, solved rings, daily, Next-up, weak tags,
/// heatmap, contest strip, footer (§5.1).
struct MenuBarContentView: View {
    @Bindable var store: ProfileStore
    @AppStorage("username") private var username = ""
    @AppStorage("theme") private var theme = "system"
    @AppStorage("heatmapTint") private var heatmapTint = "green"
    @AppStorage("heatmapStyle") private var heatmapStyle = "grind"
    @AppStorage("heatmapWeeks") private var heatmapWeeks = 26

    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Group {
            if username.isEmpty {
                OnboardingView(username: $username) { start($0) }
            } else {
                loadedBody
            }
        }
        .frame(width: 340)
        .preferredColorScheme(colorScheme)
        .task(id: username) {
            guard !username.isEmpty else { return }
            if store.username == nil { store.setUsername(username) }
            await store.refreshIfStale()
        }
    }

    private var colorScheme: ColorScheme? {
        switch theme {
        case "light": .light
        case "dark": .dark
        default: nil
        }
    }

    private var tintColor: Color {
        switch heatmapTint {
        case "github": Color(red: 0.22, green: 0.66, blue: 0.33)
        case "mono": .primary
        case "accent": .accentColor
        default: .green
        }
    }

    private func start(_ name: String) {
        username = name
        store.setUsername(name)
        Task { await store.requestNotificationAuthorization() }
    }

    @ViewBuilder
    private var loadedBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            StreakHeader(streak: store.iconState, username: username)

            if store.matchedUser == nil, store.phase == .loading {
                ProgressView("Loading \(username)…")
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            } else if case let .failed(message) = store.phase {
                errorRow(message)
            }

            if let user = store.matchedUser {
                SolvedRings(stats: user.submitStats, totals: store.totals)
            }

            if let daily = store.daily {
                DailyCard(daily: daily, solved: store.solvedDailyToday)
            }

            if let recommendation = store.recommendation {
                NextUpCard(problem: recommendation) {
                    Task { await store.rerollRecommendation() }
                }
            }

            if !store.weakTags.isEmpty {
                WeakTagsRow(tags: store.weakTags)
            }

            if let heatmap = store.heatmap {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel(heatmapStyle == "leetcode" ? "Activity · LeetCode" : "Activity")
                    if heatmapStyle == "leetcode", let months = store.leetcodeMonths {
                        // Exact leetcode.com layout: month blocks with gaps,
                        // scrollable across the year, anchored to the latest month.
                        ScrollView(.horizontal, showsIndicators: false) {
                            LeetCodeHeatmapView(months: months)
                        }
                        .defaultScrollAnchor(.trailing)
                    } else {
                        // 340 popover − 16pt padding each side = 308pt of content.
                        HeatmapView(model: heatmap, fittingWidth: 308, tint: tintColor)
                    }
                }
                // Rebuild the grid when the style/range changes (LeetCode style
                // switches to a full-year model).
                .onChange(of: heatmapStyle) { Task { await store.refresh() } }
                .onChange(of: heatmapWeeks) { Task { await store.refresh() } }
            }

            if store.contestRanking != nil || store.nextContest != nil {
                ContestStrip(
                    ranking: store.contestRanking,
                    signal: store.ratingSignal,
                    delta: store.lastRatingDelta,
                    next: store.nextContest
                )
            }

            footer
        }
        .padding(16)
    }

    private func errorRow(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(message).font(.callout)
            Spacer()
            Button("Retry") { Task { await store.refresh() } }
                .controlSize(.small)
        }
        .padding(10)
        .background(.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let last = store.lastRefreshed {
                Label {
                    Text("Updated \(last, format: .relative(presentation: .named))")
                } icon: {
                    Image(systemName: "clock")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Button { Task { await store.refresh() } } label: {
                Image(systemName: "arrow.clockwise")
            }
            .keyboardShortcut("r").help("Refresh (⌘R)")

            Button { openSettings() } label: { Image(systemName: "gearshape") }
                .keyboardShortcut(",").help("Settings (⌘,)")

            Button { NSApplication.shared.terminate(nil) } label: {
                Image(systemName: "power")
            }
            .keyboardShortcut("q").help("Quit (⌘Q)")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .padding(.top, 2)
    }
}

// MARK: - Shared building blocks

/// Small uppercase section label.
private struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.caption2).fontWeight(.semibold)
            .tracking(0.6)
            .foregroundStyle(.tertiary)
    }
}

private extension View {
    /// Consistent card chrome for the daily / next-up / contest blocks.
    func grindCard(tint: Color = .clear) -> some View {
        padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(tint == .clear ? AnyShapeStyle(.quaternary.opacity(0.6))
                        : AnyShapeStyle(tint.opacity(0.12)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.white.opacity(0.05))
            )
    }
}

// MARK: - Onboarding

private struct OnboardingView: View {
    @Binding var username: String
    let onStart: (String) -> Void
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "flame.fill")
                    .font(.title).foregroundStyle(.orange)
                Text("Welcome to Grind").font(.title3).bold()
            }
            Text("Enter your LeetCode username to begin. No login needed.")
                .font(.callout).foregroundStyle(.secondary)
            TextField("username", text: $draft)
                .textFieldStyle(.roundedBorder)
                .onSubmit(begin)
            Button("Start", action: begin)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(20)
    }

    private func begin() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onStart(trimmed)
    }
}

// MARK: - Streak header

private struct StreakHeader: View {
    let streak: StreakState
    let username: String

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(iconTint.opacity(0.15))
                    .frame(width: 46, height: 46)
                Image(systemName: streak.symbolName)
                    .font(.title2).foregroundStyle(iconTint)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(streak.current)")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                    Text("day streak").font(.subheadline).foregroundStyle(.secondary)
                }
                Text("@\(username) · longest \(streak.longest)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !streak.solvedToday, streak.urgency != .stale {
                VStack(spacing: 1) {
                    Text("\(streak.hoursRemaining)h")
                        .font(.callout).bold().monospacedDigit()
                    Text("left").font(.caption2)
                }
                .foregroundStyle(streak.urgency == .critical ? .red : .orange)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background((streak.urgency == .critical ? Color.red : .orange).opacity(0.15),
                            in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var iconTint: Color {
        switch streak.urgency {
        case .stale: .secondary
        case .critical, .urgent: .red
        default: .orange
        }
    }
}

// MARK: - Solved rings

private struct SolvedRings: View {
    let stats: SubmitStats
    let totals: [DifficultyCount]

    private func total(_ difficulty: String) -> Int {
        totals.first { $0.difficulty == difficulty }?.count ?? 0
    }

    var body: some View {
        HStack(spacing: 10) {
            ring("Easy", stats.acCount(for: "Easy") ?? 0, total("Easy"),
                 Color(red: 0.0, green: 0.72, blue: 0.5))
            ring("Medium", stats.acCount(for: "Medium") ?? 0, total("Medium"),
                 Color(red: 1.0, green: 0.7, blue: 0.0))
            ring("Hard", stats.acCount(for: "Hard") ?? 0, total("Hard"),
                 Color(red: 0.94, green: 0.28, blue: 0.29))
        }
        .frame(maxWidth: .infinity)
    }

    private func ring(_ label: String, _ solved: Int, _ total: Int, _ color: Color) -> some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(color.opacity(0.18), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: total > 0 ? min(1, Double(solved) / Double(total)) : 0)
                    .stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(solved)").font(.callout).bold().monospacedDigit()
            }
            .frame(width: 54, height: 54)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Daily card

private struct DailyCard: View {
    let daily: DailyChallenge
    let solved: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabelInline("Today's Daily")
                Spacer()
                if solved {
                    Label("Done", systemImage: "checkmark.circle.fill")
                        .font(.caption2).foregroundStyle(.green)
                }
            }
            Text(daily.question.title).font(.callout).fontWeight(.medium).lineLimit(2)
            HStack {
                DifficultyPill(daily.question.difficulty)
                Text(String(format: "%.0f%% accepted", daily.question.acRate))
                    .font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button {
                    if let url = daily.question.url { NSWorkspace.shared.open(url) }
                } label: {
                    Text(solved ? "Review" : "Open")
                }
                .buttonStyle(.bordered).controlSize(.small)
                .keyboardShortcut("d")
            }
        }
        .grindCard()
    }
}

// MARK: - Next up (recommendation)

private struct NextUpCard: View {
    let problem: ProblemSummary
    let onReroll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Next up", systemImage: "target")
                    .font(.caption2).fontWeight(.semibold)
                    .foregroundStyle(.tint)
                Spacer()
                Button(action: onReroll) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.borderless).controlSize(.small).help("Reroll")
            }
            Text(problem.title).font(.callout).fontWeight(.medium).lineLimit(2)
            HStack {
                DifficultyPill(problem.difficulty)
                if let tag = problem.topicTags.first {
                    Text(tag.name).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Solve") {
                    if let url = problem.url { NSWorkspace.shared.open(url) }
                }
                .buttonStyle(.borderedProminent).controlSize(.small)
                .keyboardShortcut("n")
            }
        }
        .grindCard(tint: .accentColor)
    }
}

// MARK: - Weak tags

private struct WeakTagsRow: View {
    let tags: [TagCoverage]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabelInline("Weak tags")
            FlowRow(spacing: 6) {
                ForEach(tags.prefix(5)) { tag in
                    Text(tag.tagName)
                        .font(.caption2).fontWeight(.medium)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.orange.opacity(0.15), in: Capsule())
                        .foregroundStyle(.orange)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Minimal wrapping row so tag chips flow onto a second line if needed.
private struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX; y += rowHeight + spacing; rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Contest strip

private struct ContestStrip: View {
    let ranking: ContestRanking?
    let signal: RatingSignal?
    let delta: Double?
    let next: UpcomingContest?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                if let ranking {
                    Image(systemName: "trophy.fill").foregroundStyle(.orange).font(.caption)
                    Text("\(Int(ranking.rating))")
                        .font(.title3).fontWeight(.semibold).monospacedDigit()
                    if let delta, delta != 0 {
                        Text(delta > 0 ? "+\(Int(delta))" : "\(Int(delta))")
                            .font(.caption).bold()
                            .foregroundStyle(delta > 0 ? .green : .red)
                    }
                }
                Spacer()
                if let next {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(next.title).font(.caption2).lineLimit(1)
                        Text(next.startDate, format: .relative(presentation: .named))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            projectionLine
        }
        .grindCard(tint: .orange)
    }

    @ViewBuilder
    private var projectionLine: some View {
        switch signal {
        case let .projection(p):
            if let eta = p.contestsToThreshold {
                Text("~\(eta) contests to \(p.nextThreshold)  ·  R²=\(p.rSquared, specifier: "%.2f")")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("Trend flat — holding at \(Int(p.currentRating))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        case let .notEnoughSignal(reason):
            Text(reason).font(.caption2).foregroundStyle(.secondary)
        case .none:
            EmptyView()
        }
    }
}

// MARK: - Small shared views

private struct SectionLabelInline: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.caption2).fontWeight(.semibold)
            .tracking(0.6).foregroundStyle(.tertiary)
    }
}

private struct DifficultyPill: View {
    let difficulty: String
    init(_ difficulty: String) { self.difficulty = difficulty }

    private var color: Color {
        switch difficulty {
        case "Easy": Color(red: 0.0, green: 0.72, blue: 0.5)
        case "Medium": Color(red: 1.0, green: 0.7, blue: 0.0)
        default: Color(red: 0.94, green: 0.28, blue: 0.29)
        }
    }

    var body: some View {
        Text(difficulty)
            .font(.caption2).bold()
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}
