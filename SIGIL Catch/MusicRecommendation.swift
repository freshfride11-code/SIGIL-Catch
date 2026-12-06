import Foundation

// MARK: - Contract

/// What the recommender may choose from, and what it knows about the player.
/// Nothing here is a gameplay input: it only decides which eligible arrangement
/// plays next. Tile generation, pace, collisions, score, game-over timing, revive
/// eligibility and ads never read it.
struct RecommendationContext: Equatable {
    /// Coarse region code for a regional cohort, when one is available. Unused
    /// on-device in this version: regional aggregates come from a backend.
    var regionCode: String?
    /// Stable arrangement identifiers the app can play right now.
    var candidateIDs: [String]
    /// Most recent first. The arrangement played last is never repeated when
    /// another candidate exists.
    var recentArrangementIDs: [String]
    /// The player's switch. Off means no recommendation and no stored events.
    var personalizationEnabled: Bool
    /// The kind of music the player was listening to in another app, when the
    /// game may read it. It is one genre, on the device, and it only tilts the
    /// choice towards a track of that kind: it is never sent anywhere.
    var listeningGenre: String? = nil
}

enum RecommendationSource: String, Codable, Equatable {
    case cached
    case global
    case regionalBlend
    case fallback
}

/// A recommendation the client has validated against its own catalogue.
struct MusicRecommendation: Codable, Equatable {
    let arrangementID: String
    let source: RecommendationSource
    let recommendationID: String
}

enum RecommendationEvent: Equatable {
    /// The arrangement was chosen for a run. This is exposure only, not a
    /// preference: nothing about a missed tile, a low score or a death counts.
    case arrangementSelected(String)
    case playbackStarted(String)
    /// The run reached a milestone with this arrangement playing, so the player
    /// kept it. This is the one positive signal the game sends: it names the
    /// arrangement only, never a score, a missed tile or a failure reason.
    case playbackMilestone(String)
}

/// Gives the game a track suggestion. Every call is asynchronous and off the
/// frame path, and the game never waits on it: a run always starts from the
/// cached answer or the local random choice.
@MainActor
protocol MusicRecommendationProviding {
    /// The last validated answer kept on this device. Never waits on the network.
    func cachedRecommendation() -> MusicRecommendation?
    /// The cached pick as a playable arrangement, for the next run to prefer.
    func cachedArrangement() -> MusicArrangement?
    func recommendation(for context: RecommendationContext) async -> MusicRecommendation?
    func record(_ event: RecommendationEvent) async
    /// Forgets everything this device has learned about music choices.
    func resetStoredData()
}

// MARK: - Scoring

/// Feedback counts for one arrangement. Only explicit positive or negative
/// signals move the mean; exposures are counted so the system knows what it has
/// tried, but they are not treated as approval.
struct RecommendationTally: Codable, Equatable {
    var positive: Double = 0
    var negative: Double = 0
    var exposures: Double = 0
}

/// The smoothed, regional-blend scoring behind a recommendation.
///
/// - The global prior is a Beta(1, 1) posterior per arrangement: with no
///   evidence every arrangement is equally likely, so nothing is invented.
/// - A regional cohort only counts once `regionalThreshold` distinct installs
///   have contributed (the fifth one). Its weight is `n / (n + smoothing)`,
///   so at five installs it has influence (0.2 with the default smoothing)
///   but cannot overwhelm the global mix.
/// - A small exploration share keeps newly added tracks in rotation, and the
///   arrangement just played is never repeated when another one is available.
enum RecommendationScoring {
    /// Pseudo-count weight of the global prior in the regional blend.
    static let regionalSmoothing: Double = 20
    /// Distinct eligible installations needed before a regional cohort applies.
    static let regionalThreshold = 5
    /// Share of choices made uniformly at random, to keep discovering tracks.
    static let explorationShare: Double = 0.15

    /// Weight of the regional aggregate for `installations` distinct installs:
    /// zero below the threshold, then n / (n + smoothing), capped at 1.
    static func regionalWeight(
        installations: Int,
        smoothing: Double = regionalSmoothing,
        threshold: Int = regionalThreshold
    ) -> Double {
        guard installations >= threshold, smoothing > 0 else { return 0 }
        let n = Double(installations)
        return min(1, n / (n + smoothing))
    }

    /// Posterior mean of a Beta(1 + positive, 1 + negative) belief.
    static func posteriorMean(_ tally: RecommendationTally?) -> Double {
        let positive = tally?.positive ?? 0
        let negative = tally?.negative ?? 0
        return (1 + positive) / (2 + positive + negative)
    }

    static func blendedScore(
        id: String,
        global: [String: RecommendationTally],
        regional: [String: RecommendationTally],
        weight: Double
    ) -> Double {
        let clamped = min(max(weight, 0), 1)
        return (1 - clamped) * posteriorMean(global[id]) + clamped * posteriorMean(regional[id])
    }

