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
}
