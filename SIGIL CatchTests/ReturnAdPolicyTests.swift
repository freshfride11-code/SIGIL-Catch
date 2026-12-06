import Foundation
import Testing
@testable import SIGIL_Catch

struct ReturnAdPolicyTests {
    private func shouldShow(
        ready: Bool = true,
        phase: GamePhase = .running,
        score: Int = 600,
        away: TimeInterval = 10,
        shownThisRun: Bool = false,
        lastShownAt: TimeInterval? = nil,
        now: TimeInterval = 1_000
    ) -> Bool {
        ReturnAdPolicy.shouldShow(
            isPresentingAd: false,
            isAdReady: ready,
            phase: phase,
            score: score,
            awaySeconds: away,
            shownThisRun: shownThisRun,
            lastShownAt: lastShownAt,
            now: now
        )
    }

    @Test func aReturnFromAnotherAppMidRunIsMetWithAnAd() {
        #expect(shouldShow())
        // A glance, or a pull of the Control Center, is not a return.
        #expect(!shouldShow(away: 1))
        // No ad loaded, no ad shown.
        #expect(!shouldShow(ready: false))
        // The start screen and the game-over panel are not a run to return to.
        #expect(!shouldShow(phase: .ready))
        #expect(!shouldShow(phase: .gameOver))
        // A run that has not scored yet is not interrupted.
        #expect(!shouldShow(score: 0))
    }

    @Test func aReturnAdIsNeverAWall() {
        // Once a run, and never twice inside a few minutes.
        #expect(!shouldShow(shownThisRun: true))
        #expect(!shouldShow(lastShownAt: 950, now: 1_000))
        #expect(shouldShow(lastShownAt: 800, now: 1_000))
        // An ad already up is not replaced by another.
        #expect(!ReturnAdPolicy.shouldShow(
            isPresentingAd: true,
            isAdReady: true,
            phase: .running,
            score: 600,
            awaySeconds: 10,
            shownThisRun: false,
            lastShownAt: nil,
            now: 1_000
        ))
    }

    @MainActor @Test func aHeldRunTakesNoTouchAndDoesNotFall() {
        let defaults = UserDefaults(suiteName: "sigil-catch-return-\(UUID().uuidString)")!
        let session = GameSession(defaults: defaults, haptics: RecordingHaptics())
        let size = CGSize(width: 390, height: 844)

        // A held run takes no touch, so no run starts behind an ad.
        session.suspend()
        session.beginTouch(x: 195, size: size, now: 10, seed: 11)
        #expect(session.phase == .ready)
        session.resume()
        session.beginTouch(x: 195, size: size, now: 11, seed: 11)
        #expect(session.phase == .running)

        // A run in progress that is held does not fall on while the app is away.
        session.endTouch(now: 11)
        #expect(session.isPaused)
        var now: TimeInterval = 11
        for _ in 0..<30 {
            now += 1.0 / 60
            session.update(at: now, size: size)
        }
        let score = session.score
        session.suspend()
        for _ in 0..<600 {
            now += 1.0 / 60
            session.update(at: now, size: size)
        }
        #expect(session.phase == .running)
        #expect(session.score == score)
        session.resume()
        // It was paused by the lifted finger, so it is still held after the
        // app comes back: only touching the screen carries it on.
        #expect(session.isPaused)
    }
}
