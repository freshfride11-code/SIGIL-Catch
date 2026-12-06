import Foundation
import Testing
@testable import SIGIL_Catch

struct PercentileTests {
    // MARK: Marks

    @Test func theMarksRunFromAFirstTasteToTheTop() {
        #expect(ScorePercentile.marks == [20, 35, 60, 80, 95])
        #expect(ScorePercentile.isMark(35))
        #expect(!ScorePercentile.isMark(50))
    }

    @Test func aMarkSitsAtTheRankWhereItsShareOfPlayersIsBelowIt() {
        // Better than 95% of a hundred players is rank 5, and 20% is rank 80.
        #expect(ScorePercentile.rank(for: 95, players: 100) == 5)
        #expect(ScorePercentile.rank(for: 20, players: 100) == 80)
        #expect(ScorePercentile.rank(for: 60, players: 100) == 40)
        // A board with no players has no rank to offer, and a rank never falls
        // past the last player on the board.
        #expect(ScorePercentile.rank(for: 35, players: 0) == 1)
        #expect(ScorePercentile.rank(for: 20, players: 1) == 1)
    }

    @Test func aMarkSaysWhatTheRunBeat() {
        let mark = PercentileMark(percent: 35, score: 4_200)
        #expect(mark.headline == "TOP 35%")
        #expect(mark.subtitle == "Better than 35% of players")
    }

    // MARK: What a run has passed

    @Test func aRunShowsOnlyTheMarksItPassed() {
        let marks = [
            PercentileMark(percent: 20, score: 300),
            PercentileMark(percent: 35, score: 900),
            PercentileMark(percent: 60, score: 2_400)
        ]
        #expect(ScorePercentile.passed(score: 200, by: marks, shown: []).isEmpty)
        #expect(ScorePercentile.passed(score: 950, by: marks, shown: []).map(\.percent) == [20, 35])
        #expect(ScorePercentile.passed(score: 5_000, by: marks, shown: []).map(\.percent) == [20, 35, 60])
    }

    @Test func aMarkIsNeverShownTwiceInARun() {
        let marks = [
            PercentileMark(percent: 20, score: 300),
            PercentileMark(percent: 35, score: 900)
        ]
        let passed = ScorePercentile.passed(score: 5_000, by: marks, shown: [20])
        #expect(passed.map(\.percent) == [35])
        // A run with no board at all has nothing to pass, so it shows no mark
        // rather than an invented percentage.
        #expect(ScorePercentile.passed(score: 5_000, by: [], shown: []).isEmpty)
    }
}
