# Grind — macOS-native LeetCode companion

## 0. The pitch (what makes this 1000x, not 2x)

The reference project is a Python/Tk window that shows solved-count + a heatmap. That's a *dashboard*. Nobody changes behaviour because of a dashboard.

Grind is a **macOS-native coaching surface** that lives in the menu bar and on the desktop, and answers three questions without you opening a browser:

1. **Am I safe today?** — streak state, daily challenge status, escalating urgency.
2. **Where am I bleeding?** — weak-tag radar built from your own solved distribution, not vibes.
3. **What do I solve next?** — a concrete, unsolved, tag-targeted problem, one click away.

Plus contest rating trajectory with a projected-rank ETA. The heatmap is table stakes and must be *correct* (the reference implementation's per-month day math is the exact class of bug we're eliminating with tests).

## 1. Non-goals (do not build these)

- No HTML scraping. GraphQL only.
- No Electron, no Python, no web view for primary UI.
- No account credentials stored in plaintext. Session cookie is optional and Keychain-only.
- No polling faster than the limits in §7.
- No cross-platform abstraction layer. This is macOS-only and should feel like it.
- No login/signup of our own. Username is the identity.

## 2. Stack & hard constraints

| Concern | Decision |
|---|---|
| Language | Swift 6, strict concurrency enabled |
| Min OS | macOS 14.0 (Sonoma — required for desktop widgets) |
| UI | SwiftUI only. `MenuBarExtra` + `WidgetKit` + `Settings` scene |
| Charts | Swift Charts for rating history; hand-rolled `Canvas` for heatmap |
| Persistence | SwiftData in an App Group container |
| Networking | `URLSession` + `async/await`, custom `GraphQLClient` |
| Secrets | Keychain (`kSecClassInternetPassword`) |
| Project gen | **XcodeGen** (`project.yml`) — never hand-edit `.pbxproj` |
| Build | `xcodebuild` from CLI so you can build/test without the Xcode GUI |
| Dock icon | None. `LSUIElement = true` |
| Launch at login | `SMAppService.mainApp` — not a login-item plist |

**Why XcodeGen:** you (Claude Code) cannot reliably edit `project.pbxproj`. Declare targets in `project.yml`, run `xcodegen generate`, build with `xcodebuild`. Any target change = edit YAML + regenerate.

## 3. Repo layout

```
Grind/
├── project.yml                 # XcodeGen manifest
├── Makefile                    # gen / build / test / run / clean
├── Sources/
│   ├── GrindKit/               # shared framework, embedded in app + widget
│   │   ├── Networking/         # GraphQLClient, endpoints, retry, ETag cache
│   │   ├── Models/             # Codable DTOs + SwiftData @Model types
│   │   ├── Store/              # ProfileStore (actor), refresh orchestration
│   │   ├── Domain/             # StreakEngine, TagAnalyzer, RatingProjector
│   │   └── UI/                 # HeatmapView, RingView, shared styles
│   ├── GrindApp/               # MenuBarExtra + Settings + onboarding
│   └── GrindWidget/            # WidgetKit extension
└── Tests/
    ├── GrindKitTests/
    └── Fixtures/               # recorded JSON responses
```

App Group: `group.$(TEAM_ID).com.grind.shared` — used for the SwiftData store URL and `UserDefaults(suiteName:)`.

## 4. Data layer — exact GraphQL

Endpoint: `POST https://leetcode.com/graphql/`

Required headers (LeetCode rejects requests without a plausible referer):
```
Content-Type: application/json
Referer: https://leetcode.com
User-Agent: Grind/1.0 (macOS; +local)
```
Optional: `Cookie: LEETCODE_SESSION=<from Keychain>` — only needed for private-profile data. App must work fully without it.

### 4.1 Profile + solved breakdown + tag distribution
```graphql
query userProfile($username: String!) {
  matchedUser(username: $username) {
    username
    profile { ranking reputation userAvatar }
    submitStats {
      acSubmissionNum { difficulty count submissions }
      totalSubmissionNum { difficulty count submissions }
    }
    languageProblemCount { languageName problemsSolved }
    tagProblemCounts {
      advanced { tagName tagSlug problemsSolved }
      intermediate { tagName tagSlug problemsSolved }
      fundamental { tagName tagSlug problemsSolved }
    }
  }
  allQuestionsCount { difficulty count }
}
```

