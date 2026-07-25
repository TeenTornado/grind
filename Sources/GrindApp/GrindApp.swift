import GrindKit
import SwiftUI
import UserNotifications

/// Grind — a macOS-native LeetCode coaching surface that lives in the menu bar.
///
/// Bootstrapping is done from `App.init()` — the one entry point that reliably
/// runs at launch for a `MenuBarExtra`-only app. (`MenuBarExtra`'s label/content
/// `.task` only fires when the popover opens, and SwiftUI installs an
/// `@NSApplicationDelegateAdaptor` too late for `applicationDidFinishLaunching`.)
@main
struct GrindApp: App {
    @State private var store: ProfileStore
    private let notificationResponder = NotificationResponder()

    init() {
        let store = ProfileStore()
        _store = State(initialValue: store)
        UNUserNotificationCenter.current().delegate = notificationResponder

        let username = UserDefaults.standard.string(forKey: "username") ?? ""
        Task { @MainActor in
            if !username.isEmpty { store.setUsername(username) }
            await store.startBackgroundRefresh()
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(store: store)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(store: store)
        }
    }
}

/// Opens the relevant URL when a notification is tapped (§9), and shows banners
/// even while the app is frontmost.
private final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _: UNUserNotificationCenter,
        willPresent _: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(
        _: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        if let string = response.notification.request.content.userInfo["url"] as? String,
           let url = URL(string: string) {
            await MainActor.run { NSWorkspace.shared.open(url) }
        }
    }
}

/// The menu bar icon, optionally with the streak number (§5.1 title toggle).
private struct MenuBarLabel: View {
    @Bindable var store: ProfileStore
    @AppStorage("showStreakInMenuBar") private var showStreak = false

    var body: some View {
        let icon = store.iconState
        HStack(spacing: 3) {
            Image(systemName: icon.symbolName)
            if showStreak, icon.current > 0 {
                Text("\(icon.current)")
            }
        }
        .accessibilityLabel(icon.accessibilityLabel)
    }
}
