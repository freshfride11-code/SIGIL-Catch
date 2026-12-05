import GoogleMobileAds
import UIKit

/// One full-screen ad between runs, the highest-revenue format the game has.
///
/// It is offered only from the game-over panel, after the run has ended and
/// only when no revive is being offered on that same panel, so an ad never
/// appears during play and never stacks on top of the revive ad. The game keeps
/// its own pace while one is up: it is over by then.
@MainActor
final class InterstitialAdService: NSObject, ObservableObject {
    /// Where the interstitial ad unit id lives, so the unit can be changed in
    /// the app without a build. AdMob's test unit is used until then.
    static let adUnitIDKey = "INTERSTITIAL_AD_UNIT_ID"
    /// AdMob's own test interstitial unit: it answers with test ads, so a build
    /// without the real unit never serves live ads to a player.
    static let testAdUnitID = "ca-app-pub-3940256099942544/4411468910"

    @Published private(set) var isReady = false
    private var ad: InterstitialAd?
    private var isLoading = false
    /// Runs once the ad is gone, or at once when it could not be shown, so the
    /// game-over panel takes a tap again either way.
    private var finished: (() -> Void)?

    var adUnitID: String {
        guard let stored = ApiKeyManager.shared.get(key: Self.adUnitIDKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !stored.isEmpty else {
            return Self.testAdUnitID
        }
        return stored
    }

    /// Loads the first ad as the app opens, so one is ready the moment a run
    /// ends. Creating or failing to create an ad changes nothing outside here.
    func start() {
        load()
    }

    /// Loads the next ad, so an ad is waiting before the panel asks for it.
    /// AdMob's interstitial is a one-time object: it is loaded again after each
    /// one is shown.
    func load() {
        guard !isLoading, ad == nil else { return }
        isLoading = true
        let adUnitID = adUnitID
        Task { [weak self] in
            do {
                let loaded = try await InterstitialAd.load(with: adUnitID, request: Request())
                loaded.fullScreenContentDelegate = self
                self?.ad = loaded
                self?.isReady = true
            } catch {
                // No fill is normal for a new unit: the run simply ends with
                // no ad, and the next load happens by itself.
                self?.ad = nil
                self?.isReady = false
            }
            self?.isLoading = false
        }
    }

    /// Shows the ad over the game-over panel. The game is over, so nothing is
    /// paused for it; `finished` runs once the player is back.
    func present(finished: @escaping () -> Void) {
        guard let ad, let root = Self.rootViewController() else {
            finished()
            return
        }
        self.ad = nil
        isReady = false
        self.finished = finished
        ad.present(from: root)
    }

    /// The view controller an ad is presented from: the topmost one, so tapping
    /// the panel while a sheet is open still presents instead of failing.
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

extension InterstitialAdService: FullScreenContentDelegate {
    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        finish()
    }

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        finish()
    }

    private func finish() {
        let finished = finished
        self.finished = nil
        ad = nil
        isReady = false
        finished?()
        load()
    }
}
