import Foundation

/// When a run that was left for another app is met with an ad on the way back.
///
/// The run itself is paused while the app is away, so nothing falls in another
/// app or behind the ad. On the way back, this decides whether the return is a
/// moment worth an ad: a quick pull of the Control Center or a glance at a
/// notification is not a return, a run that has not started scoring is not
/// interrupted, and it is never more than once a run and never twice inside a
/// few minutes. Without an ad ready, or with one already up, the run simply
/// carries on, so the return is never held for an ad that cannot play.
enum ReturnAdPolicy {
    /// Away this long is a return from another app rather than a glance.
    static let minimumAwaySeconds: TimeInterval = 3
    /// A return ad is never shown twice inside this long.
    static let minimumSecondsBetween: TimeInterval = 90

    static func shouldShow(
        isPresentingAd: Bool,
        isAdReady: Bool,
        phase: GamePhase,
        score: Int,
        awaySeconds: TimeInterval,
        shownThisRun: Bool,
        lastShownAt: TimeInterval?,
        now: TimeInterval
    ) -> Bool {
        guard !isPresentingAd, isAdReady, phase == .running else { return false }
        // A run that has not scored yet is not interrupted, and one that has
        // already met a return ad in this run is left alone.
        guard score > 0, !shownThisRun else { return false }
        guard awaySeconds >= minimumAwaySeconds else { return false }
        if let lastShownAt, now - lastShownAt < minimumSecondsBetween {
            return false
        }
        return true
    }
}
