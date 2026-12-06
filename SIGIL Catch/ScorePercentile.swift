import Foundation

/// How a run stands against the other players, in the game's own scores.
///
/// The marks are the game's own: a run that passes a mark's score is better
/// than that share of the players, so the banner is a moment in a run rather
/// than a read of a leaderboard. Nothing here is linked to Game Center and
/// nothing is sent anywhere; a mark is only shown on some runs, so it is a
/// moment rather than a constant reading.
enum ScorePercentile {
    /// From a first taste of the field to the very top, in the game's scores.
    static let table: [PercentileMark] = [
        PercentileMark(percent: 20, score: 20_000),
        PercentileMark(percent: 35, score: 50_000),
        PercentileMark(percent: 60, score: 120_000),
        PercentileMark(percent: 80, score: 300_000),
        PercentileMark(percent: 95, score: 750_000)
    ]

    /// The shares the game celebrates, in order.
    static let marks = [20, 35, 60, 80, 95]

    /// True when `percent` is a share the game celebrates.
    static func isMark(_ percent: Int) -> Bool {
        marks.contains(percent)
    }

    /// The marks `score` has passed that have not been shown yet. A run that
    /// jumps over several at once passes them all: the highest is the one its
    /// banner shouts, and the ones below it are behind it now.
    static func passed(score: Int, by marks: [PercentileMark], shown: Set<Int>) -> [PercentileMark] {
        marks.filter { score >= $0.score && !shown.contains($0.percent) }
    }
}

/// One mark and the score a run passes to be better than that share of the
/// players.
struct PercentileMark: Equatable, Hashable {
    let percent: Int
    let score: Int

    /// What the banner shouts, in the game's own type.
    var headline: String { "TOP \(percent)%" }

    /// The line under it, in the game's own voice.
    var subtitle: String { "Better than \(percent)% of players" }
}
