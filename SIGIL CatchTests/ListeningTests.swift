import Foundation
import Testing
@testable import SIGIL_Catch

struct ListeningTests {
    @Test func aGenreThePlayerListensToTipsTheChoiceTowardsItsOwnKind() {
        var rng = SeedableRandomNumberGenerator(seed: 3)
        var picks: [String] = []
        for _ in 0..<400 {
            if let pick = RecommendationScoring.choose(
                candidates: ["song", "afrobeat"],
                avoiding: nil,
                global: [:],
                regional: [:],
                weight: 0,
                listeningGenre: "Afrobeat",
                genres: ["song": "Pop", "afrobeat": "Afrobeat"],
                using: &rng
            ) {
                picks.append(pick)
            }
        }
        let afrobeat = picks.filter { $0 == "afrobeat" }.count
        #expect(afrobeat > picks.count * 3 / 4)
    }

    @Test func aGenreOnlyTipsTheChoiceAndNeverRulesIt() {
        // A kind that matches no game song leaves the neutral pick alone, so a
        // genre never overrules what the player has kept.
        var rng = SeedableRandomNumberGenerator(seed: 7)
        var picks = 0
        for _ in 0..<400 {
            if RecommendationScoring.choose(
                candidates: ["song", "afrobeat"],
                avoiding: nil,
                global: [:],
                regional: [:],
                weight: 0,
                listeningGenre: "Jazz",
                genres: ["song": "Pop", "afrobeat": "Afrobeat"],
                using: &rng
            ) == "song" {
                picks += 1
            }
        }
        #expect(picks > 100 && picks < 300)
    }

    @Test func onlyTheKindOfMusicIsCompared() {
        #expect(RecommendationScoring.matches("Afrobeat", "Afrobeat"))
        #expect(RecommendationScoring.matches("afro", "Afrobeat"))
        #expect(RecommendationScoring.matches("Pop & Rock", "Pop"))
        #expect(!RecommendationScoring.matches("Jazz", "Pop"))
        #expect(!RecommendationScoring.matches("Jazz", nil))
        #expect(!RecommendationScoring.matches("Jazz", ""))
    }

    @Test func theGameSongsCarryTheirOwnKind() {
        #expect(MusicArrangement.afrobeat.genre == "Afrobeat")
        #expect(MusicArrangement.song.genre == "Pop")
        #expect(Soundtrack.bundled(.afrobeat).genre == "Afrobeat")
        #expect(Soundtrack.uploaded("music_mine").genre == "Uploaded")
    }
}
