import CoreGraphics
import Foundation

/// One pad of a beatmap: the beat of the song it lands on, the place across the
/// field, how wide it is, and how many beats it is held for.
struct BeatmapNote: Decodable, Equatable {
    /// The beat of the song the pad lands on, counted from the song's start.
    let beat: Double
    /// Where the pad sits across the field, as a share of its width.
    let lane: Double
    /// How wide the pad is, as a share of the field's width.
    let width: Double
    /// A long note: the beats the ball stays on the pad. Nil for a plain pad.
    let duration: Double?
    /// A second pad on the same beat, in another place across the field: a chord.
    let secondLane: Double?
}

/// A pre-authored beatmap, shipped as JSON with the game. Nothing is generated
/// from a song at run time: the pads are the ones that were written, so the same
/// beat is caught on the same tile however the music is played.
struct Beatmap: Decodable, Equatable {
    let name: String
    /// The tempo the beatmap is written at. The music is played at this tempo,
    /// so the pads land on the beats the track is heard at.
    let bpm: Double
    /// Seconds into the track before its first beat.
    let offset: Double
    /// Beats counted in before the first pad: the run opens on the music.
    let countIn: Int
    let notes: [BeatmapNote]

    /// Seconds into the song at which a pad lands on its beat.
    func seconds(forBeat beat: Double) -> Double {
        offset + beat * 60 / max(30, bpm)
    }

    /// The example course the game ships with, read from the app's own JSON. The
    /// bundled copy is the fallback, so a missing file still gives a course.
    static let firstCourse: Beatmap = {
        guard let url = Bundle.main.url(forResource: "first_course", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let beatmap = try? JSONDecoder().decode(Beatmap.self, from: data) else {
            return fallback
        }
        return beatmap
    }()

    /// "Bounce with Me", hand-charted end to end at its measured 112 BPM.
    static let bounceWithMe: Beatmap = {
        guard let url = Bundle.main.url(forResource: "bounce_with_me", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let beatmap = try? JSONDecoder().decode(Beatmap.self, from: data) else {
            return firstCourse
        }
        return beatmap
    }()

    /// The course read when the JSON is missing: the same 112 BPM course, so the
    /// game still plays to its own beat.
    // Pads are about a quarter of the field wide: a clear landing place for
    // the ball (about two ball-widths), never a block covering half the
    // screen. The chord at beat 19 is two alternative pads on one beat;
    // catching either one counts, the other is not a miss.
    static let fallback = Beatmap(
        name: "First course",
        bpm: 112,
        offset: 0,
        countIn: 4,
        notes: [
            BeatmapNote(beat: 4, lane: 0.50, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 5, lane: 0.38, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 6, lane: 0.62, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 7, lane: 0.44, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 8, lane: 0.56, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 9, lane: 0.50, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 10, lane: 0.36, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 11, lane: 0.60, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 12.5, lane: 0.55, width: 0.24, duration: nil, secondLane: nil),
            BeatmapNote(beat: 13, lane: 0.45, width: 0.30, duration: 2, secondLane: nil),
            BeatmapNote(beat: 15, lane: 0.50, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 16, lane: 0.38, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 17, lane: 0.62, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 18, lane: 0.44, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 19, lane: 0.68, width: 0.22, duration: nil, secondLane: 0.32),
            BeatmapNote(beat: 20, lane: 0.56, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 21, lane: 0.50, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 22, lane: 0.36, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 23, lane: 0.60, width: 0.26, duration: nil, secondLane: nil),
            BeatmapNote(beat: 23.5, lane: 0.50, width: 0.24, duration: nil, secondLane: nil),
            BeatmapNote(beat: 24, lane: 0.55, width: 0.30, duration: 2, secondLane: nil),
            BeatmapNote(beat: 26, lane: 0.50, width: 0.34, duration: 2, secondLane: nil)
        ]
    )
}
