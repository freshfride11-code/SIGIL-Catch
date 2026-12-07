import Foundation

/// Which track a run plays, across runs.
///
/// A run can only hear one song, so this choice is what decides whether the
/// soundtrack feels like a soundtrack or like one track played again. The rule
/// is coverage first: no track plays a second time until every track the game
/// can play has played once. Within the group that has played least, the music
/// recommendation picks which one leads, so taste shapes the order of a cycle
/// but can never pull a track back early.
///
/// It also refuses to repeat anything from the last few runs, and how many
/// "last few" means grows with the catalogue, so a growing soundtrack never
/// comes down to three tracks taking turns while the rest wait.
struct SongRotation: Codable, Equatable {
    /// How the rotation behaves as the soundtrack grows. The sizes are the
    /// catalogue marks the game is planned around: a handful now, then thirty,
    /// fifty, a hundred, two hundred, five hundred and a thousand tracks.
    ///
    /// `recentWindow` is how many other tracks must play before one may play
    /// again, and `tasteWeight` is how strongly the recommendation may favour
    /// one unplayed track over another. Both grow with the catalogue: with a
    /// handful of songs the run has to revisit them, and taste should carry
    /// more of the choice; with a thousand songs there is always something
    /// unheard, so nothing needs to come round again soon.
    enum Tier: String, CaseIterable {
        /// Under 30 tracks: what the game has now.
        case handful
        /// 30 to 49.
        case growing
        /// 50 to 99.
        case catalogue
        /// 100 to 199.
        case deep
        /// 200 to 499.
        case library
        /// 500 to 999.
        case archive
        /// 1000 and up.
        case endless

        static func of(librarySize: Int) -> Tier {
            switch librarySize {
            case ..<30: .handful
            case ..<50: .growing
            case ..<100: .catalogue
            case ..<200: .deep
            case ..<500: .library
            case ..<1000: .archive
            default: .endless
            }
        }

        /// How many other tracks sit between two plays of the same one.
        ///
        /// The game has a handful of songs, so this is what keeps a run from
        /// hearing the same flow again: with six songs the window is the whole
        /// catalogue, and a song only comes back once every other one has had
        /// its turn. It grows with the catalogue so a big one still feels new.
        var recentWindow: Int {
            switch self {
            case .handful: 6
            case .growing: 12
            case .catalogue: 20
            case .deep: 32
            case .library: 48
            case .archive: 64
            case .endless: 80
            }
        }

        /// How much the recommendation may lean a choice among unplayed tracks.
        /// It is a nudge and never a hold: the coverage rule decides what a
        /// run hears, and taste only tips a tie between what is due.
        var tasteWeight: Double {
            switch self {
            case .handful: 0.3
            case .growing: 0.28
            case .catalogue: 0.25
            case .deep: 0.22
            case .library: 0.2
            case .archive: 0.18
            case .endless: 0.15
            }
        }
    }

    /// Plays counted per track identifier, which is what the coverage rule reads.
    private(set) var plays: [String: Int] = [:]
    /// Most recent first, one entry per track: a repeat is measured in other
    /// tracks played rather than in runs, because a run always has a track.
    private(set) var recent: [String] = []

    /// Long enough to cover the widest `Tier.recentWindow`.
    private static let maximumRecent = 96

    init() {}

    /// Counts a play, which raises the track's count and puts it at the front of
    /// what has been heard most recently.
    mutating func notePlayed(_ id: String) {
        guard !id.isEmpty else { return }
        plays[id, default: 0] += 1
        noteHeard(id)
    }

    /// Puts a track at the front of what has been heard most recently without
    /// counting a play. Used for the song a session ended on, so the next
    /// launch's first run does not open on the same one again.
    mutating func noteHeard(_ id: String) {
        guard !id.isEmpty else { return }
        recent.removeAll { $0 == id }
        recent.insert(id, at: 0)
        if recent.count > Self.maximumRecent {
            recent.removeLast(recent.count - Self.maximumRecent)
        }
    }

    /// The next track to play, or nil when there is nothing to play.
    ///
    /// - Parameter preferred: the track the music recommendation would like,
    ///   which only has a say among the tracks that have played least.
    func choose(
        from candidates: [String],
        preferring preferred: String? = nil,
        using generator: inout some RandomNumberGenerator
    ) -> String? {
        var seen = Set<String>()
        let library = candidates.filter { !$0.isEmpty && seen.insert($0).inserted }
        guard !library.isEmpty else { return nil }

        let tier = Tier.of(librarySize: library.count)
        // The window never bars the whole library: with one track to play, that
        // track plays.
        let window = min(tier.recentWindow, library.count - 1)
        let barred = Set(recent.prefix(max(0, window)))
        var pool = library.filter { !barred.contains($0) }
        if pool.isEmpty { pool = library }

        // Every track plays once before any plays twice. With a large catalogue
        // this is what a player hears: a new song each run, for a long while.
        let fewest = pool.map { plays[$0] ?? 0 }.min() ?? 0
        let leastPlayed = pool.filter { (plays[$0] ?? 0) == fewest }

        // Inside that group only taste decides, so the recommendation orders the
        // cycle without ever breaking the coverage rule.
        let boost = 1 + tier.tasteWeight
        let weights = leastPlayed.map { $0 == preferred ? boost : 1 }
        let total = weights.reduce(0, +)
        guard total > 0 else { return leastPlayed.first }
        var roll = Double.random(in: 0..<total, using: &generator)
        for (index, id) in leastPlayed.enumerated() {
            roll -= weights[index]
            if roll <= 0 { return id }
        }
        return leastPlayed.last
    }
}
