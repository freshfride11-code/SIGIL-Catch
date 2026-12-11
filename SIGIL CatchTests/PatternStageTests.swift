import Testing
@testable import SIGIL_Catch

struct PatternStageTests {
    @Test func runsArePlainOutsideTheirPatternStages() {
        for caught in 0...2_000 where GameRules.patternStage(forTilesCaught: caught) == nil {
            #expect(GameRules.stageKind(forTilesCaught: caught) == .plain)
        }
        #expect(!GameRules.patternWarningBegins(atTilesCaught: 1))
    }

    @Test func aPatternStageNeverStartsBeforeTheFirstSixtyCatches() {
        let stages = [GameRules.PatternStage(fromCatch: 40, catches: 10, kind: .plain)]
        #expect(GameRules.patternStage(forTilesCaught: 45, in: stages) == nil)
        #expect(!GameRules.patternWarningBegins(atTilesCaught: 37, in: stages))
    }

    @Test func aStageIsFoundOnlyWhileItLasts() {
        let stage = GameRules.PatternStage(fromCatch: 100, catches: 12, kind: .plain)
        #expect(GameRules.patternStage(forTilesCaught: 99, in: [stage]) == nil)
        #expect(GameRules.patternStage(forTilesCaught: 100, in: [stage]) == stage)
        #expect(GameRules.patternStage(forTilesCaught: 111, in: [stage]) == stage)
        #expect(GameRules.patternStage(forTilesCaught: 112, in: [stage]) == nil)
    }

    @Test func aStageEndsOnItsLastCatchSoAPauseCanFollow() {
        let stage = GameRules.PatternStage(fromCatch: 100, catches: 12, kind: .plain)
        #expect(GameRules.patternStageEnds(atTilesCaught: 112, in: [stage]))
        #expect(!GameRules.patternStageEnds(atTilesCaught: 111, in: [stage]))
        #expect(GameRules.patternEndPauseSeconds > 0)
    }

    @Test func aZigzagLaneIsAlwaysOneLaneAwayFromTheLast() {
        var lane: Int? = nil
        for _ in 0..<40 {
            let next = GameRules.zigzagLane(previousLane: lane)
            #expect((0..<GameRules.laneCount).contains(next))
            if let lane {
                #expect(abs(next - lane) == 1)
            }
            lane = next
        }
    }

    @Test func theZigzagStageIsInTheTableAfterTheOpening() {
        let zigzag = GameRules.patternStages.first { $0.kind == .zigzag }
        #expect(zigzag != nil)
        #expect((zigzag?.fromCatch ?? 0) >= GameRules.patternFirstCatch)
    }

    @Test func theLeadInAnnouncesAStageACoupleOfCatchesEarly() {

        let stage = GameRules.PatternStage(fromCatch: 100, catches: 12, kind: .plain)
        let lead = GameRules.patternLeadInCatches
        #expect(GameRules.patternWarningBegins(atTilesCaught: 100 - lead, in: [stage]))
        #expect(!GameRules.patternWarningBegins(atTilesCaught: 100, in: [stage]))
        #expect(!GameRules.patternWarningBegins(atTilesCaught: 100 - lead - 1, in: [stage]))
    }
}