### 4.2 Calendar / streak (this is the heatmap source of truth)
```graphql
query userCalendar($username: String!, $year: Int) {
  matchedUser(username: $username) {
    userCalendar(year: $year) {
      activeYears
      streak
      totalActiveDays
      submissionCalendar
    }
  }
}
```
`submissionCalendar` is a **JSON-encoded string** mapping `"<unix seconds>": count`. Timestamps are **UTC midnight**. Decode as `String` then `JSONDecoder` a second time into `[String: Int]`. Do not assume local time — see §6.

### 4.3 Daily challenge
```graphql
query dailyQuestion {
  activeDailyCodingChallengeQuestion {
    date
    link
    question {
      title titleSlug difficulty acRate
      topicTags { name slug }
    }
  }
}
```

### 4.4 Recent accepted submissions (used to detect "solved today" fast)
```graphql
query recentAc($username: String!, $limit: Int!) {
  recentAcSubmissionList(username: $username, limit: $limit) {
    id title titleSlug timestamp
  }
}
```

### 4.5 Contest rating + history
```graphql
query contest($username: String!) {
  userContestRanking(username: $username) {
    attendedContestsCount rating globalRanking totalParticipants topPercentage
  }
  userContestRankingHistory(username: $username) {
    attended rating ranking trendDirection problemsSolved totalProblems
    contest { title startTime }
  }
}
```

### 4.6 Upcoming contests
```graphql
query upcoming { upcomingContests { title titleSlug startTime duration } }
```

### 4.7 Recommendation candidates
```graphql
query problemList($categorySlug: String, $limit: Int, $skip: Int, $filters: QuestionListFilterInput) {
  problemsetQuestionList: questionList(
    categorySlug: $categorySlug, limit: $limit, skip: $skip, filters: $filters
  ) {
    total: totalNum
    questions: data {
      title titleSlug difficulty acRate status paidOnly
      topicTags { name slug }
    }
  }
}
```
Filter by `tags: [slug]` and `difficulty`. `status == "ac"` means already solved — exclude. Exclude `paidOnly` unless the user toggles premium on in Settings.

**Contract:** every query above gets a recorded JSON fixture in `Tests/Fixtures/` and a decoding test. If LeetCode changes a shape, the test fails, not the UI.

## 5. Surfaces

### 5.1 Menu bar (`MenuBarExtra(.window)`)

**Icon** = streak state, rendered as an SF Symbol template image so it tints correctly in light/dark and under Reduce Transparency:

| State | Symbol | Meaning |
|---|---|---|
| `.solved` | `flame.fill` | daily done today |
| `.pending` | `flame` | not done, >6h until local midnight |
| `.urgent` | `exclamationmark.triangle.fill` | <6h left |
| `.critical` | same, with badge count of hours | <2h left |
| `.stale` | `wifi.slash` | last refresh >2h ago |

Optional title text (Settings toggle): current streak number.

**Popover contents**, top to bottom:
1. Streak line: `🔥 47 day streak · 312 active days`
2. Solved rings: Easy/Medium/Hard as three concentric or side-by-side `Gauge`s with `count/total`.
3. Today's daily: title, difficulty pill, acceptance %, tags. Button → opens `leetcode.com/problems/<slug>`. Shows a checkmark if `recentAcSubmissionList` contains it with a timestamp ≥ local midnight.
4. **Next up** — one recommended problem (see §8). Refresh arrow to reroll.
5. Heatmap, 26 weeks, scrollable to 52.
6. Contest strip: current rating, delta from last contest, countdown to next.
7. Footer: last-refreshed relative time, ⌘R to refresh, gear → Settings, ⌘Q.

Keyboard: ⌘R refresh, ⌘D open daily, ⌘N open recommendation, ⌘, Settings.

### 5.2 Widgets (`WidgetKit`, desktop + Notification Center)

| Family | Content |
|---|---|
| `systemSmall` | Streak number + flame, solved ring, subtle progress-to-next-milestone arc |
| `systemMedium` | 17-week heatmap + Easy/Med/Hard counts |
| `systemLarge` | 26-week heatmap + daily challenge card + contest countdown |
| `accessoryRectangular` | Streak + today's status (for Notification Center) |

