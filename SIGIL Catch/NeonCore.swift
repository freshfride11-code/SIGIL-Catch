import Foundation

// MARK: - Neon Rain core (the game, from 12 Dec 2026)
//
// Ballaster's core loop, rebuilt after the bouncing-ball loop didn't hit:
// the ball rolls down a 3-lane neon highway, notes arrive in rows of three
// (one gold RIGHT note, two dark BAD notes), the player drags the ball into
// the right lane and smashes through. Right notes build the song layer by
// layer; bad notes ruin it. Every row resolves right or bad.
//
// This file is the pure, testable core: chart format + run state. Rendering
// lives in NeonGameView, sound in NeonAudio.

/// One row of three notes arriving together on a beat.
struct NeonRow: Codable, Equatable {
    /// Beat in the song (112 BPM grid for Bounce with Me).
    var beat: Double
    /// Lane of the gold right note: 0 left, 1 centre, 2 right.
    var rightLane: Int
    /// Melody pitch the right note plays (MIDI).
    var midi: Int
    var finale: Bool?

    var isFinale: Bool { finale ?? false }
}

/// A hand-charted song as rows. Data-driven so future Suno songs chart the
/// same way: pick the right-note lane from the melody, one row per note.
struct NeonChart: Codable, Equatable {
    var name: String
    var bpm: Double
    /// Seconds from audio start to beat 0's grid origin (first-beat offset).
    var offset: Double
    var countInBeats: Int
    var endBeat: Double
    var rows: [NeonRow]

    var beatDuration: Double { 60.0 / bpm }
    var duration: Double { endBeat * beatDuration }

    static func load(resource: String = "bounce_with_me_rows") -> NeonChart {
        if let url = Bundle.main.url(forResource: resource, withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let chart = try? JSONDecoder().decode(NeonChart.self, from: data),
           !chart.rows.isEmpty {
            return chart
        }
        return .fallback
    }

    /// Built-in safety chart if the JSON ever goes missing: the game must
    /// still play. Gentle zigzag, row every two beats then every beat.
    static var fallback: NeonChart {
        var rows: [NeonRow] = []
        let melody = [76, 79, 76, 74, 72, 74, 76, 79]
        for (i, midi) in melody.enumerated() {
            rows.append(NeonRow(beat: 4 + Double(i * 2),
                                rightLane: midi <= 72 ? 0 : (midi <= 76 ? 1 : 2),
                                midi: midi))
        }
        for i in 0..<48 {
            let midi = [72, 76, 79, 81][i % 4]
            rows.append(NeonRow(beat: 20 + Double(i),
                                rightLane: midi <= 72 ? 0 : (midi <= 76 ? 1 : 2),
                                midi: midi))
        }
        rows.append(NeonRow(beat: 68, rightLane: 1, midi: 84, finale: true))
        return NeonChart(name: "Bounce with Me", bpm: 112, offset: 0.14,
                         countInBeats: 4, endBeat: 72, rows: rows)
    }
}

enum NeonJudgement: Equatable {
    case perfect
    case good
    case bad

    var points: Int {
        switch self {
        case .perfect: return 10
        case .good: return 5
        case .bad: return -15
        }
    }

    var label: String {
        switch self {
        case .perfect: return "PERFECT"
        case .good: return "GOOD"
        case .bad: return "BAD NOTE"
        }
    }
}

/// Song layers, built in order by right notes. The equalizer walls and the
/// audio both read this.
enum NeonLayer: Int, CaseIterable {
    case drums = 1, bass, chords, melody, sparkle

    var name: String {
        switch self {
        case .drums: return "DRUMS"
        case .bass: return "BASS"
        case .chords: return "CHORDS"
        case .melody: return "MELODY"
        case .sparkle: return "SPARKLE"
        }
    }
}

/// Pure run state: score, combo, layers, counts. No rendering, no audio,
/// no per-frame publishing — the view drives it on row judgements only.
struct NeonRunState: Equatable {
    private(set) var score = 0
    private(set) var combo = 0
    private(set) var bestCombo = 0
    private(set) var perfects = 0
    private(set) var goods = 0
    private(set) var badNotes = 0
    /// Layers currently built, 1...5. Starts bare: drums only.
    private(set) var layers = 1
    private(set) var peakLayers = 1
    /// Right notes banked toward the next layer.
    private(set) var buildProgress = 0
    /// Beat until which the song is ruined after a bad note.
    private(set) var ruinedUntilBeat: Double = -1

    static let rightNotesPerLayer = 4
    static let layersLostPerBadNote = 2
    static let ruinBeats: Double = 4

    var rowsJudged: Int { perfects + goods + badNotes }
    var rightNotes: Int { perfects + goods }

    func isRuined(atBeat beat: Double) -> Bool { beat < ruinedUntilBeat }

    /// Judge a row from the ball's continuous position (-1 left … +1 right,
    /// lane centres at -1, 0, +1). Perfect needs the right lane, centred.
    static func judge(row: NeonRow, ballX: Double) -> NeonJudgement {
        let lane = min(2, max(0, Int(ballX.rounded()) + 1))
        guard lane == row.rightLane else { return .bad }
        let centre = Double(row.rightLane - 1)
        return abs(ballX - centre) <= 0.30 ? .perfect : .good
    }

    /// Apply a judgement. Returns the layer gained, if one just built.
    @discardableResult
    mutating func apply(_ judgement: NeonJudgement, atBeat beat: Double) -> NeonLayer? {
        score = max(0, score + judgement.points)
        switch judgement {
        case .perfect, .good:
            if judgement == .perfect { perfects += 1 } else { goods += 1 }
            combo += 1
            bestCombo = max(bestCombo, combo)
            buildProgress += 1
            if layers < NeonLayer.allCases.count,
               buildProgress >= Self.rightNotesPerLayer {
                buildProgress = 0
                layers += 1
                peakLayers = max(peakLayers, layers)
                return NeonLayer(rawValue: layers)
            }
            return nil
        case .bad:
            badNotes += 1
            combo = 0
            buildProgress = 0
            layers = max(1, layers - Self.layersLostPerBadNote)
            ruinedUntilBeat = beat + Self.ruinBeats
            return nil
        }
    }

    var grade: String {
        let total = max(1, rowsJudged)
        let accuracy = Double(rightNotes) / Double(total)
        switch accuracy {
        case 0.95...: return "S"
        case 0.85...: return "A"
        case 0.70...: return "B"
        case 0.50...: return "C"
        default: return "D"
        }
    }
}
