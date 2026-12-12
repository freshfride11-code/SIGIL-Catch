import CoreGraphics
import Foundation
import Testing

@testable import SIGIL_Catch

struct SongChartTests {
    /// A chart long enough to hold every shape the generator makes.
    private static let longBeats: Double = 320

    @Test func oneSongGivesOneChartOnEveryRun() {
        let first = SongChart.make(identifier: "sigil-song-one", beatsPerMinute: 128, beats: 160)
        let second = SongChart.make(identifier: "sigil-song-one", beatsPerMinute: 128, beats: 160)
        let another = SongChart.make(identifier: "sigil-song-two", beatsPerMinute: 128, beats: 160)

        #expect(first == second)
        #expect(first.tiles != another.tiles)
        // The same song is the same chart whatever the tempo it is played at:
        // the tempo only turns its beats into times.
        let faster = SongChart.make(identifier: "sigil-song-one", beatsPerMinute: 140, beats: 160)
        #expect(first.tiles == faster.tiles)
    }

    @Test func aChartIsCaughtInTheOrderOfItsBeats() {
        let chart = SongChart.make(
            identifier: "sigil-song-one",
            beatsPerMinute: 128,
            beats: Self.longBeats
        )
        #expect(chart.tiles.count > 100)
        for (earlier, later) in zip(chart.tiles, chart.tiles.dropFirst()) {
            #expect(later.beat > earlier.beat)
            #expect(later.id == earlier.id + 1)
        }
        // The first note waits for the song to open, so a run is never a tile
        // before it has heard anything.
        #expect(chart.tiles.first?.beat == SongChart.leadInBeats)
        // The chart covers the part it is played to and no more.
        #expect((chart.tiles.last?.beat ?? 0) <= Self.longBeats)
    }

    @Test func everyTileIsInTheFieldAndReachableFromTheOneBeforeIt() {
        let chart = SongChart.make(
            identifier: "sigil-song-one",
            beatsPerMinute: 128,
            beats: Self.longBeats
        )
        for tile in chart.tiles {
            #expect(SongChart.centreBounds.contains(tile.center))
            #expect(tile.width > 0 && tile.width < 0.5)
            #expect(SongChart.scaleSemitones.contains(tile.semitone))
        }
        for (earlier, later) in zip(chart.tiles, chart.tiles.dropFirst()) {
            // A tile is never a dive across the whole field: the orb is given
            // the beat between them to move one lane at most.
            #expect(abs(later.center - earlier.center) <= SongChart.centreStep + 0.001)
        }
    }

    @Test func aSongCarriesHeldNotesAndRibbons() {
        let chart = SongChart.make(
            identifier: "sigil-song-one",
            beatsPerMinute: 128,
            beats: Self.longBeats
        )
        let kinds = Set(chart.tiles.map(\.kind))
        #expect(kinds.contains(.normal))
        #expect(kinds.contains(.held))
        #expect(kinds.contains(.ribbon))

        // A held note is left for two to four beats, so the note after it waits
        // for the whole of it.
        for index in chart.tiles.indices where chart.tiles[index].kind == .held {
            let next = chart.tiles.indices.contains(index + 1) ? chart.tiles[index + 1] : nil
            guard let next else { continue }
            let gap = next.beat - chart.tiles[index].beat
            #expect(gap >= SongChart.heldBeats.min() ?? 2)
        }

        // A ribbon walks one lane at a time and turns at an edge.
        var run: [ChartTile] = []
        for tile in chart.tiles {
            if tile.kind == .ribbon {
                run.append(tile)
                continue
            }
            checkRibbon(run)
            run = []
        }
        checkRibbon(run)
    }

    private func checkRibbon(_ ribbon: [ChartTile]) {
        guard ribbon.count > 1 else { return }
        for (earlier, later) in zip(ribbon, ribbon.dropFirst()) {
            let step = abs(
                SongChart.lane(ofCentre: later.center) - SongChart.lane(ofCentre: earlier.center)
            )
            #expect(step == 1)
        }
    }

    @Test func aChartIsPlacedByTheSongsOwnClock() {
        let chart = SongChart.make(identifier: "sigil-song-one", beatsPerMinute: 120, beats: 64)
        let tile = chart.tiles[0]
        // Half a second a beat at 120: a note's time is its beat's time, so a
        // tile is placed by the music and never by a frame count.
        #expect(chart.noteTime(of: tile) == tile.beat * 0.5)
        #expect(SongChart.secondsPerBeat(beatsPerMinute: 120) == 0.5)
    }

