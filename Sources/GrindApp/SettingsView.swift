import GrindKit
import SwiftUI

/// Full Settings scene (§5.3): account, appearance, notifications, advanced.
struct SettingsView: View {
    @Bindable var store: ProfileStore

    @AppStorage("username") private var username = ""
    @AppStorage("theme") private var theme = "system"
    @AppStorage("heatmapWeeks") private var heatmapWeeks = 26
    @AppStorage("heatmapTint") private var heatmapTint = "green"
    @AppStorage("heatmapStyle") private var heatmapStyle = "grind"
    @AppStorage("showStreakInMenuBar") private var showStreak = false
    @AppStorage("nudgeHour") private var nudgeHour = 20
    @AppStorage("includePremium") private var includePremium = false

    @State private var usernameDraft = ""
    @State private var cookieDraft = ""
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        TabView {
            accountTab.tabItem { Label("Account", systemImage: "person") }
            appearanceTab.tabItem { Label("Appearance", systemImage: "paintpalette") }
            notificationsTab.tabItem { Label("Alerts", systemImage: "bell") }
            advancedTab.tabItem { Label("Advanced", systemImage: "gearshape.2") }
        }
        .frame(width: 460, height: 340)
        .onAppear {
            usernameDraft = username
            cookieDraft = Keychain.sessionCookie() ?? ""
        }
    }

    private var accountTab: some View {
        Form {
            Section("LeetCode account") {
                HStack {
                    TextField("Username", text: $usernameDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(applyUsername)
                    Button("Apply", action: applyUsername)
                        .disabled(usernameDraft.trimmingCharacters(in: .whitespaces).isEmpty
                            || usernameDraft == username)
                }
                if let last = store.lastRefreshed {
                    LabeledContent("Last refreshed") {
                        Text(last, format: .relative(presentation: .named))
                    }
                }
            }
            Section {
                SecureField("LEETCODE_SESSION cookie", text: $cookieDraft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(applyCookie)
                Button("Save cookie to Keychain", action: applyCookie)
            } header: {
                Text("Session cookie (optional)")
            } footer: {
                Text("Only needed for private-profile data and accurate solved-status filtering. Stored in the Keychain, never in plaintext.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var appearanceTab: some View {
        Form {
            Picker("Theme", selection: $theme) {
                Text("System").tag("system")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            Picker("Heatmap style", selection: $heatmapStyle) {
                Text("Grind (adaptive)").tag("grind")
                Text("LeetCode").tag("leetcode")
            }
            Picker("Heatmap range", selection: $heatmapWeeks) {
                Text("13 weeks").tag(13)
                Text("26 weeks").tag(26)
                Text("52 weeks").tag(52)
            }
            Picker("Heatmap color", selection: $heatmapTint) {
                Text("Green").tag("green")
                Text("GitHub").tag("github")
                Text("Mono").tag("mono")
                Text("Accent").tag("accent")
            }
            .disabled(heatmapStyle == "leetcode")
            Toggle("Show streak number in menu bar", isOn: $showStreak)
            Toggle("Launch at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, enabled in
                    LaunchAtLogin.setEnabled(enabled)
                }
        }
        .formStyle(.grouped)
    }

    private var notificationsTab: some View {
        Form {
            Section {
                Picker("Daily nudge time", selection: $nudgeHour) {
                    ForEach([18, 19, 20, 21, 22], id: \.self) { hour in
                        Text("\(hour):00").tag(hour)
                    }
                }
                Button("Enable notifications") {
                    Task { await store.requestNotificationAuthorization() }
                }
            } footer: {
                Text("A nudge if the daily isn't done, a final call at 22:30 for streaks of 7+, contest reminders, and rating changes — never more than 3 a day.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var advancedTab: some View {
        Form {
            Toggle("Include premium (paid) problems", isOn: $includePremium)
            Section {
                Button("Reset cache", role: .destructive) { store.resetCache() }
            } footer: {
                Text("GrindKit \(GrindKit.version)")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func applyUsername() {
        let trimmed = usernameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        username = trimmed
        store.setUsername(trimmed)
        Task { await store.refresh() }
    }

    private func applyCookie() {
        Keychain.saveSessionCookie(cookieDraft)
        Task { await store.refresh() }
    }
}
