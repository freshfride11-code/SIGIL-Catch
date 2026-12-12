import CoreGraphics
import Foundation

/// What a song's chart gives a tile: a plain note, or one of the two shapes the
/// music itself asks for.
enum ChartTileKind: String, Equatable, CaseIterable {
    /// A tile caught on a beat like any other.
    case normal
    /// A held note, two to four beats of the song: the note after it waits for
    /// the whole of it, so the run breathes where the music does.
    case held
    /// A ribbon: four to six notes that walk one lane at a time across the
    /// field, so the chart itself carries a path rather than inventing one.
    case ribbon
}

/// One tile of a song's chart.
struct ChartTile: Equatable {
    /// Where the tile sits in the chart, from 0.
    let id: Int
    /// The beat of the song the tile is caught on, counted from the start of
    /// the part the run plays.
    let beat: Double
    /// Where it sits across the field, and how wide it is, as shares of the
    /// field's width.
    let center: CGFloat
    let width: CGFloat
    let kind: ChartTileKind
    /// The note it plays, in semitones above the song's key, so a catch is
    /// always in tune with the track.
    let semitone: Int
}

/// A song's chart: the tiles in the order they are caught, fixed by the song
/// itself, so the same song always gives the same chart and practice pays.
///
/// A tile is placed by its beat and never by a distance fallen: the game reads
/// the music's own clock on every frame and puts the tile that far from the
/// orb, so a tile reaches the orb exactly on its note. A faster run therefore
/// spreads its tiles further apart; it never hits them sooner than the music
/// asks for.
struct SongChart: Equatable {
    let identifier: String
    /// The song's own tempo, which turns a beat of the chart into a time.
    let beatsPerMinute: Double
    /// Seconds into the track before its first beat, when the song does not start
    /// on one.
    var offset: Double = 0
    let tiles: [ChartTile]

    /// A chart read while no song is known, so a silent run still plays to one.
    static let fallbackIdentifier = "sigil-catch-fallback"
    static let fallbackBeatsPerMinute: Double = 128
    /// How many beats a chart covers when the length of the part is not known.
    static let fallbackBeats: Double = 160

    static let empty = SongChart(
        identifier: "",
        beatsPerMinute: fallbackBeatsPerMinute,
        tiles: []
    )

    /// How long a beat of this song lasts, in seconds.
    static func secondsPerBeat(beatsPerMinute: Double) -> Double {
        60 / max(30, beatsPerMinute)
    }

    /// Seconds into the song's part at which a tile is caught: what the game
    /// reads from the music's own clock, never from the frame's own time.
    func noteTime(of tile: ChartTile) -> Double {
        offset + SongChart.secondsPerBeat(beatsPerMinute: beatsPerMinute) * tile.beat
    }

    /// The chart a pre-authored beatmap gives: one pad per note, a second pad on
    /// the same beat for a chord, and a long pad held for the beats of its long
    /// note. It is the course that was written, so nothing is generated from a
    /// song at run time and every run meets the same pads on the same beats.
    static func make(from beatmap: Beatmap) -> SongChart {
        var tiles: [ChartTile] = []
        for note in beatmap.notes {
            let held = (note.duration ?? 0) > 1
            tiles.append(ChartTile(
                id: tiles.count,
                beat: note.beat,
                center: CGFloat(note.lane),
                width: CGFloat(note.width),
                kind: held ? .held : .normal,
                semitone: scaleSemitones[tiles.count % scaleSemitones.count]
            ))
            if let secondLane = note.secondLane {
                tiles.append(ChartTile(
                    id: tiles.count,
                    beat: note.beat,
                    center: CGFloat(secondLane),
                    width: CGFloat(note.width),
                    kind: .normal,
                    semitone: scaleSemitones[tiles.count % scaleSemitones.count]
                ))
            }
        }
        return SongChart(
            identifier: beatmap.name,
            beatsPerMinute: beatmap.bpm,
            offset: beatmap.offset,
            tiles: tiles
        )
    }
}

// MARK: - Shaping a chart