**Interactive widgets:** use `AppIntent` + `Button(intent:)` for (a) Refresh, (b) Open daily challenge. Widget timeline never fetches network directly — it reads the SwiftData cache written by the app, and returns a timeline with entries at the next 3 quarter-hours plus one at local midnight (so the streak state flips exactly at day rollover).

Widget must render a sensible placeholder + a "connect your username" state when the app has never run.

### 5.3 Settings scene
Username, theme (system/light/dark), heatmap weeks (13/26/52), color scheme (green / GitHub / mono / user accent), menu-bar title toggle, launch at login, notification schedule, premium-problem inclusion, optional session cookie, "Reset cache".

## 6. Heatmap correctness (write the tests first)

This is where the reference implementation is wrong and where you will be graded.

Rules:
- Grid is **7 rows × N columns**. Row 0 = the user's configured week-start (default Sunday, respect `Calendar.current.firstWeekday`).
- The rightmost column contains **today**; the column is padded with empty cells for future days in the current week.
- A day's count comes from `submissionCalendar[utcMidnight(day)]`. Convert by constructing the date in **UTC**, not local — then render it in the row/column computed from the **user's local calendar**. Document this seam in a comment; it's the trap.
- Month labels sit above the first column whose week *contains the 1st* of that month. Never assume 4.33 weeks/month.
- Color buckets are **quantile-based over the visible window** (0, then quartiles of nonzero counts), not fixed thresholds — a 5-a-day user and a 50-a-day user should both get a readable gradient.
- Every cell gets `.accessibilityLabel("3 submissions on 14 March")`.
- Hover (`.onContinuousHover`) shows a tooltip with date + count.

Required tests:
- Leap year: Feb 2024 renders 29 days.
- DST spring-forward and fall-back weeks render exactly 7 cells.
- User in `Asia/Kolkata` (UTC+5:30) — a submission at 03:00 IST maps to the *previous* UTC day in the raw feed; assert the displayed day matches what LeetCode's own site shows.
- Year boundary: a 52-week window spanning Dec→Jan pulls from two `userCalendar(year:)` calls and merges without duplicate or dropped days.
- Empty account: no crash, all cells zero.

## 7. Refresh & rate-limit policy

- Foreground (popover open): refresh on open if cache age > 2 min.
- Background (app running, popover closed): every 15 min.
- Widget timeline: reads cache only; requests reload every 30 min via `WidgetCenter.shared.reloadAllTimelines()` after a successful app refresh.
- Contest history + tag counts: every 6 hours (they barely move).
- Daily challenge: refetch at local midnight + 1 min, and on wake from sleep.
- Backoff: exponential with jitter, 2s → 60s cap, 5 attempts, then surface `.stale`.
- Batch all "fast" queries (4.1–4.4) into **one HTTP request** using a multi-operation document where possible; otherwise fire concurrently with `async let` and a max of 4 in flight.
- Respect `ETag`/`Last-Modified` if present; short-circuit on 304.
- Never retry a 4xx other than 429.

## 8. Domain logic (the actual differentiators)

### 8.1 StreakEngine
Pure, testable, no I/O. Input: `[Date: Int]` calendar, current date, timezone. Output:
```swift
struct StreakState {
  let current: Int
  let longest: Int
  let solvedToday: Bool
  let hoursRemaining: Int
  let urgency: Urgency   // .safe .pending .urgent .critical
  let atRiskOfLosing: Int  // days you'd forfeit
}
```
Urgency thresholds configurable. `atRiskOfLosing` is what drives the notification copy — "you're about to drop a 47-day streak" beats "reminder".

### 8.2 TagAnalyzer
Input: `tagProblemCounts` (your solved-per-tag) + total problems per tag from the problem list.
Output: per-tag **coverage ratio** and a z-score against your own mean coverage. Surface the bottom 5 tags with at least N problems available as "weak". Render as a Swift Charts radar-ish bar chart in the popover's expanded view.

This is honest: it compares you against *yourself*, so it doesn't punish someone who's deliberately skipped a category.

