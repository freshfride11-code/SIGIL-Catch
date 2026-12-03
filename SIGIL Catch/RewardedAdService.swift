import GoogleMobileAds
import UIKit

/// Optional rewarded ads: at most one per run, offered only on the game-over
/// panel and only when the player taps it. No ad ever appears during a run, no
/// banner is drawn, and nothing here reads or changes gameplay: no score, pace,
/// collision, tile generation, difficulty or revive eligibility depends on ad
/// availability, on what an ad is worth, or on anything an ad network returns.
@MainActor
final class RewardedAdService: NSObject, ObservableObject {
    /// Where the rewarded ad unit id lives, so the unit can be changed in the
    /// app without a build. The app's own unit is the default.
    static let adUnitIDKey = "ADMOB_REWARDED_AD_UNIT_ID"
    /// The app's rewarded ad unit, from AdMob > Apps > SIGIL Catch > Ad units.
    static let defaultAdUnitID = "ca-app-pub-3630763098345943/8133353765"

    /// True when an ad has finished loading, so the offer can be watched.
    @Published private(set) var isReady = false
    /// True once a load came back with no ad. AdMob sends none for a new unit
    /// until it starts filling, so the panel says so rather than hiding.
    @Published private(set) var isUnavailable = false

    private var ad: RewardedAd?
    private var isLoading = false
    /// A reward ad unit often has no fill right after it is created, so a load
    /// that finds nothing tries again later. Nothing in the game waits on it.
    private static let emptyFillRetry: Duration = .seconds(45)
    private var retryTask: Task<Void, Never>?

    var adUnitID: String {
        guard let stored = ApiKeyManager.shared.get(key: Self.adUnitIDKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !stored.isEmpty else {
            return Self.defaultAdUnitID
        }
        return stored
    }

    /// Starts the SDK and loads the first ad as the app opens, so one is ready
    /// by the time a run ends. Creating or failing to create an ad changes
    /// nothing outside this class.
    func start() {
        MobileAds.shared.start()
        load()
    }

    func load() {
        guard !isLoading, ad == nil else { return }
        isLoading = true
        let adUnitID = adUnitID
        Task { [weak self] in
            do {
                let loaded = try await RewardedAd.load(with: adUnitID, request: Request())
                loaded.fullScreenContentDelegate = self
                self?.ad = loaded
                self?.isReady = true
                self?.isUnavailable = false
            } catch {
                // No fill is a normal outcome: the run is simply over, and the
                // next attempt happens on its own.
                self?.ad = nil
                self?.isReady = false
                self?.isUnavailable = true
                self?.scheduleRetry()
            }
            self?.isLoading = false
        }
    }

    /// Tries again after a load with no fill, so an ad is ready for a later run.
    private func scheduleRetry() {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: Self.emptyFillRetry)
            guard !Task.isCancelled else { return }
            self?.load()
        }
    }

    /// Shows the ad on the game-over panel. The reward closure runs only once
    /// the player has earned it, so a dismissed or failed ad never revives a
    /// run for free.
    func present(earned: @escaping () -> Void) {
        guard let ad, let root = Self.rootViewController() else { return }
        self.ad = nil
        isReady = false
        ad.present(from: root) {
            earned()
        }
    }

    /// The view controller an ad is presented from: the topmost one, so tapping
    /// the offer while a sheet is open still presents instead of failing.
    private static func rootViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            for window in scene.windows where window.isKeyWindow {
                var top = window.rootViewController
                while let presented = top?.presentedViewController {
                    top = presented
                }
                return top
            }
        }
        return nil
    }
}

extension RewardedAdService: FullScreenContentDelegate {
    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        self.ad = nil
        isReady = false
        load()
    }

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        self.ad = nil
        isReady = false
        load()
    }
}