    /// Picks one candidate. Unique, non-empty IDs only; `nil` when there are none.
    /// A genre the player has been listening to tilts the choice towards the
    /// game's own tracks of that kind: it is a nudge, never a rule, and the
    /// exploration share still reaches every track.
    static func choose<R: RandomNumberGenerator>(
        candidates: [String],
        avoiding recent: String?,
        global: [String: RecommendationTally],
        regional: [String: RecommendationTally],
        weight: Double,
        listeningGenre: String? = nil,
        genres: [String: String] = [:],
        using generator: inout R
    ) -> String? {
        var pool: [String] = []
        for id in candidates where !id.isEmpty && !pool.contains(id) {
            pool.append(id)
        }
        guard !pool.isEmpty else { return nil }
        if pool.count > 1, let recent, let index = pool.firstIndex(of: recent) {
            pool.remove(at: index)
        }

        if Double.random(in: 0..<1, using: &generator) < explorationShare {
            return pool.randomElement(using: &generator)
        }

        let scored: [(String, Double)] = pool.map { id in
            var score = blendedScore(id: id, global: global, regional: regional, weight: weight)
            if let listeningGenre, matches(listeningGenre, genres[id]) {
                score += genreBonus
            }
            return (id, score)
        }
        let best = scored.map { $0.1 }.max() ?? 0
        let leaders = scored.filter { abs($0.1 - best) < 1e-9 }.map { $0.0 }
        return leaders.randomElement(using: &generator)
    }

    /// How much a track of the kind the player listens to is nudged up: enough
    /// to tip a tie, never enough to overrule what the player has kept.
    static let genreBonus: Double = 0.12

    /// True when a track's kind is the kind the player was listening to. Only
    /// the kinds meet here: neither the player's title nor the artist is kept.
    static func matches(_ listeningGenre: String, _ trackGenre: String?) -> Bool {
        guard let trackGenre, !trackGenre.isEmpty else { return false }
        return trackGenre.localizedCaseInsensitiveContains(listeningGenre)
            || listeningGenre.localizedCaseInsensitiveContains(trackGenre)
    }
}

// MARK: - On-device provider

/// The recommender that runs on the phone. It keeps exposure counts and the
/// last answer in UserDefaults, and works with no network at all. Regional
/// aggregates are not on the device: they arrive from a backend, which is not
/// configured yet, so until then the global prior decides.
@MainActor
final class LocalMusicRecommender: MusicRecommendationProviding {
    private static let tallyKey = "sigil-catch-music-tallies-v1"
    private static let cacheKey = "sigil-catch-music-recommendation-v1"

    private let defaults: UserDefaults
    private var generator = SystemRandomNumberGenerator()

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func cachedRecommendation() -> MusicRecommendation? {
        load(MusicRecommendation.self, key: Self.cacheKey)
    }

    /// The cached pick as a playable arrangement, for the next run to prefer.
    func cachedArrangement() -> MusicArrangement? {
        cachedRecommendation().flatMap { MusicArrangement.withIdentifier($0.arrangementID) }
    }

    /// Keeps a validated answer for the next run to prefer.
    func store(_ recommendation: MusicRecommendation) {
        guard !recommendation.arrangementID.isEmpty else { return }
        save(recommendation, key: Self.cacheKey)
    }

    /// Exposure counts per arrangement, blended with a regional aggregate.
    func tallies() -> [String: RecommendationTally] {
        storedTallies()
    }

    func recommendation(for context: RecommendationContext) async -> MusicRecommendation? {
        guard context.personalizationEnabled else { return nil }
        // Every candidate is a track this app can play right now: the caller
        // builds the list from what is loaded, so a song sent off the songs page
        // is recommended like one from the build.
        let allowed = context.candidateIDs.filter { !$0.isEmpty }
        guard !allowed.isEmpty else { return nil }
        // No regional aggregate on the device yet, so the regional weight is zero.
        let weight = RecommendationScoring.regionalWeight(installations: 0)
        // The game's own songs carry their kind, so the music the player was
        // listening to tilts which of them plays next.
        let genres = Dictionary(
            MusicArrangement.allCases.map { ($0.identifier, $0.genre) },
            uniquingKeysWith: { first, _ in first }
        )
        guard let chosen = RecommendationScoring.choose(
            candidates: allowed,
            avoiding: context.recentArrangementIDs.first,
            global: storedTallies(),
            regional: [:],
            weight: weight,
            listeningGenre: context.listeningGenre,
            genres: genres,
            using: &generator
        ) else { return nil }
        let answer = MusicRecommendation(
            arrangementID: chosen,
            source: .global,
            recommendationID: UUID().uuidString
        )
        save(answer, key: Self.cacheKey)
        return answer
    }

    /// Counts an exposure for the arrangement a run started with, and one
    /// positive for the arrangement that carried a run to a milestone. Nothing
    /// else is a signal: a missed tile, a low score and a death never count.
    func record(_ event: RecommendationEvent) async {
        let id: String
        switch event {
        case .arrangementSelected(let value),
             .playbackStarted(let value),
             .playbackMilestone(let value):
            id = value
        }
        guard !id.isEmpty else { return }
        var tallies = storedTallies()
        var tally = tallies[id] ?? RecommendationTally()
        switch event {
        case .arrangementSelected, .playbackStarted:
            tally.exposures += 1
        case .playbackMilestone:
            tally.positive += 1
        }
        tallies[id] = tally
        save(tallies, key: Self.tallyKey)
    }

    /// Forgets everything this device has learned about music choices.
    func resetStoredData() {
        defaults.removeObject(forKey: Self.tallyKey)
        defaults.removeObject(forKey: Self.cacheKey)
    }

    // MARK: Storage

    private func storedTallies() -> [String: RecommendationTally] {
        load([String: RecommendationTally].self, key: Self.tallyKey) ?? [:]
    }

    private func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }
}
