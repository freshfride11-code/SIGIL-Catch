import Foundation

/// When to ask for an App Store rating, and how to open the write-review page.
/// iOS caps the system prompt at three shows a year, so the game asks rarely
/// and at the warmest moment it has: a run that beats the player's best.
enum ReviewPrompt {
    /// A warm ask needs a few runs behind it.
    static let minimumRuns = 3
    static let runsKey = "sigil-catch-runs-played"
    static let lastAskedVersionKey = "sigil-catch-review-last-version"
    /// App Store Connect > App Information > Apple ID, entered in the app's keys.
    static let appStoreIDKey = "APP_STORE_APP_ID"

    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    /// True once the run just finished deserves the prompt: it beat the saved
    /// best, there are a few runs behind it, and it has not been asked for this
    /// version of the app yet.
    static func shouldAsk(
        runsPlayed: Int,
        isNewBest: Bool,
        version: String = appVersion,
        lastAskedVersion: String?
    ) -> Bool {
        guard isNewBest, runsPlayed >= minimumRuns else { return false }
        return lastAskedVersion != version
    }

    /// The App Store's write-review page, which works even when the system
    /// prompt has been shown as often as iOS allows. App Store ids are digits
    /// only, so anything else is treated as missing rather than opened as a
    /// broken link.
    static func writeReviewURL(appStoreID: String?) -> URL? {
        guard let appStoreID else { return nil }
        let trimmed = appStoreID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.allSatisfy(\.isNumber) else { return nil }
        return URL(string: "itms-apps://itunes.apple.com/app/id\(trimmed)?action=write-review")
    }
}
