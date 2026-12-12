import Foundation
import Testing
@testable import SIGIL_Catch

struct NeonCoreTests {
    @Test func everyRowHasExactlyOneRightLane() {
        let chart = NeonChart.load()
        #expect(!chart.rows.isEmpty)
        #expect(chart.rows.allSatisfy { (0...2).contains($0.rightLane) })
        #expect(chart.bpm == 112)
    }

    @Test func rowsAreInBeatOrderAndIntroIsGentle() {
        let chart = NeonChart.load()
        let beats = chart.rows.map(\.beat)
        #expect(beats == beats.sorted())
        // First ~15 seconds: rows at most every two beats, no two-lane jumps.
        let intro = chart.rows.filter { $0.beat < 32 }
        for (previous, next) in zip(intro, intro.dropFirst()) {
            #expect(next.beat - previous.beat >= 2)
            #expect(abs(next.rightLane - previous.rightLane) <= 1)
        }
    }

    @Test func judgingResolvesRightOrBadFromBallPosition() {
        let row = NeonRow(beat: 4, rightLane: 2, midi: 79)
        #expect(NeonRunState.judge(row: row, ballX: 1.0) == .perfect)
        #expect(NeonRunState.judge(row: row, ballX: 0.62) == .good)
        #expect(NeonRunState.judge(row: row, ballX: 0.0) == .bad)
        #expect(NeonRunState.judge(row: row, ballX: -1.0) == .bad)
    }

    @Test func rightNotesBuildLayersAndBadNotesRuinTheSong() {
        var run = NeonRunState()
        #expect(run.layers == 1)
        for i in 0..<4 {
            run.apply(.perfect, atBeat: Double(i))
        }
        #expect(run.layers == 2)
        #expect(run.score == 40)
        #expect(run.combo == 4)
        for i in 0..<12 {
            run.apply(.good, atBeat: Double(10 + i))
        }
        #expect(run.layers == 5)
        #expect(run.peakLayers == 5)

        run.apply(.bad, atBeat: 30)
        #expect(run.layers == 3)
        #expect(run.combo == 0)
        #expect(run.isRuined(atBeat: 31))
        #expect(!run.isRuined(atBeat: 35))
        #expect(run.badNotes == 1)
    }

    @Test func scoreIsSaneAndNeverNegative() {
        var run = NeonRunState()
        run.apply(.bad, atBeat: 4)
        #expect(run.score == 0)
        run.apply(.perfect, atBeat: 6)
        run.apply(.good, atBeat: 8)
        #expect(run.score == 15)
    }

    @Test func perfectRunGradesS() {
        var run = NeonRunState()
        for i in 0..<40 {
            run.apply(.perfect, atBeat: Double(i))
        }
        #expect(run.grade == "S")
        #expect(run.score == 400)
    }
}
