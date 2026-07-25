import Foundation
import Testing
@testable import GrindKit

/// §4 contract: every query decodes from its recorded fixture. These run
/// against real responses for `Sreeram_Kumar`, so a schema drift fails here
/// (loudly) instead of silently emptying the UI.
struct DTODecodingTests {

    // MARK: §4.1 userProfile
    @Test func decodesUserProfile() throws {
        let data = try Fixture.decode("userProfile", as: UserProfileData.self)
        let user = try #require(data.matchedUser)
        #expect(user.username == "Sreeram_Kumar")
        #expect(user.profile.ranking > 0)
        // The "All" bucket is the real solved total.
        #expect(user.submitStats.acCount(for: "All") == 709)
        #expect(user.submitStats.acCount(for: "Hard") == 102)
        // Total problems available (ring denominators).
        #expect(data.allQuestionsCount.contains { $0.difficulty == "All" && $0.count > 3000 })
        // Tag distribution is the TagAnalyzer input.
        #expect(!user.tagProblemCounts.all.isEmpty)
    }

    // MARK: §4.2 userCalendar — and the critical double-decode
    @Test func decodesUserCalendarAndSubmissionMap() throws {
        let data = try Fixture.decode("userCalendar", as: UserCalendarData.self)
        let cal = try #require(data.matchedUser?.userCalendar)
        #expect(cal.streak >= 0)
        #expect(cal.activeYears.contains(2025))

        // submissionCalendar is a JSON-encoded string → second decode pass.
        let map = try cal.submissionMap()
        #expect(!map.isEmpty)
        // Keys are unix seconds at UTC midnight → divisible by 86400.
        #expect(map.keys.allSatisfy { $0 % 86_400 == 0 })
        #expect(map.values.allSatisfy { $0 > 0 })
    }

    @Test func submissionMapFailsLoudlyOnBadKey() {
        let bad = UserCalendar(
            activeYears: [], streak: 0, totalActiveDays: 0,
            submissionCalendar: #"{"not-a-number": 3}"#
        )
        #expect(throws: CalendarDecodingError.nonIntegerKey("not-a-number")) {
            _ = try bad.submissionMap()
        }
    }

    // MARK: §4.3 dailyQuestion
    @Test func decodesDailyQuestion() throws {
        let data = try Fixture.decode("dailyQuestion", as: DailyQuestionData.self)
        let daily = data.activeDailyCodingChallengeQuestion
        #expect(!daily.question.titleSlug.isEmpty)
        #expect(["Easy", "Medium", "Hard"].contains(daily.question.difficulty))
        #expect(daily.question.acRate > 0)
        #expect(daily.question.url?.absoluteString.hasPrefix("https://leetcode.com/problems/") == true)
    }

    // MARK: §4.4 recentAc — timestamp is a String
    @Test func decodesRecentAcAndParsesTimestamp() throws {
        let data = try Fixture.decode("recentAc", as: RecentAcData.self)
        let list = data.recentAcSubmissionList
        #expect(!list.isEmpty)
        // The string timestamp must parse to a real, non-nil date.
        let first = try #require(list.first)
        #expect(first.date != nil)
    }

    // MARK: §4.5 contest
    @Test func decodesContest() throws {
        let data = try Fixture.decode("contest", as: ContestData.self)
        let ranking = try #require(data.userContestRanking)
        #expect(ranking.attendedContestsCount == 20)
        #expect(ranking.rating > 1800)
        // attendedHistory is sorted oldest→newest for the projector.
        let history = data.attendedHistory
        #expect(history.count > 1)
        #expect(zip(history, history.dropFirst())
            .allSatisfy { $0.contest.startTime <= $1.contest.startTime })
    }

    // MARK: §4.6 upcoming
    @Test func decodesUpcomingContests() throws {
        let data = try Fixture.decode("upcoming", as: UpcomingContestsData.self)
        let first = try #require(data.upcomingContests.first)
        #expect(!first.titleSlug.isEmpty)
        #expect(first.startDate > Date(timeIntervalSince1970: 1_700_000_000))
    }

    // MARK: §4.7 problemList — isPaidOnly, nullable status
    @Test func decodesProblemList() throws {
        let data = try Fixture.decode("problemList", as: ProblemListData.self)
        let list = data.problemsetQuestionList
        #expect(list.total > 0)
        #expect(!list.questions.isEmpty)
        let q = try #require(list.questions.first)
        #expect(!q.titleSlug.isEmpty)
        // status is null anonymously → isSolved false, and decoding must not crash.
        #expect(q.isSolved == (q.status == "ac"))
    }
}
