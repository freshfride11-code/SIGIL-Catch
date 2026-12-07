import AVFoundation
import Foundation
import Testing
@testable import SIGIL_Catch

struct SongLoopTests {
    // MARK: Song rotation

    @Test func everyTrackPlaysOnceBeforeAnyPlayTwice() {
        let tracks = (1...5).map { "track_\($0)" }
        var rotation = SongRotation()
        var rng = SeedableRandomNumberGenerator(seed: 11)
        var played: [String] = []
        for _ in 0..<5 {
            let pick = rotation.choose(from: tracks, using: &rng)
            #expect(pick != nil)
            played.append(pick!)
            rotation.notePlayed(pick!)
        }
        // A first cycle hears all five, and none of them twice.
        #expect(Set(played) == Set(tracks))
        #expect(played.count == tracks.count)
    }

    @Test func coverageHoldsAcrossManyCyclesWithAFullCatalogue() {
        let tracks = (1...30).map { "track_\($0)" }
        var rotation = SongRotation()
        var rng = SeedableRandomNumberGenerator(seed: 27)
        var played: [String] = []
        for _ in 0..<60 {
            let pick = rotation.choose(from: tracks, using: &rng)!
            played.append(pick)
            rotation.notePlayed(pick)
        }
        // First thirty runs are the whole catalogue: everything gets a turn.
        #expect(Set(played.prefix(30)) == Set(tracks))
        // And nothing at all is heard three times while things wait.
        let counts = Dictionary(played.map { ($0, 1) }, uniquingKeysWith: +)
        #expect(counts.values.max()! <= 2)
        #expect(counts.values.min()! == 2)
    }

    @Test func aTrackIsNotRepeatedSoonWhileOthersWait() {
        let tracks = (1...8).map { "track_\($0)" }
        var rotation = SongRotation()
        var rng = SeedableRandomNumberGenerator(seed: 5)
        var played: [String] = []
        for _ in 0..<40 {
            let pick = rotation.choose(from: tracks, using: &rng)!
            played.append(pick)
            rotation.notePlayed(pick)
        }
        // With eight tracks, a repeat sits at least three other tracks away.
        for index in played.indices {
            let id = played[index]
            for gap in 1...3 {
                let earlier = index - gap
                guard earlier >= 0 else { continue }
                #expect(played[earlier] != id, "\(id) repeated after only \(gap) tracks")
            }
        }
    }

    @Test func aSingleTrackStillPlays() {
        var rotation = SongRotation()
        var rng = SeedableRandomNumberGenerator(seed: 2)
        #expect(rotation.choose(from: ["only"], using: &rng) == "only")
        rotation.notePlayed("only")
        #expect(rotation.choose(from: ["only"], using: &rng) == "only")
        #expect(rotation.choose(from: [], using: &rng) == nil)
    }

    @Test func theRecommendationOnlyOrdersTheTracksThatHavePlayedLeast() {
        let tracks = ["a", "b", "c"]
        var rotation = SongRotation()
        var rng = SeedableRandomNumberGenerator(seed: 8)
        rotation.notePlayed("a")
        rotation.notePlayed("b")
        rotation.notePlayed("c")
        rotation.notePlayed("a")
        rotation.notePlayed("a")
        // b and c have played least, but the preference names a, which has played
        // most: taste must not pull a track back before the others have a turn.
        for _ in 0..<40 {
            let pick = rotation.choose(from: tracks, preferring: "a", using: &rng)
            #expect(pick == "b" || pick == "c")
        }
    }

    @Test func theCatalogueSizeDecidesHowPatientTheRotationIs() {
        // The marks the app is planned around: a handful now, then thirty, fifty,
        // a hundred, two hundred, five hundred and a thousand tracks.
        #expect(SongRotation.Tier.of(librarySize: 9) == .handful)
        #expect(SongRotation.Tier.of(librarySize: 30) == .growing)
        #expect(SongRotation.Tier.of(librarySize: 50) == .catalogue)
        #expect(SongRotation.Tier.of(librarySize: 120) == .deep)
        #expect(SongRotation.Tier.of(librarySize: 250) == .library)
        #expect(SongRotation.Tier.of(librarySize: 600) == .archive)
        #expect(SongRotation.Tier.of(librarySize: 1_000) == .endless)
        // A bigger catalogue waits longer before repeating, and leans less on taste.
        let tiers = SongRotation.Tier.allCases
        for (earlier, later) in zip(tiers, tiers.dropFirst()) {
            #expect(later.recentWindow > earlier.recentWindow)
            #expect(later.tasteWeight < earlier.tasteWeight)
        }
    }