    @Test func aPartThatIsShorterMakesAShorterChart() {
        let short = SongChart.make(identifier: "sigil-song-one", beatsPerMinute: 128, beats: 32)
        let long = SongChart.make(identifier: "sigil-song-one", beatsPerMinute: 128, beats: 128)
        #expect(!short.tiles.isEmpty)
        #expect((short.tiles.last?.beat ?? 0) <= 32)
        #expect(long.tiles.count > short.tiles.count)
        // The opening of a song is the same chart whatever part is played: the
        // notes are the same until the shorter part runs out.
        #expect(long.tiles.first == short.tiles.first)
        for index in 0..<min(4, short.tiles.count) {
            #expect(long.tiles[index] == short.tiles[index])
        }
    }

    @Test func theFirstCourseIsTheOneChartANewPlayerPlays() {
        let chart = SongChart.firstCourse
        #expect(chart.tiles.count == GameRules.firstCourse.count)
        for (tile, course) in zip(chart.tiles, GameRules.firstCourse) {
            #expect(tile.center == course.center)
            #expect(tile.width == course.width)
            #expect(tile.kind == (course.drift > 0 ? .ribbon : .normal))
        }
        // Its notes are spaced by the course's own gap, so the lesson lasts the
        // same on every screen.
        for (earlier, later) in zip(chart.tiles, chart.tiles.dropFirst()) {
            let gap = chart.noteTime(of: later) - chart.noteTime(of: earlier)
            #expect(abs(gap - Double(GameRules.courseSpawnGapSeconds)) < 0.001)
        }
    }

    @MainActor @Test func aRunWithNoSongKeepsFallingPastTheEndOfItsChart() {
        let defaults = UserDefaults(suiteName: "sigil-catch-chart-tests-\(UUID().uuidString)")!
        let session = GameSession(defaults: defaults)
        let size = CGSize(width: 390, height: 844)
        session.beginTouch(x: 390 / 8, size: size, now: 0, seed: 5)
        var steering = DragSteering(startX: 390 / 8, size: size)
        var now: TimeInterval = 0
        // The music never hands the run over to a new round without a song, so
        // its chart is played again: a run longer than one chart still falls.
        while session.phase == .running,
              session.tilesCaught < session.chart.tiles.count + 10,
              now < 120 {
            now += 1.0 / 120.0
            if let x = session.lowestTileCenterX(size: size) {
                steering.steer(session, toward: x)
            }
            session.update(at: now, size: size)
        }
        #expect(session.phase == .running)
        #expect(session.tilesCaught > session.chart.tiles.count)
        #expect(session.endReason == nil)
    }

    @Test func aChartTileMissesOnceItsBeatPassesTheGoodWindow() {
        // Inside the window it can still be caught; past it, the beat is missed
        // even while the tile is on the field under the orb.
        #expect(!GameRules.missedBeat(noteTime: 10, chartPosition: 10))
        #expect(!GameRules.missedBeat(noteTime: 10, chartPosition: 10 + GameRules.goodWindowSeconds))
        #expect(GameRules.missedBeat(noteTime: 10, chartPosition: 10 + GameRules.goodWindowSeconds + 0.01))
        // Early is not a miss yet: the note is still ahead.
        #expect(!GameRules.missedBeat(noteTime: 10, chartPosition: 9))
        // A tile with no note keeps the fall rule.
        #expect(!GameRules.missedBeat(noteTime: nil, chartPosition: 100))
    }

    @Test func aCatchIsPerfectOnlyNearItsNoteAndCentred() {
        #expect(GameRules.beatQuality(gap: 0.05, centred: true) == .perfect)
        #expect(GameRules.beatQuality(gap: -0.12, centred: true) == .perfect)
        #expect(GameRules.beatQuality(gap: 0.13, centred: true) == .good)
        #expect(GameRules.beatQuality(gap: 0.0, centred: false) == .good)
    }

    @MainActor @Test func aRunPlaysTheSongsChart() {
        let defaults = UserDefaults(suiteName: "sigil-catch-chart-tests-\(UUID().uuidString)")!
        let session = GameSession(defaults: defaults)
        let size = CGSize(width: 390, height: 844)
        session.beginTouch(x: 100, size: size, now: 0, seed: 7)
        session.update(at: 1.0 / 60.0, size: size)

        #expect(session.phase == .running)
        #expect(!session.chart.tiles.isEmpty)
        // The chart is one the game can play: its first tile is a note of it.
        #expect(session.chart.tiles.first?.beat == SongChart.leadInBeats)
        #expect(session.lowestTileCenterX(size: size) != nil)
    }
}