extension SongChart {
    /// The first note waits a few beats, so a run opens on the music before its
    /// first tile and a new round has the same moment to get ready.
    static let leadInBeats: Double = 4
    /// A plain note is caught on a beat of the song.
    static let noteBeats: Double = 1
    /// Every so often a plain note is given a beat of its own, so the chart is
    /// not a metronome.
    static let breathEvery = 5
    /// A held note comes about every this many notes, and lasts two to four
    /// beats of the song.
    static let heldEvery = 9
    static let heldBeats: [Double] = [2, 3, 4]
    /// A ribbon comes about every this many notes.
    static let ribbonEvery = 7
    static let ribbonNotes = 4...6
    /// A ribbon's notes are two beats apart, so a tile is always far enough
    /// from the one before it for the orb to make the lane change.
    static let ribbonBeats: Double = 2
    /// And a ribbon is followed by two beats of its own before the plain notes
    /// come back, so the path is read as one shape.
    static let ribbonTrailingBeats: Double = 2
    /// A second tile falls with the same note from this beat on, once the run is
    /// well in, so the opening chart is one tile at a time.
    static let doubleTilesFromBeat: Double = 96
    static let doubleEvery = 24
    /// How far a note may move across the field from the one before it: one
    /// lane, so a tile is never a dive across the whole field.
    static var centreStep: CGFloat { 1 / CGFloat(GameRules.laneCount) }
    /// The field a tile may use: it is never pinned against an edge.
    static let centreBounds: ClosedRange<CGFloat> = 0.12...0.88
    static let normalWidth: CGFloat = 0.26
    static let heldWidth: CGFloat = 0.36
    static let ribbonWidth: CGFloat = 0.22
    /// The notes a tile can play: a pentatonic scale, so a chart is in key.
    static let scaleSemitones = [0, 2, 4, 7, 9, 12, 14, 16]

    /// The chart of a song. It is built from the song's own identifier, so it is
    /// the same chart on every device and on every run, and from the song's
    /// tempo and the length of the part it is played to, so its last note is
    /// never after the music has run out.
    static func make(
        identifier: String,
        beatsPerMinute: Double,
        beats: Double? = nil
    ) -> SongChart {
        let tempo = beatsPerMinute > 0 ? beatsPerMinute : fallbackBeatsPerMinute
        var random = SeedableRandomNumberGenerator(seed: seed(for: identifier))
        let end = max(leadInBeats + 8, beats ?? fallbackBeats)
        var tiles: [ChartTile] = []
        var beat = leadInBeats
        var place: CGFloat = 0.5

        while beat <= end {
            // A ribbon walks the lanes one at a time, so the chart's own path
            // is what a pattern stage has to draw.
            if tiles.count > 1, tiles.count.isMultiple(of: ribbonEvery) {
                let count = Int.random(in: ribbonNotes, using: &random)
                var lane = Int.random(in: 0..<GameRules.laneCount, using: &random)
                var direction = Bool.random(using: &random) ? 1 : -1
                for _ in 0..<count where beat <= end {
                    tiles.append(tile(
                        at: beat,
                        center: centre(ofLane: lane),
                        width: ribbonWidth,
                        kind: .ribbon,
                        using: &random
                    ))
                    // A ribbon's notes are a lane apart, so they are given two
                    // beats rather than one: the orb is always able to make the
                    // move, at any pace the run has reached.
                    beat += ribbonBeats
                    let stepped = lane + direction
                    if !(0..<GameRules.laneCount).contains(stepped) {
                        direction = -direction
                    }
                    lane = min(max(lane + direction, 0), GameRules.laneCount - 1)
                }
                place = centre(ofLane: lane)
                // A ribbon is followed by a beat of its own, so it is read as
                // one path rather than running into the notes after it.
                beat += ribbonTrailingBeats
                continue
            }

            let held = !tiles.isEmpty && tiles.count.isMultiple(of: heldEvery)
            place = steppedCentre(from: place, using: &random)
            tiles.append(tile(
                at: beat,
                center: place,
                width: held ? heldWidth : normalWidth,
                kind: held ? .held : .normal,
                using: &random
            ))
            // A held note lasts two to four beats, so the note after it waits
            // for the whole of it; a plain one gets a beat of its own now and
            // then, so the chart breathes.
            if held {
                beat += heldBeats.randomElement(using: &random) ?? heldBeats[0]
            } else if tiles.count.isMultiple(of: breathEvery) {
                beat += 2 * noteBeats
            } else {
                beat += noteBeats
            }
            // Late in the chart a second tile falls just behind the note, once
            // the run is well in, so the opening is one tile at a time and a
            // pair is still two catches the player can reach. It is only put in
            // while it is inside the part the chart is played to.
            if beat >= doubleTilesFromBeat, tiles.count.isMultiple(of: doubleEvery),
               let last = tiles.last, last.beat + noteBeats / 2 <= end {
                let other = GameRules.differentLane(
                    from: SongChart.lane(ofCentre: last.center),
                    using: &random
                )
                tiles.append(ChartTile(
                    id: tiles.count,
                    beat: last.beat + noteBeats / 2,
                    center: centre(ofLane: other),
                    width: normalWidth,
                    kind: .normal,
                    semitone: scaleSemitones.randomElement(using: &random) ?? 0
                ))
            }
        }

        // The tiles are numbered in the order they are caught, so a chart is
        // read from its first note to its last.
        let numbered = tiles.enumerated().map { index, tile in
            ChartTile(
                id: index,
                beat: tile.beat,
                center: tile.center,
                width: tile.width,
                kind: tile.kind,
                semitone: tile.semitone
            )
        }
        return SongChart(identifier: identifier, beatsPerMinute: tempo, tiles: numbered)
    }

