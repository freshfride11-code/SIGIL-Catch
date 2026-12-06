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
                // The board is read once the player is signed in, off the
                // frame path, so the run's marks are known before it starts.
                if self.isSignedIn {
                    self.loadPercentileMarks()
                }
            }
        }
    }

    /// How the leaderboard stands for a run's marks, loaded once per launch off
    /// the frame path. Empty until it arrives, and empty when Game Center
    /// cannot answer: a run then shows no mark rather than an invented one.
    @Published private(set) var percentileMarks: [PercentileMark] = []
    private var isLoadingPercentileMarks = false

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

    /// Loads the board's standings for the marks, off the frame path: how many
    /// players it lists, then the score at each mark's rank. It runs once per
    /// launch, and a board that cannot be read leaves the marks empty.
    func loadPercentileMarks() {
        guard isSignedIn, percentileMarks.isEmpty, !isLoadingPercentileMarks else { return }
        isLoadingPercentileMarks = true
        let leaderboardID = leaderboardID
        Task { [weak self] in
            let first = await Self.page(
                leaderboardID: leaderboardID,
                range: NSRange(location: 1, length: 1)
            )
            guard let self else { return }
            guard let players = first.total, players > 0 else {
                self.isLoadingPercentileMarks = false
                return
            }
            var marks: [PercentileMark] = []
            for percent in ScorePercentile.marks {
                let rank = ScorePercentile.rank(for: percent, players: players)
                let page = await Self.page(
                    leaderboardID: leaderboardID,
                    range: NSRange(location: rank, length: 1)
                )
                guard let score = page.entries.first?.score else { continue }
                marks.append(PercentileMark(percent: percent, score: score))
            }
            self.percentileMarks = marks
            self.isLoadingPercentileMarks = false
        }
    }

    /// One page of the best-score leaderboard, from `range`, with the number
    /// of players on the board. Empty when Game Center cannot answer.
    private static func page(
        leaderboardID: String,
        range: NSRange
    ) async -> (entries: [GKLeaderboard.Entry], total: Int?) {
        let board = GKLeaderboard()
        board.identifier = leaderboardID
        board.timeScope = .allTime
        return await withCheckedContinuation { continuation in
            board.loadEntries(for: .global, timeScope: .allTime, range: range) { _, entries, total, error in
                guard error == nil else {
                    continuation.resume(returning: ([], nil))
                    return
                }
                continuation.resume(returning: (entries ?? [], total))
            }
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