### 8.3 Recommender
1. Pick a target tag: weighted random over the 5 weakest tags (weight ∝ deficit) so it doesn't fixate.
2. Pick difficulty: adaptive — if your Medium acceptance-weighted solve rate in that tag is below your global average, serve Medium; else Hard. Never serve Easy unless the user is under 100 solved.
3. Query `problemsetQuestionList` with that tag + difficulty, `status != "ac"`, exclude `paidOnly` per setting.
4. Sort candidates by `acRate` descending within the difficulty band (approachable first), take a random pick from the top 20 to avoid staleness.
5. Cache the last 30 recommendations to avoid repeats.

### 8.4 RatingProjector
From `userContestRankingHistory`: fit a simple linear regression over the last 10 attended contests, report slope (rating/contest) and an ETA in contests to the next threshold (1900 / 2100 Guardian / 2400). Show honest uncertainty — if `attendedContestsCount < 6` or R² < 0.3, display "not enough signal" instead of a fake number. **Do not fabricate confidence.**

## 9. Notifications

`UNUserNotificationCenter`, request authorization during onboarding, never on launch of the widget.

- **Daily nudge** at user-chosen time (default 20:00) — only if daily not solved. Body includes streak-at-risk count.
- **Final call** at 22:30 if still unsolved and streak ≥ 7.
- **Contest starting** 30 min before an upcoming contest, if enabled.
- **Rating updated** when `userContestRanking.rating` changes — show the delta.

Every notification has an action button that opens the relevant URL directly. Coalesce — never more than 3/day.

## 10. Build, run, ship

`Makefile` targets:
```make
gen:    xcodegen generate
build:  xcodebuild -scheme Grind -configuration Debug build
test:   xcodebuild -scheme GrindKit -destination 'platform=macOS' test
run:    open build/Debug/Grind.app
lint:   swiftformat . && swiftlint
clean:  rm -rf build DerivedData
```

Entitlements: `com.apple.security.app-sandbox`, `com.apple.security.network.client`, `com.apple.security.application-groups`.

Signing: local dev uses automatic signing with the user's personal team. Document the one-line `codesign` + `xcrun notarytool` path in `README.md` for when they want to hand it to someone else, but **do not** attempt notarization in CI.

## 11. Milestones (do them in order, each must build and test green)

| # | Deliverable | Acceptance |
|---|---|---|
| **M0** | `project.yml`, Makefile, three empty targets, app launches as a menu bar icon | `make gen build` succeeds, icon appears, ⌘Q quits |
| **M1** | `GraphQLClient` + all DTOs + fixtures + decode tests | `make test` green, zero network in tests |
| **M2** | `StreakEngine` + `HeatmapView` + full §6 test suite | All timezone/leap/DST tests pass |
| **M3** | Menu bar popover fully wired to live data, onboarding for username | Fresh install → enter username → real stats in <3s |
| **M4** | SwiftData cache in App Group + widget extension, all 4 families | Widget renders on desktop with app quit |
| **M5** | TagAnalyzer + Recommender + "Next up" card | Recommendation is always unsolved and in a weak tag |
| **M6** | Contest module + RatingProjector + Swift Charts history | Projection refuses to guess with thin data |
| **M7** | Notifications, Settings scene, launch-at-login, polish pass | Cold-start to first pixel <400ms |

## 12. Working agreement for Claude Code

- Work one milestone at a time. Stop and report at each boundary; do not chain M0→M7 unattended.
- Write the test before the implementation for anything in §6 and §8. Those are pure functions; there is no excuse.
- If a GraphQL query returns an unexpected shape, **fail loudly in the fixture test** — do not add defensive `?? 0` fallbacks that hide upstream breakage.
- No force unwraps outside of tests. No `try!`. No `DispatchQueue.main.async` — use `@MainActor`.
- Every `@Model` change requires a SwiftData migration plan or an explicit "wipe cache on version bump" note.
- If you find yourself wanting a third-party dependency, stop and ask. The answer is almost certainly no.
- Commit per milestone with a conventional-commit message.

## 13. Stretch (only after M7)

- Raycast extension calling the same App Intents.
- Focus Filter: auto-enable "grind mode" (menu bar title on, notifications aggressive) when the Work focus is active.
- Friend leaderboard — track N usernames, show relative streaks. Read-only, no auth needed.
- Codeforces adapter behind a `RatingProvider` protocol, since the domain layer is already source-agnostic.