    /// The scripted first course as a chart: the one chart a new player plays.
    /// Its notes are spaced by the course's own gap, so the lesson lasts the
    /// same on every screen, and its tiles are the course's own.
    static let firstCourse: SongChart = {
        let beatsPerMinute = 60 / Double(GameRules.courseSpawnGapSeconds)
        let tiles = GameRules.firstCourse.enumerated().map { index, tile in
            ChartTile(
                id: index,
                beat: Double(index + 1),
                center: tile.center,
                width: tile.width,
                kind: tile.drift > 0 ? .ribbon : .normal,
                semitone: scaleSemitones[index % scaleSemitones.count]
            )
        }
        return SongChart(
            identifier: "sigil-catch-first-course",
            beatsPerMinute: beatsPerMinute,
            tiles: tiles
        )
    }()

    /// Where a lane's tile sits across the field.
    static func centre(ofLane lane: Int) -> CGFloat {
        let clamped = min(max(lane, 0), GameRules.laneCount - 1)
        return (CGFloat(clamped) + 0.5) / CGFloat(GameRules.laneCount)
    }

    /// The lane a place across the field falls in.
    static func lane(ofCentre centre: CGFloat) -> Int {
        min(max(Int((centre * CGFloat(GameRules.laneCount)).rounded(.down)), 0), GameRules.laneCount - 1)
    }

    /// The next note's place: it moves by at most one lane, so a run is never a
    /// dive across the whole field, and it stays off the edges.
    private static func steppedCentre<R: RandomNumberGenerator>(
        from centre: CGFloat,
        using generator: inout R
    ) -> CGFloat {
        let step = CGFloat(Int.random(in: -1...1, using: &generator)) * centreStep
        return min(max(centre + step, centreBounds.lowerBound), centreBounds.upperBound)
    }

    private static func tile<R: RandomNumberGenerator>(
        at beat: Double,
        center: CGFloat,
        width: CGFloat,
        kind: ChartTileKind,
        using generator: inout R
    ) -> ChartTile {
        ChartTile(
            id: 0,
            beat: beat,
            center: center,
            width: width,
            kind: kind,
            semitone: scaleSemitones.randomElement(using: &generator) ?? 0
        )
    }

    /// A song's identifier as a seed: FNV-1a 64, so one song gives one chart
    /// on every device and the same chart on every run.
    static func seed(for identifier: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in identifier.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}
