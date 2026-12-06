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

    @Test func aMarkIsAGamesOwnScoreAndNothingElse() {
        // The marks are the game's own scores, so a mark is a moment in a run
        // rather than a read of a leaderboard: nothing is linked to Game Center.
        #expect(ScorePercentile.table.map(\.percent) == ScorePercentile.marks)
        #expect(ScorePercentile.table.map(\.score) == [20_000, 50_000, 120_000, 300_000, 750_000])
        for (lower, higher) in zip(ScorePercentile.table, ScorePercentile.table.dropFirst()) {
            #expect(higher.score > lower.score)
            #expect(higher.percent > lower.percent)
        }
        // The middle mark is the one the game shows first: 50,000 points is
        // better than 35% of players.
        #expect(ScorePercentile.table[1].subtitle == "Better than 35% of players")
    }

    @Test func aMarkSaysWhatTheRunBeat() {
        let mark = PercentileMark(percent: 35, score: 50_000)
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
        // A run with no mark at all has nothing to pass, so it shows no mark
        // rather than an invented percentage.
        #expect(ScorePercentile.passed(score: 5_000, by: [], shown: []).isEmpty)
    }
}
