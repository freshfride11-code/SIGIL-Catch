import GoogleMobileAds
import SwiftUI
import UIKit

/// The banner at the top of a paused run.
///
/// A run pauses when the finger lifts, and this sits at the top of the page
/// while it is paused: the pause is a moment with an ad rather than an empty
/// field. It is a banner, not a full-screen ad — the field stays visible
/// underneath and the run is never behind it — and a banner with no fill simply
/// leaves the top of the page empty, so a pause is never held for an ad.
@MainActor
final class BannerAdService: NSObject, ObservableObject {
    /// Where the banner ad unit id lives, so the unit can be changed in the app
    /// without a build. The app's own unit is the default.
    static let adUnitIDKey = "ADMOB_BANNER_AD_UNIT_ID"
    /// The app's banner ad unit, from AdMob > Apps > SIGIL Catch > Ad units.
    static let defaultAdUnitID = "ca-app-pub-3630763098345943/5013340170"

    @Published private(set) var isReady = false
    private var banner: BannerView?

    var adUnitID: String {
        guard let stored = ApiKeyManager.shared.get(key: Self.adUnitIDKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !stored.isEmpty else {
            return Self.defaultAdUnitID
        }
        return stored
    }

    /// Starts the banner as the app opens, so a pause already has a banner
    /// filled rather than loading one in front of the player.
    func start() {
        _ = makeBanner()
    }

    /// The one banner the game keeps: it is loaded the first time a run pauses
    /// and shows its own next ad after that, so a pause never builds a view or
    /// waits for a load.
    func makeBanner() -> BannerView {
        if let banner { return banner }
        let view = BannerView(adSize: AdSizeBanner)
        view.adUnitID = adUnitID
        view.rootViewController = Self.rootViewController()
        view.delegate = self
        view.load(Request())
        banner = view
        return view
    }

    /// The view controller a banner is presented from: the topmost one, so a
    /// banner over a sheet still has a place to load.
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

extension BannerAdService: BannerViewDelegate {
    func bannerViewDidReceiveAd(_ bannerView: BannerView) {
        isReady = true
    }

    func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
        // No fill is normal for a new unit: the pause simply has no banner,
        // and AdMob's own refresh tries again by itself.
        isReady = false
    }
}

/// The banner at the top of a paused run, as a view the pause can show.
struct PauseBannerView: UIViewRepresentable {
    let service: BannerAdService

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        let banner = service.makeBanner()
        banner.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(banner)
        NSLayoutConstraint.activate([
            banner.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            banner.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            banner.widthAnchor.constraint(equalToConstant: AdSizeBanner.size.width),
            banner.heightAnchor.constraint(equalToConstant: AdSizeBanner.size.height)
        ])
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
