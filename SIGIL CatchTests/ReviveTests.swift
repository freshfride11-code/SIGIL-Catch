import Foundation
import Testing
@testable import SIGIL_Catch

struct ReviveTests {
    @MainActor @Test func aRevivedRunWaitsForTheHandThenCountsThreeBeforeItFalls() {
        let size = CGSize(width: 390, height: 844)
        let defaults = UserDefaults(suiteName: "sigil-catch-revive-\(UUID().uuidString)")!
        let session = GameSession(defaults: defaults, haptics: RecordingHaptics())
        session.beginTouch(x: 100, size: size, now: 0, seed: 7)
        var now: TimeInterval = 0
        while session.phase == .running && now < 30 {
            now += 1.0 / 60
            session.update(at: now, size: size)
        }
        #expect(session.phase == .gameOver)

        session.revive(at: now)
        #expect(session.phase == .running)
        #expect(session.revivePending)
        #expect(session.reviveCountdownRemaining == 0)

        // The field holds until the player's hand is back on the screen.
        for _ in 0..<90 {
            now += 1.0 / 60
            session.update(at: now, size: size)
        }
        #expect(session.revivePending)
        #expect(session.reviveCountdownRemaining == 0)
        #expect(session.phase == .running)

        session.beginTouch(x: 195, size: size, now: now)
        #expect(!session.revivePending)
        #expect(session.reviveCountdownRemaining == GameSession.reviveCountdownSeconds)

        // The 3, 2, 1 countdown runs before the tiles fall again.
        for _ in 0..<200 {
            now += 1.0 / 60
            session.update(at: now, size: size)
        }
        #expect(session.reviveCountdownRemaining == 0)
        #expect(session.phase == .running)
        #expect(!session.revivePending)
    }
}
