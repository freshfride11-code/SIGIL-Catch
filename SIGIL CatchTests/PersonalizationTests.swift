import Foundation
import Testing
@testable import SIGIL_Catch

struct PersonalizationTests {
    // MARK: Regional blend

    @Test func regionalWeightWaitsForFiveInstallsThenGrowsSlowly() {
        #expect(RecommendationScoring.regionalWeight(installations: 0) == 0)
        #expect(RecommendationScoring.regionalWeight(installations: 4) == 0)
        #expect(abs(RecommendationScoring.regionalWeight(installations: 5) - 0.2) < 1e-9)
        #expect(RecommendationScoring.regionalWeight(installations: 500) < 1)
    }

    @Test func regionalSmoothingIsConfigurable() {
        #expect(abs(RecommendationScoring.regionalWeight(installations: 5, smoothing: 5) - 0.5) < 1e-9)
    }

    @Test func aRegionalAggregateCannotOverwhelmTheGlobalMixAtFiveInstalls() {
        let regional = ["afrobeat": RecommendationTally(positive: 100, negative: 0, exposures: 100)]
        let weight = RecommendationScoring.regionalWeight(installations: 5)
        let score = RecommendationScoring.blendedScore(id: "afrobeat", global: [:], regional: regional, weight: weight)
        // Global prior is neutral (0.5); the regional mean is about 0.99 at weight 0.2.
        #expect(score > 0.5)
        #expect(score < 0.62)
    }

    @Test func posteriorMeanStartsNeutralAndMovesWithEvidence() {
        #expect(RecommendationScoring.posteriorMean(nil) == 0.5)
        let liked = RecommendationTally(positive: 8, negative: 0, exposures: 8)
        #expect(RecommendationScoring.posteriorMean(liked) > 0.8)
    }

    // MARK: Choosing

    @Test func choiceNeverRepeatsTheLastArrangementWhenAnotherIsAvailable() {
        var rng = SeedableRandomNumberGenerator(seed: 9)
        for _ in 0..<200 {
            let pick = RecommendationScoring.choose(
                candidates: ["song", "afrobeat"],
                avoiding: "song",
                global: [:],
                regional: [:],
                weight: 0,
                using: &rng
            )
            #expect(pick == "afrobeat")
        }
    }

    @Test func aSingleArrangementIsStillPlayed() {
        var rng = SeedableRandomNumberGenerator(seed: 4)
        let pick = RecommendationScoring.choose(
            candidates: ["song"],
            avoiding: "song",
            global: [:],
            regional: [:],
            weight: 0,
            using: &rng
        )
        #expect(pick == "song")
    }

    @Test func noCandidatesMeansNoRecommendation() {
        var rng = SeedableRandomNumberGenerator(seed: 4)
        let pick = RecommendationScoring.choose(
            candidates: [],
            avoiding: nil,
            global: [:],
            regional: [:],
            weight: 0,
            using: &rng
        )
        #expect(pick == nil)
    }

    @Test func explorationKeepsEveryCandidateReachable() {
        var rng = SeedableRandomNumberGenerator(seed: 17)
        let liked = ["song": RecommendationTally(positive: 20, negative: 0, exposures: 20)]
        var seen = Set<String>()
        for _ in 0..<2_000 {
            if let pick = RecommendationScoring.choose(
                candidates: ["song", "afrobeat", "layered_loop"],
                avoiding: nil,
                global: liked,
                regional: [:],
                weight: 0,
                using: &rng
            ) {
                seen.insert(pick)
            }
        }
        #expect(seen.count == 3)
    }

    // MARK: On-device provider

    @MainActor @Test func personalizationOffRecommendsNothingAndStoresNothing() async {
        let defaults = UserDefaults(suiteName: "sigil-catch-rec-\(UUID().uuidString)")!
        let recommender = LocalMusicRecommender(defaults: defaults)
        let answer = await recommender.recommendation(for: RecommendationContext(
            regionCode: "GB",
            candidateIDs: ["song"],
            recentArrangementIDs: [],
            personalizationEnabled: false
        ))
        #expect(answer == nil)
        #expect(recommender.cachedRecommendation() == nil)
    }

