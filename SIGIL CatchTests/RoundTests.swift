import CoreGraphics
import Foundation
import Testing
@testable import SIGIL_Catch

struct RoundTests {
    @Test func theMusicStepsUpGentlyEachRound() {
        #expect(GameAudio.roundSpeed(forRound: 1) == 1)
        // The second round is barely quicker, so it does not run people over.
        #expect(GameAudio.roundSpeed(forRound: 2) < 1.05)
        // A player can still reach the later rounds, and the pace never runs
        // away past its cap.
        #expect(GameAudio.roundSpeed(forRound: 9) < 1.3)
        #expect(GameAudio.roundSpeed(forRound: 40) <= 1.3)
        var previous: Float = 0
        for round in 1...40 {
            let speed = GameAudio.roundSpeed(forRound: round)
            #expect(speed >= previous)
            previous = speed
        }
    }

    @Test @MainActor func theCountdownIsThereAtTimes() {
        // A player's first runs count down every round.
        #expect(GameSession.showsCountdown(round: 2, runsPlayed: 0))
        #expect(GameSession.showsCountdown(round: 7, runsPlayed: 2))
        // After that every third round counts, not all of them.
        #expect(GameSession.showsCountdown(round: 3, runsPlayed: 9))
        #expect(GameSession.showsCountdown(round: 6, runsPlayed: 4))
        #expect(!GameSession.showsCountdown(round: 4, runsPlayed: 9))
        #expect(!GameSession.showsCountdown(round: 5, runsPlayed: 4))
    }

    /// Runs the field on until the round's breather has started, which is the
    /// moment the screenshots show: the tiles are held and the count runs.
    @MainActor private func runUntilRoundBreak(
        _ session: GameSession,
        size: CGSize,
        from start: TimeInterval
    ) -> TimeInterval {
        var now = start
        var guardCount = 0
        while session.roundBreakRemaining == 0 && now < start + 120 && guardCount < 20_000 {
            now += 1.0 / 60.0
            guardCount += 1
            session.update(at: now, size: size)
        }
        return now
    }

    @MainActor @Test func eachRoundIsTheOneAfterTheLast() {
        let defaults = UserDefaults(suiteName: "sigil-catch-rounds-\(UUID().uuidString)")!
        let session = GameSession(defaults: defaults)
        let size = CGSize(width: 390, height: 844)
        session.beginTouch(x: size.width / 2, size: size, now: 0, seed: 5)

        // Two round hand-overs in a row, each of which the run has to work
        // through before the next one can arrive: the numbers are 2 and 3, never
        // 2 twice, whatever the music counts under the run.
        session.beginRound()
        var now = runUntilRoundBreak(session, size: size, from: 0)
        #expect(session.round == 2)

        // The break runs out and the field carries on.
        var waited = 0
        while session.roundBreakRemaining > 0 && waited < 600 {
            now += 1.0 / 60.0
            waited += 1
            session.update(at: now, size: size)
        }
        #expect(session.roundBreakRemaining == 0)

        session.beginRound()
        now = runUntilRoundBreak(session, size: size, from: now)
        #expect(session.round == 3)
    }

    @MainActor @Test func theOrbStillFollowsTheHandWhileARoundIsWaiting() {
        let defaults = UserDefaults(suiteName: "sigil-catch-break-\(UUID().uuidString)")!
        let session = GameSession(defaults: defaults)
        let size = CGSize(width: 390, height: 844)
        session.beginTouch(x: size.width / 2, size: size, now: 0, seed: 5)

        session.beginRound()
        var now = runUntilRoundBreak(session, size: size, from: 0)
        #expect(session.roundBreakRemaining > 0)

        // The tiles are held, but the hand still owns the orb: a drag during the
        // count moves it, and the field is drawn while it moves.
        let startX = session.ballX
        let targetX: CGFloat = startX < size.width / 2 ? size.width - 90 : 90
        var steering = DragSteering(startX: startX, size: size)
        steering.steer(session, toward: targetX)
        var frames = 0
        while frames < 40 && abs(session.ballX - targetX) > 1 {
            now += 1.0 / 60.0
            frames += 1
            session.update(at: now, size: size)
            if abs(session.ballX - targetX) > 1 {
                #expect(session.isFieldMoving, "the orb is on its way, so the field is drawn")
            }
        }
        #expect(abs(session.ballX - targetX) < 2)
        #expect(session.roundBreakRemaining > 0, "the breather is still running")
    }
}
