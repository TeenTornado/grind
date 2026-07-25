import Foundation
import Observation
import OSLog
import WidgetKit

/// Orchestrates a refresh: fetches the fast queries concurrently, then folds
/// them through `StreakEngine` and `HeatmapBuilder` into view-ready state.
///
/// `@MainActor` + `@Observable` so SwiftUI observes it directly; all network
/// happens inside `async` methods off the main thread via `URLSession`.
@MainActor
@Observable
public final class ProfileStore {
    public enum Phase: Sendable, Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    public private(set) var phase: Phase = .idle
    public private(set) var username: String?

    public private(set) var streak: StreakState = .placeholder
    public private(set) var matchedUser: MatchedUser?
    public private(set) var totals: [DifficultyCount] = []
    public private(set) var daily: DailyChallenge?
    public private(set) var solvedDailyToday = false
    public private(set) var heatmap: HeatmapModel?
    public private(set) var leetcodeMonths: [HeatmapMonth]?
    public private(set) var lastRefreshed: Date?

    // M5 — weak tags + recommendation
    public private(set) var weakTags: [TagCoverage] = []
    public private(set) var recommendation: ProblemSummary?

    // M6 — contest
    public private(set) var contestRanking: ContestRanking?
    public private(set) var ratingSignal: RatingSignal?
    public private(set) var nextContest: UpcomingContest?
    public private(set) var lastRatingDelta: Double?

    private let client: GraphQLClient
    private let engine = StreakEngine()
    private let tagAnalyzer = TagAnalyzer()
    private let ratingProjector = RatingProjector()
    private let notifications = NotificationScheduler()
    private let calendar: Calendar
    private let heatmapWeeks: Int
    private var backgroundStarted = false
    private let cache = try? SharedCache()
    private static let log = Logger(subsystem: "com.grind", category: "store")

    /// Slugs of the last 30 recommendations, to avoid repeats (§8.3).
    private var recentRecommendations: [String] {
        get { UserDefaults.standard.stringArray(forKey: "recentRecommendations") ?? [] }
        set {
            UserDefaults.standard.set(Array(newValue.suffix(30)), forKey: "recentRecommendations")
        }
    }

    private var includePremium: Bool {
        UserDefaults.standard.bool(forKey: "includePremium")
    }

    public init(
        client: GraphQLClient = GraphQLClient(cookieProvider: { Keychain.sessionCookie() }),
        calendar: Calendar = .current,
        heatmapWeeks: Int = 26
    ) {
        self.client = client
        self.calendar = calendar
        self.heatmapWeeks = heatmapWeeks
    }

    /// The icon state, downgraded to `.stale` when data is too old (§5.1).
    public var iconState: StreakState {
        guard let lastRefreshed else { return streak }
        if Date.now.timeIntervalSince(lastRefreshed) > 2 * 3600 {
            return StreakState(
                current: streak.current, longest: streak.longest,
                solvedToday: streak.solvedToday, hoursRemaining: streak.hoursRemaining,
                urgency: .stale, atRiskOfLosing: streak.atRiskOfLosing
            )
        }
        return streak
    }

    public func setUsername(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != username else { return }
        username = trimmed.isEmpty ? nil : trimmed
        // Invalidate the previous user's data.
        matchedUser = nil
        heatmap = nil
        leetcodeMonths = nil
        daily = nil
        weakTags = []
        recommendation = nil
        contestRanking = nil
        ratingSignal = nil
        nextContest = nil
        lastRatingDelta = nil
        lastRefreshed = nil
        phase = .idle
    }

    /// Refresh only if the cache is older than `maxAge` (§7 foreground policy).
    public func refreshIfStale(maxAge: TimeInterval = 120) async {
        if let lastRefreshed, Date.now.timeIntervalSince(lastRefreshed) < maxAge { return }
        await refresh()
    }

