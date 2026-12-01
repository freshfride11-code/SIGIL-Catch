import CoreGraphics
import Foundation
import Testing
@testable import SIGIL_Catch

struct SIGIL_CatchTests {
    @Test func catchesTileInTheSameLane() {
        let laneWidth: CGFloat = 96
        let tile = CGRect(x: 4, y: 700, width: laneWidth - 8, height: 110)
        let ball = CGPoint(x: laneWidth / 2, y: 755)

        #expect(GameRules.circleIntersectsRectangle(center: ball, radius: 28 * 1.08, rectangle: tile))
    }

    @Test func quickHorizontalSwipeCatchesTilesAlongTheOrbPath() {
        let tile = CGRect(x: 40, y: 100, width: 20, height: 80)
        #expect(GameRules.horizontalSweepIntersectsRectangle(fromX: 10, toX: 90, centerY: 140, radius: 15, rectangle: tile))
        #expect(!GameRules.horizontalSweepIntersectsRectangle(fromX: 10, toX: 20, centerY: 140, radius: 15, rectangle: tile))
        #expect(!GameRules.horizontalSweepIntersectsRectangle(fromX: 10, toX: 90, centerY: 80, radius: 15, rectangle: tile))
    }

    @Test func detectsMissedTileAfterItPassesTheBall() {
        #expect(GameRules.hasMissedTile(tileTop: 731, ballY: 700, ballRadius: 30))
        #expect(!GameRules.hasMissedTile(tileTop: 730, ballY: 700, ballRadius: 30))
    }

    @Test func missingATileEndsTheRunAsMissed() {
        #expect(GameRules.endReason(for: .missedTile) == .missed)
    }

    @MainActor @Test func liftingFingerDoesNotEndTheRun() {
        let session = GameSession()
        let size = CGSize(width: 390, height: 844)
        session.beginTouch(x: 100, size: size, now: 0, seed: 7)
        session.update(at: 1.0 / 60.0, size: size)

        session.endTouch(now: 2.0 / 60.0)

        #expect(session.phase == .running)
        #expect(session.endReason == nil)
    }

    @MainActor @Test func afterLiftingTheBallStaysAndOnlyAMissedTileEndsTheRun() {
        let session = GameSession()
        let size = CGSize(width: 390, height: 844)
        session.beginTouch(x: 100, size: size, now: 0, seed: 7)
        session.endTouch(now: 0)
        let ballXAtLift = session.ballX

        var now: TimeInterval = 0
        while session.phase == .running && now < 30 {
            now += 1.0 / 60.0
            session.update(at: now, size: size)
            #expect(session.ballX == ballXAtLift)
        }

        #expect(session.phase == .gameOver)
        #expect(session.endReason == .missed)
    }

    @MainActor @Test func touchingAgainAfterLiftingTakesBackTheBallWithoutRestarting() {
        let session = GameSession()
        let size = CGSize(width: 390, height: 844)
        session.beginTouch(x: 100, size: size, now: 0, seed: 7)
        session.endTouch(now: 0)
        let seed = session.currentRunSeed

        session.beginTouch(x: 300, size: size, now: 0.05, seed: 99)
        session.moveTouch(x: 300, size: size)
        var now: TimeInterval = 0.05
        for _ in 0..<12 {
            now += 1.0 / 60.0
            session.update(at: now, size: size)
        }

        #expect(session.phase == .running)
        #expect(session.currentRunSeed == seed)
        #expect(abs(session.ballX - 300) < 1)
    }

    @Test func fallSpeedStartsFastAndCapsAt2300() {
        #expect(GameRules.fallSpeed(forScore: 0) == 900)
        #expect(GameRules.fallSpeed(forScore: 30) == 1_560)
        #expect(GameRules.fallSpeed(forScore: 100) == 2_300)
    }

    @Test func spawnSpacingUsesTheFasterDistanceRamp() {
        #expect(GameRules.spawnGapMultiplier(forScore: 0) == 2.0)
        #expect(GameRules.spawnGapMultiplier(forScore: 50) == 1.5)
    }

    @Test func doubleTilesBeginAtScoreTenAndUseAnotherLane() {
        var random = SeedableRandomNumberGenerator(seed: 22)
        #expect(!GameRules.shouldSpawnDoubleTile(forScore: 9, using: &random))
        #expect(GameRules.differentLane(from: 2, using: &random) != 2)
    }

    @Test func restartIsBlockedFor450MillisecondsAfterDeath() {
        #expect(!GameRules.canRestart(now: 10.449, deathTime: 10))
        #expect(GameRules.canRestart(now: 10.451, deathTime: 10))
        #expect(GameRules.canRestart(now: 0, deathTime: nil))
    }

    @Test func frameDeltaCannotExceed33Milliseconds() {
        #expect(GameRules.frameDelta(previousTime: 1, currentTime: 2) == 0.033)
    }

    @Test func ballFollowEasesTowardTheFingerWithoutSnappingOrOvershooting() {
        let firstFrame = GameRules.easedPosition(current: 0, target: 100, delta: 1.0 / 60.0)
        #expect(firstFrame > 45)
        #expect(firstFrame < 100)

        let settled = (0..<120).reduce(CGFloat(0)) { position, _ in
            GameRules.easedPosition(current: position, target: 100, delta: 1.0 / 60.0)
        }
        #expect(settled <= 100)
        #expect(abs(settled - 100) < 0.01)
    }

    @Test func bestScoreProgressStopsAtTheSavedRecord() {
        #expect(GameRules.bestScoreProgress(score: 7, bestScore: 14) == 0.5)
        #expect(GameRules.bestScoreProgress(score: 20, bestScore: 14) == 1)
        #expect(GameRules.bestScoreProgress(score: 3, bestScore: 0) == 0)
    }

    @Test func seededLaneSequenceIsReproducible() {
        var first = SeedableRandomNumberGenerator(seed: 42)
        var second = SeedableRandomNumberGenerator(seed: 42)
        let firstSequence = (0..<20).map { _ in GameRules.nextLane(previousLane: nil, using: &first) }
        let secondSequence = (0..<20).map { _ in GameRules.nextLane(previousLane: nil, using: &second) }

        #expect(firstSequence == secondSequence)
    }
}