    @Test func theRotationIsKeptBetweenLaunches() throws {
        var rotation = SongRotation()
        rotation.notePlayed("a")
        rotation.notePlayed("b")
        rotation.notePlayed("a")
        let data = try JSONEncoder().encode(rotation)
        let restored = try JSONDecoder().decode(SongRotation.self, from: data)
        #expect(restored == rotation)
        #expect(restored.plays["a"] == 2)
        #expect(restored.recent.first == "a")
    }

    @Test func aLaunchDoesNotOpenOnTheSongTheLastOneEndedOn() {
        let tracks = (1...6).map { "track_\($0)" }
        var rotation = SongRotation()
        var rng = SeedableRandomNumberGenerator(seed: 13)
        for last in tracks {
            // What the app does on a launch: the song the session ended on goes
            // to the front of what was heard recently without counting a play.
            rotation.noteHeard(last)
            for _ in 0..<20 {
                #expect(rotation.choose(from: tracks, using: &rng) != last)
            }
        }
    }

    @Test func aSongIsNotHeardAgainUntilTheRestOfTheHandfulHavePlayed() {
        // Six songs, so the window is the whole catalogue: every other song
        // plays before a song comes back, which is what "stretch the shuffle
        // out" means with a handful of tracks.
        let tracks = (1...6).map { "track_\($0)" }
        var rotation = SongRotation()
        var rng = SeedableRandomNumberGenerator(seed: 19)
        var played: [String] = []
        for _ in 0..<18 {
            let pick = rotation.choose(from: tracks, using: &rng)!
            played.append(pick)
            rotation.notePlayed(pick)
        }
        for index in played.indices {
            for gap in 1..<5 {
                let earlier = index - gap
                guard earlier >= 0 else { continue }
                #expect(
                    played[earlier] != played[index],
                    "\(played[index]) came back after only \(gap) other songs"
                )
            }
        }
    }

    @Test func tasteIsANudgeAndNeverHoldsASongInPlace() {
        // Taste names the song that has played most, so the coverage rule must
        // still carry the run through the songs that are due, one at a time.
        let tracks = (1...6).map { "track_\($0)" }
        var rotation = SongRotation()
        var rng = SeedableRandomNumberGenerator(seed: 23)
        rotation.notePlayed("track_1")
        rotation.notePlayed("track_1")
        rotation.notePlayed("track_1")
        var played: [String] = []
        for _ in 0..<12 {
            let pick = rotation.choose(from: tracks, preferring: "track_1", using: &rng)!
            played.append(pick)
            rotation.notePlayed(pick)
        }
        // The first run of the cycle is not the favourite: one of the five due
        // songs starts it off instead.
        #expect(played.first != "track_1")
    }

    // MARK: Seamless loops

    /// A song with a steady beat and a fade-out at the end, like a real track.
    private func makeSong(seconds: Double, sampleRate: Double = 44_100, bpm: Double = 120) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let frames = AVAudioFrameCount(sampleRate * seconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let beat = sampleRate * 60 / bpm
        for channel in 0..<2 {
            let samples = buffer.floatChannelData![channel]
            for index in 0..<Int(frames) {
                let time = Double(index) / sampleRate
                let beatPhase = (Double(index) / beat).truncatingRemainder(dividingBy: 1)
                let pulse = exp(-beatPhase * 6)
                // A fade-out over the last 5 seconds.
                let remaining = seconds - time
                let fade = remaining < 5 ? max(0, remaining / 5) : 1
                samples[index] = Float((0.2 + 0.5 * pulse) * fade * sin(2 * Double.pi * 220 * time))
            }
        }
        return buffer
    }

    @Test func aSongLoopsForMostOfItsLengthRatherThanAtTwoMinutes() {
        let song = makeSong(seconds: 180)
        let seam = LoopPlanner.seam(for: song, beatsPerMinute: 120)
        // The loop runs to near the end of the song, not to a fixed 120 s cut.
        #expect(Double(seam.length) / 44_100 > 170)
        #expect(seam.length <= song.frameLength)
        // The loop is a whole number of bars.
        let bar = 44_100 * 60 / 120 * 4
        #expect(Int(seam.length) % Int(bar) == 0)
        #expect(seam.crossfade == AVAudioFrameCount(bar))
    }

    @Test func theSeamKeepsAwayFromASongThatFadesOut() {
        let song = makeSong(seconds: 150)
        let seam = LoopPlanner.seam(for: song, beatsPerMinute: 120)
        let sampleRate = 44_100.0
        let loopEnd = Double(seam.start + seam.length) / sampleRate
        let songSeconds = Double(song.frameLength) / sampleRate
        // The last five seconds are the fade, and the seam is not placed in them.
        #expect(loopEnd < songSeconds - 4)
    }

    @Test func applyingTheLoopHandsTheTailOverIntoTheStart() {
        let song = makeSong(seconds: 120)
        let seam = LoopPlanner.seam(for: song, beatsPerMinute: 120)
        let loop = LoopPlanner.apply(seam, to: song)
        #expect(loop.frameLength == AVAudioFrameCount(seam.length) - seam.crossfade)
        // The first sample is a mix of the head and the tail, so the wrap is a
        // hand-over rather than a jump back to the song's opening.
        let head = loop.floatChannelData![0][0]
        #expect(head.isFinite)
        #expect(head != 0)
    }

    @Test func aShortRecordingStillLoopsWhole() {
        let song = makeSong(seconds: 12)
        let seam = LoopPlanner.seam(for: song, beatsPerMinute: 120)
        #expect(seam.length > 0)
        #expect(seam.length <= song.frameLength)
        #expect(seam.crossfade > 0)
    }

    @Test func theTempoOfAPulsingSongIsMeasuredFromItsLoudness() {
        let song = makeSong(seconds: 40, bpm: 128)
        let measured = LoopPlanner.estimateBeatsPerMinute(song)
        #expect(measured != nil)
        // The pulse repeats every beat, so the estimate lands on the beat or a
        // whole multiple of it, which is the same tempo felt at another level.
        guard let measured else { return }
        #expect(measured > 55 && measured < 200)
    }

    // MARK: Rounds

    @Test func aLongSongIsCutIntoPartsToPlayAsRounds() {
        let song = makeSong(seconds: 180)
        let seams = LoopPlanner.sectionSeams(of: song, beatsPerMinute: 120)
        #expect(seams.count > 1)
        let bar = 44_100 * 60 / 120 * 4
        let opening = seams[0]
        for seam in seams.dropFirst() {
            // A part is whole bars, inside the song, and after the intro the
            // seam found, so no round sits in the fade-in.
            #expect(Int(seam.length) % Int(bar) == 0)
            #expect(seam.start >= opening.start)
            #expect(seam.start + seam.length <= song.frameLength)
            #expect(seam.beatsPerMinute == 120)
        }
        // The parts do not overlap: a round never plays two parts at once.
        let parts = seams.dropFirst().sorted { $0.start < $1.start }
        for (earlier, later) in zip(parts, parts.dropFirst()) {
            #expect(earlier.start + earlier.length <= later.start)
        }
    }

    @Test func aPartIsALoopOfItsOwnAndLeavesTheSongAlone() {
        let song = makeSong(seconds: 180)
        let length = song.frameLength
        guard let seam = LoopPlanner.sectionSeams(of: song, beatsPerMinute: 120).last,
              let part = LoopPlanner.section(of: song, seam: seam) else {
            Issue.record("no part was cut from the song")
            return
        }
        #expect(part.frameLength > 0)
        #expect(part.frameLength == seam.length - seam.crossfade)
        // The song is untouched, so its next part can be cut from it.
        #expect(song.frameLength == length)
    }

    @Test func everyPartLastsLongEnoughToPlayAWholeRound() {
        let song = makeSong(seconds: 180)
        let seams = LoopPlanner.sectionSeams(of: song, beatsPerMinute: 120)
        // A round is a whole part of the song: no part ends after a phrase, so
        // the first round lasts about a minute and a half rather than seconds.
        #expect(seams.count <= 3)
        for seam in seams {
            #expect(Double(seam.length) / 44_100 >= 70)
        }
    }

    @Test func aShortSongStillHasOnePartToPlay() {
        let song = makeSong(seconds: 50)
        let seams = LoopPlanner.sectionSeams(of: song, beatsPerMinute: 120)
        #expect(seams.count >= 1)
        #expect(seams.allSatisfy { $0.length > 0 })
    }
}
