import GameKit
import SwiftUI
import UIKit

/// Game Center: a silent sign-in at launch, the all-time best-score leaderboard,
/// and the native dashboard opened from the play screen.
@MainActor
final class GameCenterService: ObservableObject {
    /// Where the leaderboard id lives. Create the leaderboard in App Store
    /// Connect (Game Center > Leaderboards), then enter its id in the app's keys.
    static let leaderboardIDKey = "GAME_CENTER_LEADERBOARD_ID"
    /// Used until the real leaderboard id is entered.
    static let fallbackLeaderboardID = "sigil_catch_best_score"

    @Published private(set) var isSignedIn = false
    private var isAuthenticating = false

    var leaderboardID: String {
        let stored = ApiKeyManager.shared.get(key: Self.leaderboardIDKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let stored, !stored.isEmpty else { return Self.fallbackLeaderboardID }
        return stored
    }

    /// Signs the player in without interrupting them; Game Center only shows UI
    /// when it needs a sign-in or an update to the player's account.
    func authenticate() {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        GKLocalPlayer.local.authenticateHandler = { [weak self] viewController, _ in
            // GameKit already calls back on the main thread; the hop keeps the
            // actor isolation explicit.
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let viewController {
                    self.present(viewController)
                }
                self.isSignedIn = GKLocalPlayer.local.isAuthenticated
            }
        }
    }

    /// Sends a finished run's score. Game Center keeps the player's best, so
    /// every score can go up without checking anything first.
    func submit(score: Int) {
        guard score > 0, isSignedIn else { return }
        let leaderboardID = leaderboardID
        Task {
            try? await GKLeaderboard.submitScore(
                score,
                context: 0,
                player: GKLocalPlayer.local,
                leaderboardIDs: [leaderboardID]
            )
        }
    }

    private func present(_ viewController: UIViewController) {
        guard let root = Self.rootViewController(), root.presentedViewController == nil else { return }
        root.present(viewController, animated: true)
    }

    private static func rootViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            for window in scene.windows where window.isKeyWindow {
                return window.rootViewController
            }
        }
        return nil
    }
}

/// The native Game Center dashboard, showing the best-score leaderboard.
struct GameCenterDashboardView: UIViewControllerRepresentable {
    let leaderboardID: String
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> GKGameCenterViewController {
        let controller = GKGameCenterViewController(
            leaderboardID: leaderboardID,
            playerScope: .global,
            timeScope: .allTime
        )
        controller.gameCenterDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: GKGameCenterViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    final class Coordinator: NSObject, GKGameCenterControllerDelegate {
        private let dismiss: DismissAction

        init(dismiss: DismissAction) {
            self.dismiss = dismiss
        }

        func gameCenterViewControllerDidFinish(_ gameCenterViewController: GKGameCenterViewController) {
            dismiss()
        }
    }
}
