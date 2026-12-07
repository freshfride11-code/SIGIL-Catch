import Foundation
import Testing
@testable import SIGIL_Catch

struct PlayTogetherTests {
    // MARK: Scores

    @Test func aFriendScoreOnlyGoesUp() {
        let run: UInt64 = 42
        var shown = 0
        for score in [120, 340, 260, 900, 1_240] {
            shown = PlayTogether.rivalScore(
                after: PlayTogetherScore(seed: run, score: score, round: 1),
                on: run,
                shown: shown
            )
        }
        // The 260 that arrived after the 340 was a late message, not a loss.
        #expect(shown == 1_240)
    }

    @Test func anotherRunSaysNothingAboutThisOne() {
        let shown = PlayTogether.rivalScore(
            after: PlayTogetherScore(seed: 7, score: 9_999, round: 1),
            on: 8,
            shown: 410
        )
        #expect(shown == 410)
    }

    @Test func aRunThatIsNotSharedTakesNoScore() {
        let shown = PlayTogether.rivalScore(
            after: PlayTogetherScore(seed: 3, score: 800, round: 2),
            on: nil,
            shown: 0
        )
        #expect(shown == 0)
    }

    // MARK: Messages

    @Test func aRunThatStartsAgainTakesTheFriendScoreBackToZero() {
        let run: UInt64 = 5
        let atRestart = PlayTogether.rivalScore(
            after: PlayTogetherScore(seed: run, score: 0, round: 1),
            on: run,
            shown: 3_400
        )
        #expect(atRestart == 0)
    }

    @Test func aScoreTravelsAsTheRunAndTheScoreItIs() throws {
        let message = PlayTogetherScore(seed: 0xDEAD_BEEF, score: 12_340, round: 3)
        let data = try JSONEncoder().encode(message)
        let read = try JSONDecoder().decode(PlayTogetherScore.self, from: data)
        #expect(read.seed == 0xDEAD_BEEF)
        #expect(read.score == 12_340)
        #expect(read.round == 3)
        // A score is a few dozen bytes, so four a second costs nothing.
        #expect(data.count < 256)
    }

    @Test func theActivityCarriesTheRunsSeedAndItsOwnName() {
        let activity = PlayTogetherActivity(seed: 99)
        #expect(activity.seed == 99)
        #expect(!PlayTogetherActivity.activityIdentifier.isEmpty)
        #expect(activity.metadata.title?.isEmpty == false)
    }
}