    @MainActor @Test func aRecommendationIsCachedAndNamesOnlyACandidate() async {
        let defaults = UserDefaults(suiteName: "sigil-catch-rec-\(UUID().uuidString)")!
        let recommender = LocalMusicRecommender(defaults: defaults)
        let answer = await recommender.recommendation(for: RecommendationContext(
            regionCode: nil,
            candidateIDs: ["song", "afrobeat"],
            recentArrangementIDs: [],
            personalizationEnabled: true
        ))
        #expect(["song", "afrobeat"].contains(answer?.arrangementID ?? ""))
        #expect(recommender.cachedRecommendation() == answer)
    }

    @MainActor @Test func aMilestoneCountsAsKeepingTheTrack() async {
        let defaults = UserDefaults(suiteName: "sigil-catch-milestone-\(UUID().uuidString)")!
        let recommender = LocalMusicRecommender(defaults: defaults)
        await recommender.record(.arrangementSelected("song"))
        await recommender.record(.playbackMilestone("song"))
        let tallies = recommender.tallies()
        #expect(tallies["song"]?.positive == 1)
        #expect(tallies["song"]?.exposures == 1)
        // A track a run got somewhere with now scores above one nothing has
        // played, so the mix follows what the player plays well with.
        #expect(RecommendationScoring.posteriorMean(tallies["song"])
                    > RecommendationScoring.posteriorMean(nil))
    }

    @MainActor @Test func unknownIdentifiersAreRejectedBeforeAnyUse() async {
        let defaults = UserDefaults(suiteName: "sigil-catch-rec-\(UUID().uuidString)")!
        let recommender = LocalMusicRecommender(defaults: defaults)
        let answer = await recommender.recommendation(for: RecommendationContext(
            regionCode: nil,
            candidateIDs: ["../../evil.sh", "song"],
            recentArrangementIDs: [],
            personalizationEnabled: true
        ))
        #expect(answer?.arrangementID == "song")
    }

    @MainActor @Test func resetForgetsWhatTheDeviceLearned() async {
        let defaults = UserDefaults(suiteName: "sigil-catch-rec-\(UUID().uuidString)")!
        let recommender = LocalMusicRecommender(defaults: defaults)
        _ = await recommender.recommendation(for: RecommendationContext(
            regionCode: nil,
            candidateIDs: ["song"],
            recentArrangementIDs: [],
            personalizationEnabled: true
        ))
        await recommender.record(.arrangementSelected("song"))
        #expect(recommender.cachedRecommendation() != nil)

        recommender.resetStoredData()
        #expect(recommender.cachedRecommendation() == nil)
    }

    // MARK: Themes

    @Test func theLookOrderIsAPermutationThatKeepsTheOpeningLook() {
        for seed: UInt64 in [1, 2, 99, 12_345] {
            let order = GameThemes.lookOrder(seed: seed)
            #expect(order.first == 0)
            #expect(Set(order) == Set(GameThemes.all.indices))
        }
    }

    @Test func aRunsLookOrderIsReproducibleFromItsSeed() {
        #expect(GameThemes.lookOrder(seed: 7) == GameThemes.lookOrder(seed: 7))
    }

    @Test func theOriginalLooksKeepTheirUnlockThresholds() {
        let original: [String: Int] = [
            "neon_jelly": 0, "biscuit": 10, "toy_box": 20, "candy_shop": 30,
            "glass_lagoon": 40, "cozy_knit": 50, "frozen_aurora": 60, "gem_vault": 70
        ]
        for theme in GameThemes.all {
            if let unlock = original[theme.key] {
                #expect(theme.unlockPerfects == unlock, "\(theme.key) moved")
            }
        }
    }
}
