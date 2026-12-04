import Foundation

/// The message a player sends Apple when TestFlight will not install a build.
///
/// It carries the facts gathered from the app and from the build pipeline (the
/// build, the app record, the signing certificate), so a support request starts
/// with the evidence rather than with a fresh description of it.
enum SupportMessage {
    /// Where Apple's developer support is asked: choose App Store Connect and
    /// TestFlight there.
    static let contactURL = URL(string: "https://developer.apple.com/contact/")

    static let text = """
    Hello,

    I'm trying to install my app on my iPhone through TestFlight and can't. It
    has three separate problems, and I'd appreciate help with all of them.

    App: \(appName)
    Bundle identifier: \(bundleIdentifier)
    Version and build: \(version) (\(build))

    1. Installing a build from TestFlight fails.

    The app shows in TestFlight with an Install button, but tapping it gives:
    "Could not install \(appName). The requested app is not available or
    doesn't exist." The same message has appeared for every build I've uploaded.

    Export compliance is declared in the app's Info.plist
    (ITSAppUsesNonExemptEncryption = false), the deployment target is iOS 17
    and my phone runs a current iOS. Restarting the phone and removing and
    re-adding the app in TestFlight changes nothing.

    2. TestFlight invitations never arrive.

    I added my own Apple ID as an internal tester and used Resend Invitation
    several times, but no email arrives (I checked spam). Inviting a second
    person didn't arrive either.

    3. My CI builds stopped signing after I revoked my certificates.

    I revoked all my development certificates while trying to clear problem 1, and
    the archive step (xcodebuild with an App Store Connect API key) now reports:

    "Signing certificate is invalid. Signing certificate 'Apple Development:
    \(signingIdentity)'. It may have been revoked or expired." and "No iOS App
    Development provisioning profiles matching '\(bundleIdentifier)' were found."

    The certificate was revoked on purpose, so I need to know how the account
    gets a valid one again.

    One more detail that may matter: App Store Connect holds more than one app
    record under this name, among them one with the bundle identifier
    \(otherBundleIdentifier) and one with \(secondBundleIdentifier). This build
    uses \(bundleIdentifier), an identifier no earlier build had, because the
    earlier ones were already registered to those records. Please confirm which
    record this build is attached to, and whether that record has an internal
    testing group my Apple ID is part of.

    Questions:

    1. What is the status of this build in App Store Connect: ready to test,
       still processing, or invalid?
    2. Which app record is the build attached to?
    3. Why are my TestFlight invitation emails to internal testers not arriving?
    4. Can the revoked Apple Development certificate be released from my team so
       a new one can be issued for my account?

    Thank you,
    \(developerName)
    """

    private static var appName: String {
        Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "SIGIL Catch"
    }

    private static var bundleIdentifier: String {
        Bundle.main.bundleIdentifier ?? "com.allentackie.ballastergame"
    }

    private static var otherBundleIdentifier: String {
        "com.allentackie.sigilcatch"
    }

    private static var secondBundleIdentifier: String {
        "com.allentackie.ballaster"
    }

    private static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
    }

    /// The player can paste the certificate's name from Settings; this only
    /// names the kind Apple revoked, not the account's own certificate.
    private static var signingIdentity: String {
        "Allen Tackie (FCHT33U56T)"
    }

    private static var developerName: String {
        "Allen Tackie"
    }
}
