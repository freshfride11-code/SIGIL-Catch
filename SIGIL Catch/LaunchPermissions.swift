import AppTrackingTransparency
import Foundation
import UserNotifications

/// The two permissions a new player is asked for, once, on the start screen:
/// tracking first, since iOS only offers that prompt while the app is in front
/// of the player, then notifications.
///
/// Each is asked once per install and never again, so a player who answered
/// "Ask App Not to Track" or "Don't Allow" is not asked again the next launch.
@MainActor
enum LaunchPermissions {
    private static let trackingAskedKey = "ballaster-tracking-asked"
    private static let notificationsAskedKey = "ballaster-notifications-asked"
    private static var isAsking = false

    static func askIfNeeded() async {
        guard !isAsking else { return }
        isAsking = true
        defer { isAsking = false }

        let defaults = UserDefaults.standard
        // A beat, so the prompt opens over the start screen rather than over
        // the launch screen, while the game is still settling.
        try? await Task.sleep(for: .milliseconds(1_200))

        if !defaults.bool(forKey: trackingAskedKey),
           ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
            _ = await ATTrackingManager.requestTrackingAuthorization()
            defaults.set(true, forKey: trackingAskedKey)
        }

        if !defaults.bool(forKey: notificationsAskedKey) {
            // Asked only after the tracking answer, so the two prompts never
            // race each other on the first launch.
            try? await Task.sleep(for: .milliseconds(700))
            _ = try? await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .badge, .sound])
            defaults.set(true, forKey: notificationsAskedKey)
        }

        // Tracking across apps was allowed, so the game may read the music
        // playing in them: the music permission is asked now, and a player who
        // refused tracking is never asked for it or read.
        if ATTrackingManager.trackingAuthorizationStatus == .authorized {
            await MusicListeningSignal.shared.requestAccess()
        }
    }
}
