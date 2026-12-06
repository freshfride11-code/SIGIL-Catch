import Foundation

/// How a run stands against the other players on the best-score leaderboard.
///
/// The marks are shares of the field: a run that is better than 35% of the
/// players has passed the score at the rank where 35% of them sit below it. Each
/// mark is shown once in a run, as a banner over the field so the run carries
/// on underneath it.
enum ScorePercentile {
    /// From a first taste of the field to the very top. A run passes each one
    /// in turn as its score climbs.
    static let marks = [20, 35, 60, 80, 95]

    /// True when `percent` is a share the game celebrates.
    static func isMark(_ percent: Int) -> Bool {
        marks.contains(percent)
    }

    /// The score at `rank` on a board of `players`, where rank 1 is the best
    /// player: a run better than `percent` of the players has passed the score
    /// at rank `players * (100 - percent) / 100`.
    static func rank(for percent: Int, players: Int) -> Int {
        guard players > 0 else { return 1 }
        let share = Double(min(max(percent, 0), 99)) / 100
        let rank = Int((Double(players) * (1 - share)).rounded())
        return min(max(rank, 1), players)
    }
    /// The marks `score` has passed that have not been shown yet. A run that
    /// jumps over several at once passes them all: the highest is the one its
    /// banner shouts, and the ones below it are behind it now.
    static func passed(score: Int, by marks: [PercentileMark], shown: Set<Int>) -> [PercentileMark] {
        marks.filter { score >= $0.score && !shown.contains($0.percent) }
    }
}

/// One mark and the score a run passes to be better than that share of the
/// players on the leaderboard.
struct PercentileMark: Equatable, Hashable {
    let percent: Int
    let score: Int

    /// What the banner shouts, in the game's own type.
    var headline: String { "TOP \(percent)%" }

    /// The line under it, in the game's own voice.
    var subtitle: String { "Better than \(percent)% of players" }
}