    /// Initial refresh + background loop (§7: every 15 min while running).
    /// Idempotent — safe to attach to the always-present menu bar label.
    public func startBackgroundRefresh(interval: TimeInterval = 900) async {
        guard !backgroundStarted else { return }
        backgroundStarted = true
        await refresh()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(interval))
            await refresh()
        }
    }

    /// Full refresh of the fast queries (§4.1–4.4). Fires concurrently, capped
    /// at four in flight (§7).
    public func refresh() async {
        guard let username else { return }
        phase = .loading

        let currentYear = calendar.component(.year, from: .now)

        do {
            async let profile = client.userProfile(username: username)
            async let calThis = client.userCalendar(username: username, year: currentYear)
            async let calPrev = client.userCalendar(username: username, year: currentYear - 1)
            async let dailyFetch = client.dailyQuestion()
            async let contestFetch = client.contest(username: username)
            async let upcomingFetch = client.upcomingContests()
            let recent = try await client.recentAcceptedSubmissions(username: username, limit: 20)

            let profileData = try await profile
            let dailyData = try await dailyFetch
            let contestData = try await contestFetch
            let upcomingData = try await upcomingFetch
            let thisMap = try await calThis.matchedUser?.userCalendar.submissionMap() ?? [:]
            let prevMap = try await calPrev.matchedUser?.userCalendar.submissionMap() ?? [:]
            let merged = HeatmapBuilder.merge([prevMap, thisMap])

            matchedUser = profileData.matchedUser
            totals = profileData.allQuestionsCount
            daily = dailyData.activeDailyCodingChallengeQuestion
            streak = engine.state(from: merged)
            let weeksSetting = UserDefaults.standard.integer(forKey: "heatmapWeeks")
            let weeks = [13, 26, 52].contains(weeksSetting) ? weeksSetting : heatmapWeeks
            heatmap = HeatmapBuilder.build(
                submissionMap: merged, weeks: weeks, today: .now, calendar: calendar
            )
            // LeetCode style: month-block layout over the past year (Sunday-first,
            // like leetcode.com). Built only when that style is selected.
            if UserDefaults.standard.string(forKey: "heatmapStyle") == "leetcode" {
                var sundayFirst = calendar
                sundayFirst.firstWeekday = 1
                leetcodeMonths = HeatmapBuilder.monthBlocks(
                    submissionMap: merged, monthsBack: 12, today: .now, calendar: sundayFirst
                )
            } else {
                leetcodeMonths = nil
            }
            solvedDailyToday = Self.didSolveDaily(
                dailyData.activeDailyCodingChallengeQuestion,
                in: recent.recentAcSubmissionList,
                calendar: calendar
            )

            // M5 — weak tags
            if let counts = profileData.matchedUser?.tagProblemCounts {
                weakTags = tagAnalyzer.weakest(counts, limit: 5)
            }

            // M6 — contest rating + projection + next contest
            applyContest(contestData, upcoming: upcomingData)

            lastRefreshed = .now
            phase = .loaded
            persistSnapshot(merged: merged)

            // M5 — recommendation (depends on weak tags; separate query)
            await refreshRecommendation()

            // M7 — reconcile notifications with the new state (§9)
            await syncNotifications()
            Self.log.notice("""
            refreshed \(username, privacy: .public): \
            streak=\(self.streak.current) longest=\(self.streak.longest) \
            solvedDaily=\(self.solvedDailyToday) cols=\(self.heatmap?.columns.count ?? 0) \
            solved=\(self.matchedUser?.submitStats.acCount(for: "All") ?? -1)
            """)
        } catch {
            phase = .failed(Self.describe(error))
            Self.log.error("refresh failed for \(username, privacy: .public): \(String(describing: error), privacy: .public)")
        }
    }

    /// Fold contest data into rating, projection, delta, and the next contest.
    private func applyContest(_ data: ContestData, upcoming: UpcomingContestsData) {
        let previousRating = contestRanking?.rating
        contestRanking = data.userContestRanking
        if let previousRating, let now = data.userContestRanking?.rating, now != previousRating {
            lastRatingDelta = now - previousRating
        }
        ratingSignal = ratingProjector.project(
            history: data.userContestRankingHistory ?? [],
            attendedCount: data.userContestRanking?.attendedContestsCount ?? 0
        )
        nextContest = upcoming.upcomingContests
            .filter { $0.startDate > .now }
            .min { $0.startTime < $1.startTime }
    }

    /// Fetch a fresh recommendation for the current weak tags (§8.3).
    public func refreshRecommendation() async {
        guard let user = matchedUser, !weakTags.isEmpty else { return }
        let recommender = Recommender(client: client)
        do {
            let pick = try await recommender.recommend(
                weakTags: weakTags,
                totalSolved: user.submitStats.acCount(for: "All") ?? 0,
                mediumSolved: user.submitStats.acCount(for: "Medium") ?? 0,
                hardSolved: user.submitStats.acCount(for: "Hard") ?? 0,
                recentlyShown: Set(recentRecommendations),
                includePaid: includePremium
            )
            if let pick {
                recommendation = pick
                recentRecommendations.append(pick.titleSlug)
            }
        } catch {
            Self.log.error("recommendation failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Reroll the "Next up" pick (§5.1 refresh arrow).
    public func rerollRecommendation() async {
        await refreshRecommendation()
    }

    /// Request notification permission (§9 — from onboarding, not the widget).
    public func requestNotificationAuthorization() async {
        _ = await notifications.requestAuthorization()
    }

    /// Clear the shared cache and recommendation history (Settings → Reset cache).
    public func resetCache() {
        try? cache?.clear()
        UserDefaults.standard.removeObject(forKey: "recentRecommendations")
        recommendation = nil
    }

    /// Reconcile daily nudges + one-shot event notifications with current state.
    private func syncNotifications() async {
        await notifications.syncDaily(
            solvedDaily: solvedDailyToday,
            currentStreak: streak.current,
            atRiskOfLosing: streak.atRiskOfLosing,
            dailyURL: daily?.question.url
        )
        if let delta = lastRatingDelta, let rating = contestRanking?.rating {
            await notifications.notifyRatingChange(delta: Int(delta), newRating: Int(rating))
            lastRatingDelta = nil // one-shot
        }
        if let next = nextContest {
            await notifications.scheduleContestReminder(
                title: next.title, startsAt: next.startDate,
                url: URL(string: "https://leetcode.com/contest/\(next.titleSlug)/")
            )
        }
    }

    /// Write the read-model to the shared cache and nudge the widget (§5.2/§7).
    private func persistSnapshot(merged: [Int: Int]) {
        guard let username, let user = matchedUser else { return }
        let solved = Dictionary(
            uniqueKeysWithValues: user.submitStats.acSubmissionNum.map { ($0.difficulty, $0.count) }
        )
        let totalsMap = Dictionary(uniqueKeysWithValues: totals.map { ($0.difficulty, $0.count) })
        let snapshot = GrindSnapshot(
            username: username,
            currentStreak: streak.current,
            longestStreak: streak.longest,
            solvedToday: streak.solvedToday,
            urgency: streak.urgency.rawValue,
            hoursRemaining: streak.hoursRemaining,
            solved: solved,
            totals: totalsMap,
            dailyTitle: daily?.question.title ?? "",
            dailySlug: daily?.question.titleSlug ?? "",
            dailyDifficulty: daily?.question.difficulty ?? "",
            dailySolved: solvedDailyToday,
            refreshedAt: lastRefreshed ?? .now,
            submissionMap: merged,
            contestRating: Int(contestRanking?.rating ?? 0),
            nextContestTitle: nextContest?.title ?? "",
            nextContestStart: nextContest?.startDate
        )
        do {
            try cache?.save(snapshot)
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            Self.log.error("cache save failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// True when the daily's slug appears in recent AC with a timestamp on or
    /// after the start of today (§5.1).
    static func didSolveDaily(
        _ daily: DailyChallenge,
        in recent: [RecentSubmission],
        calendar: Calendar
    ) -> Bool {
        let startOfToday = calendar.startOfDay(for: .now)
        return recent.contains { sub in
            guard sub.titleSlug == daily.question.titleSlug, let date = sub.date else { return false }
            return date >= startOfToday
        }
    }

    private static func describe(_ error: any Error) -> String {
        switch error {
        case let GraphQLClientError.httpStatus(code): "Server error (\(code))"
        case GraphQLClientError.graphQLErrors: "LeetCode rejected the request"
        case is URLError: "No connection"
        default: "Couldn't refresh"
        }
    }
}
