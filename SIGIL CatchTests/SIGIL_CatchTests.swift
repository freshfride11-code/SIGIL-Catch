import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import SIGIL_Catch

/// Stands in for the haptic engine and records every buzz the game asks for.
@MainActor
final class RecordingHaptics: HapticPlaying {
    private(set) var played: [HapticEvent] = []
    private(set) var prepareCount = 0
    func prepare() { prepareCount += 1 }
    func play(_ event: HapticEvent) { played.append(event) }
}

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

    @MainActor @Test func liftingFingerPausesTheRunWithoutEndingIt() {
        let session = GameSession()
        let size = CGSize(width: 390, height: 844)
        session.beginTouch(x: 100, size: size, now: 0, seed: 7)
        session.update(at: 1.0 / 60.0, size: size)

        session.endTouch(now: 2.0 / 60.0)

        #expect(session.phase == .running)
        #expect(session.endReason == nil)
        #expect(session.isPaused)
    }

    @MainActor @Test func aPausedRunWaitsAndCarriesOnWhenTheScreenIsTouched() {
        let session = GameSession()
        let size = CGSize(width: 390, height: 844)
        session.beginTouch(x: 100, size: size, now: 0, seed: 7)
        session.update(at: 1.0 / 60.0, size: size)
        let ballXAtPause = session.ballX
        session.endTouch(now: 2.0 / 60.0)

        // Nothing falls or moves while the finger is off the screen.
        var now: TimeInterval = 2.0 / 60.0
        while now < 30 {
            now += 1.0 / 60.0
            session.update(at: now, size: size)
        }
        #expect(session.phase == .running)
        #expect(session.endReason == nil)
        #expect(session.isPaused)
        #expect(abs(session.ballX - ballXAtPause) < 0.001)

        // The screen touched again carries the run on from where it paused.
        session.beginTouch(x: 100, size: size, now: now + 1.0 / 60.0)
        #expect(!session.isPaused)
        #expect(session.phase == .running)
    }

    /// Plays a run with the orb left where it starts, so the first tile out of
    /// its lane is missed. The finger stays down: a lifted finger pauses the
    /// run now, so it would wait rather than reach the missed tile.
    /// Returns the session on the game-over screen and the death time.
    @MainActor private func runUntilDeath(size: CGSize) -> (session: GameSession, deathTime: TimeInterval) {
        let defaults = UserDefaults(suiteName: "sigil-catch-tests-\(UUID().uuidString)")!
        let session = GameSession(defaults: defaults)
        session.beginTouch(x: 100, size: size, now: 0, seed: 7)
        var now: TimeInterval = 0
        while session.phase == .running && now < 30 {
            now += 1.0 / 60.0
            session.update(at: now, size: size)
        }
        return (session, now)
    }

    @MainActor @Test func tappingAfterDyingStartsTheNextRunStraightAway() {
        let size = CGSize(width: 390, height: 844)
        let (session, deathTime) = runUntilDeath(size: size)
        #expect(session.phase == .gameOver)
        let deadRunSeed = session.currentRunSeed

        let tapTime = deathTime + GameRules.restartDelay + 0.05
        session.beginTouch(x: 300, size: size, now: tapTime, seed: 99)

        #expect(session.phase == .running)
        #expect(session.endReason == nil)
        #expect(session.score == 0)
        #expect(session.currentRunSeed != deadRunSeed)
        #expect(session.tilesCaught == 0)
        #expect(abs(session.ballX - 300) < 0.001)
    }

    @MainActor @Test func theNextRunKeepsTheSavedBestAndStartsFromTheOpeningLook() {
        let size = CGSize(width: 390, height: 844)
        let (session, deathTime) = runUntilDeath(size: size)
        let bestAfterDeath = session.bestScore
        let tapTime = deathTime + GameRules.restartDelay + 0.05

        session.beginTouch(x: 200, size: size, now: tapTime, seed: 42)

        #expect(session.phase == .running)
        #expect(session.currentRunSeed == 42)
        #expect(session.score == 0)
        #expect(session.bestScore == bestAfterDeath)
        #expect(session.themeIndex == 0)
        #expect(session.multiplier == 1)
        #expect(!session.shieldArmed)
    }

    @MainActor @Test func aTapRightAfterDyingIsIgnored() {
        let size = CGSize(width: 390, height: 844)
        let (session, deathTime) = runUntilDeath(size: size)

        session.beginTouch(x: 300, size: size, now: deathTime + GameRules.restartDelay / 2, seed: 99)

        #expect(session.phase == .gameOver)
        #expect(session.endReason == .missed)
    }

    @MainActor @Test func touchingAgainAfterLiftingTakesBackTheBallWithoutRestarting() {
        let session = GameSession()
        let size = CGSize(width: 390, height: 844)
        session.beginTouch(x: 100, size: size, now: 0, seed: 7)
        session.endTouch(now: 0)
        let seed = session.currentRunSeed
        let ballXAtPause = session.ballX

        // The touch takes the run back, and the drag starts from where the orb
        // was left: the orb does not jump to the finger.
        session.beginTouch(x: 300, size: size, now: 0.05, seed: 99)
        var steering = DragSteering(startX: 300, size: size)
        var now: TimeInterval = 0.05
        session.update(at: now, size: size)
        #expect(abs(session.ballX - ballXAtPause) < 1)

        // From there the thumb moves the orb, a little further than it travels.
        steering.steer(session, toward: ballXAtPause + 120)
        for _ in 0..<30 {
            now += 1.0 / 60.0
            session.update(at: now, size: size)
        }

        #expect(session.phase == .running)
        #expect(session.currentRunSeed == seed)
        #expect(abs(session.ballX - (ballXAtPause + 120)) < 4)
    }

    @Test func runStartsSlowAndSpeedsUpGradually() {
        #expect(GameRules.fallSpeed(forTilesCaught: 0) == 360)
        #expect(GameRules.fallSpeed(forTilesCaught: 30) == 390)
        #expect(GameRules.fallSpeed(forTilesCaught: 60) == 425)
        #expect(GameRules.fallSpeed(forTilesCaught: 150) == 510)
        #expect(GameRules.fallSpeed(forTilesCaught: 1_680) == 1_470)
        #expect(GameRules.fallSpeed(forTilesCaught: 5_000) == 1_470)
        // Never slows down, and each step is small: no sudden jumps.
        let speeds = (0...1_700).map { GameRules.fallSpeed(forTilesCaught: $0) }
        #expect(speeds == speeds.sorted())
        for (a, b) in zip(speeds, speeds.dropFirst()) {
            #expect(b - a <= 20)
        }
        // A minute in, the pace is nowhere near where it used to be: this is a
        // build, not a sprint that tops out in the first minute.
        #expect(GameRules.fallSpeed(forTilesCaught: 100) < 600)
    }

    @Test func eachStageHoldsItsPaceBeforeTheNextRamp() {
        // Inside the opening stage the pace only creeps up slightly...
        #expect(GameRules.fallSpeed(forTilesCaught: 9) - GameRules.fallSpeed(forTilesCaught: 0) <= 20)
        #expect(GameRules.speedStage(forTilesCaught: 0) == 0)
        #expect(GameRules.speedStage(forTilesCaught: 29) == 0)
        #expect(GameRules.speedStage(forTilesCaught: 30) == 1)
        // A long stage's creep stops at half the step to the next one, so the
        // ramp into the next stage is still felt.
        let opening = GameRules.speedStages[0]
        let next = GameRules.speedStages[1]
        let creep = (next.speed - opening.speed) * GameRules.maximumCreepShareOfStep
        #expect(abs(GameRules.fallSpeed(forTilesCaught: 20) - (opening.speed + creep)) < 0.001)
        #expect(GameRules.speedStage(forTilesCaught: 5_000) == GameRules.speedStages.count - 1)
    }

    @Test func openingPaceIsUnderTwoTilesASecond() {
        let tileHeight = GameRules.tileHeight(laneWidth: 390 / 4, screenHeight: 844)
        let secondsPerTile = tileHeight * GameRules.spawnGapMultiplier(forTilesCaught: 0) / GameRules.fallSpeed(forTilesCaught: 0)
        #expect(1 / secondsPerTile < 2)
    }

    @Test func aTallerFieldKeepsTheSamePaceInSeconds() {
        // An iPhone's field and an iPhone Duo's inner display: the tiles are
        // half as tall again, and the speed grows with them, so a run keeps
        // the timing the song asks for.
        let phone = CGSize(width: 390, height: 852)
        let duo = CGSize(width: 939, height: 1335)
        func secondsPerTile(_ size: CGSize, caught: Int) -> CGFloat {
            let tileHeight = GameRules.tileHeight(
                laneWidth: size.width / 4,
                screenHeight: size.height
            )
            let speed = GameRules.fallSpeed(
                forTilesCaught: caught,
                beatsPerMinute: GameRules.songBeatsPerMinute,
                fieldHeight: size.height
            )
            return tileHeight * GameRules.spawnGapMultiplier(
                forTilesCaught: caught,
                beatsPerMinute: GameRules.songBeatsPerMinute
            ) / speed
        }
        #expect(abs(secondsPerTile(phone, caught: 0) - secondsPerTile(duo, caught: 0)) < 0.12)
        #expect(abs(secondsPerTile(phone, caught: 100) - secondsPerTile(duo, caught: 100)) < 0.05)
    }

    @Test func aWideScreenKeepsAPhoneWideField() {
        #expect(GameRules.fieldWidth(for: 390) == 390)
        #expect(GameRules.fieldWidth(for: 1024) == GameRules.maximumFieldWidth)
        #expect(GameRules.fieldWidth(for: GameRules.maximumFieldWidth) == GameRules.maximumFieldWidth)
        #expect(GameRules.fieldWidth(for: 0) == 0)
        #expect(GameRules.fieldScale(forFieldHeight: GameRules.referenceFieldHeight) == 1)
        #expect(GameRules.fieldScale(forFieldHeight: 2_000) == 2)
        #expect(GameRules.fieldScale(forFieldHeight: 0) == 1)
    }

    @Test func spawnSpacingTightensGraduallyToAFloor() {
        #expect(GameRules.spawnGapMultiplier(forTilesCaught: 0) == 2.0)
        #expect(GameRules.spawnGapMultiplier(forTilesCaught: 100) > 1.8)
        #expect(GameRules.spawnGapMultiplier(forTilesCaught: 250) > 1.6)
        #expect(GameRules.spawnGapMultiplier(forTilesCaught: 400) == 1.6)
    }

    @Test func doubleTilesWaitForTheThirdStageAndUseAnotherLane() {
        var random = SeedableRandomNumberGenerator(seed: 22)
        for caught in 0..<GameRules.doubleTilesFromCatch {
            #expect(!GameRules.shouldSpawnDoubleTile(forTilesCaught: caught, using: &random))
        }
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
        // A 45 ms time constant: a frame gets a little under a third of the way.
        let firstFrame = GameRules.easedPosition(current: 0, target: 100, delta: 1.0 / 60.0)
        #expect(firstFrame > 25)
        #expect(firstFrame < 45)

        let settled = (0..<120).reduce(CGFloat(0)) { position, _ in
            GameRules.easedPosition(current: position, target: 100, delta: 1.0 / 60.0)
        }
        #expect(settled <= 100)
        #expect(abs(settled - 100) < 0.01)
    }

    // MARK: Touch control

    @Test func theThumbMovesTheOrbFurtherThanItTravels() {
        let width: CGFloat = 390
        let radius = GameRules.ballRadius(fieldWidth: width)
        // Started with the orb in the middle and the thumb in the middle, a
        // thumb that moves 40 points carries the orb 46.
        let target = GameRules.dragTarget(
            startBallX: 195,
            startX: 195,
            thumbX: 235,
            fieldWidth: width,
            radius: radius
        )
        #expect(abs(target - (195 + 40 * GameRules.dragGain)) < 0.5)
    }

    @Test func theOrbNeverLeavesTheField() {
        let width: CGFloat = 390
        let radius = GameRules.ballRadius(fieldWidth: width)
        let far = GameRules.dragTarget(
            startBallX: 195,
            startX: 195,
            thumbX: 100_000,
            fieldWidth: width,
            radius: radius
        )
        #expect(far <= width * GameRules.ballClampHigh + 0.5)
        let near = GameRules.dragTarget(
            startBallX: 195,
            startX: 195,
            thumbX: -100_000,
            fieldWidth: width,
            radius: radius
        )
        #expect(near >= width * GameRules.ballClampLow - 0.5)
    }

    @Test func theTopOfTheScreenIsNotTheField() {
        // The score and the corner buttons live above the field, so a touch
        // there never takes the orb.
        #expect(!GameRules.isOnField(y: 100, fieldHeight: 844))
        #expect(!GameRules.isOnField(y: 253, fieldHeight: 844))
        #expect(GameRules.isOnField(y: 300, fieldHeight: 844))
        #expect(GameRules.isOnField(y: 800, fieldHeight: 844))
    }

    @Test func aResumedRunEasesBackToItsPace() {
        #expect(GameRules.resumeRamp(fraction: 0) == 0)
        #expect(GameRules.resumeRamp(fraction: 0.5) == 0.5)
        #expect(GameRules.resumeRamp(fraction: 1) == 1)
        #expect(GameRules.resumeRamp(fraction: 2) == 1)
    }

    @Test func thePerfectTuneClimbsAndHoldsItsTopNote() {
        let ladder = (0..<9).map { GameRules.perfectLadderFrequency(step: $0) }
        #expect(ladder[0] == 261.63)
        #expect(ladder[0] < ladder[1])
        #expect(ladder[5] > ladder[4])
        // Past the top of the ladder it holds rather than climbing on.
        #expect(ladder[6] == ladder[5])
        #expect(ladder[8] == ladder[5])
        // In the music's key, the whole ladder moves by the same amount.
        let shifted = GameRules.perfectLadderFrequency(step: 0, transposedBy: -4)
        #expect(abs(shifted - 261.63 * pow(2, -4.0 / 12)) < 0.01)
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

    // MARK: Perfect catches and combo

    @Test func deadCentreCatchIsPerfectAndOffCentreIsGood() {
        #expect(GameRules.catchQuality(ballX: 48, tileMidX: 48, tileWidth: 88) == .perfect)
        #expect(GameRules.catchQuality(ballX: 67, tileMidX: 48, tileWidth: 88) == .perfect)
        #expect(GameRules.catchQuality(ballX: 69, tileMidX: 48, tileWidth: 88) == .good)
        #expect(GameRules.catchQuality(ballX: 20, tileMidX: 48, tileWidth: 88) == .good)
    }

    @Test func multiplierIsX2FromThirdPerfectAndX3FromSixth() {
        #expect(GameRules.multiplier(forPerfectStreak: 0) == 1)
        #expect(GameRules.multiplier(forPerfectStreak: 2) == 1)
        #expect(GameRules.multiplier(forPerfectStreak: 3) == 2)
        #expect(GameRules.multiplier(forPerfectStreak: 5) == 2)
        #expect(GameRules.multiplier(forPerfectStreak: 6) == 3)
        #expect(GameRules.multiplier(forPerfectStreak: 40) == 3)
    }

    @Test func eachTileIsWorth60AndAPerfect120TimesTheMultiplier() {
        #expect(GameRules.points(for: .good, multiplier: 1) == 60)
        #expect(GameRules.points(for: .perfect, multiplier: 1) == 120)
        #expect(GameRules.points(for: .perfect, multiplier: 2) == 240)
        #expect(GameRules.points(for: .perfect, multiplier: 3) == 360)
        #expect(GameRules.points(for: .good, multiplier: 0) == 60)
    }

    @Test func oldBestScoresAreConvertedTo60PointTiles() {
        #expect(GameRules.migratedBestScore(legacyBest: 0) == 0)
        #expect(GameRules.migratedBestScore(legacyBest: 42) == 2_520)
        #expect(GameRules.migratedBestScore(legacyBest: -3) == 0)
    }

    @Test func comboBuildsWithPerfectsAndAnOffCentreCatchResetsIt() {
        var combo = ComboTracker()
        let awards = (0..<6).map { _ in combo.register(.perfect) }
        #expect(awards.map(\.points) == [120, 120, 240, 240, 240, 360])
        #expect(awards.map(\.multiplierIncreased) == [false, false, true, false, false, true])
        #expect(combo.multiplier == 3)

        let broken = combo.register(.good)
        #expect(broken.points == 60)
        #expect(broken.multiplier == 1)
        #expect(broken.comboBroken)
        #expect(combo.perfectStreak == 0)

        let plain = combo.register(.good)
        #expect(!plain.comboBroken)
    }

    @Test func elementSoundsAreSpacedOutAtTopSpeed() {
        #expect(GameRules.shouldPlay(now: 5, lastPlayed: nil, minimumGap: GameRules.minimumElementSoundGap))
        #expect(!GameRules.shouldPlay(now: 5.1, lastPlayed: 5, minimumGap: GameRules.minimumElementSoundGap))
        #expect(GameRules.shouldPlay(now: 5.16, lastPlayed: 5, minimumGap: GameRules.minimumElementSoundGap))
    }

    // MARK: Adaptive music

    @Test func musicLayersEnterAtTenTwentyFiveAndFifty() {
        let start = GameRules.musicMix(forTilesCaught: 0)
        #expect(start.melody == 1 && start.drums == 0 && start.bass == 0)
        #expect(start.melodyCutoff == GameRules.closedMelodyCutoff)
        #expect(start.tempoRate == 1)

        let nine = GameRules.musicMix(forTilesCaught: 9)
        #expect(nine.drums == 0)
        let ten = GameRules.musicMix(forTilesCaught: 10)
        #expect(ten.drums == 1 && ten.bass == 0)
        let twentyFive = GameRules.musicMix(forTilesCaught: 25)
        #expect(twentyFive.drums == 1 && twentyFive.bass == 1)
        #expect(twentyFive.melodyCutoff > ten.melodyCutoff)
        #expect(twentyFive.melodyCutoff < GameRules.openMelodyCutoff)
        let fifty = GameRules.musicMix(forTilesCaught: 50)
        #expect(fifty.melodyCutoff == GameRules.openMelodyCutoff)
    }

    @Test func musicTempoRisesWithTileSpeedAndCapsAtEightPercent() {
        let slow = GameRules.musicMix(forTilesCaught: 10).tempoRate
        let fast = GameRules.musicMix(forTilesCaught: 40).tempoRate
        let capped = GameRules.musicMix(forTilesCaught: 1_000).tempoRate
        #expect(slow > 1)
        #expect(fast > slow)
        #expect(abs(capped - GameRules.maximumMusicTempoRate) < 0.0001)
    }

    @Test func aSplitSongSingsFromTheFirstTileWhileTheInstrumentalOpensUp() {
        let start = GameRules.musicMix(forTilesCaught: 0)
        #expect(start.vocals == 1)
        #expect(start.melodyCutoff == GameRules.closedMelodyCutoff)
        #expect(GameRules.musicMix(forTilesCaught: GameRules.fullMelodyCatches).melodyCutoff == GameRules.openMelodyCutoff)
    }

    @Test func speedUpCueFiresOnceAsEachFasterStageStartsRamping() {
        let cues = (0...2_000).filter { GameRules.speedRampBegins(atTilesCaught: $0) }
        #expect(cues == GameRules.speedStages.dropFirst().map { $0.fromCatch - GameRules.speedRampTiles })
        #expect(cues.first == 22)
        for cue in cues {
            #expect(GameRules.fallSpeed(forTilesCaught: cue + 1) > GameRules.fallSpeed(forTilesCaught: cue))
        }
    }

    @Test func songMusicPulsesAt132BpmAndTheCatchTuneMovesToAFlat() {
        #expect(MusicArrangement.songStems.beatsPerMinute == 132.5)
        #expect(MusicArrangement.layeredLoop.beatsPerMinute == 128)
        #expect(MusicArrangement.layeredLoop.catchToneSemitones == 0)
        #expect(MusicArrangement.songStems.catchToneSemitones == -4)
        // C4 moved down 4 semitones is A-flat 3 (207.65 Hz).
        let aFlat = GameRules.catchFrequency(forCatch: 1, transposedBy: -4)
        #expect(abs(aFlat - 207.65) < 0.05)
        #expect(GameRules.catchFrequency(forCatch: 3, transposedBy: 0) == GameRules.catchFrequency(forCatch: 3))
    }

    @Test func afrobeatTrackUsesItsDetectedTempoAndFCenteredCatchTune() {
        #expect(MusicArrangement.afrobeat.beatsPerMinute == 112.5)
        #expect(MusicArrangement.afrobeat.catchToneSemitones == 5)
        #expect(abs(GameRules.catchFrequency(forCatch: 1, transposedBy: 5) - 349.23) < 0.05)
    }

    @Test func uploadedTrackUsesItsEstimatedTempoAndFMinorCompatibleCatchTune() {
        #expect(MusicArrangement.uploadedTrack.beatsPerMinute == 92.3)
        #expect(MusicArrangement.uploadedTrack.catchToneSemitones == 3)
        #expect(MusicArrangement.uploadedTrack.resourceNames == ["music_uploaded_track"])
        #expect(MusicArrangement.withIdentifier("uploaded_track") == .uploadedTrack)
        // C-major pentatonic shifted by three semitones becomes Eb-major pentatonic.
        #expect(abs(GameRules.catchFrequency(forCatch: 1, transposedBy: 3) - 311.13) < 0.05)
    }

    @Test func secondUploadedTrackPreservesItsFullFMajorRecording() {
        #expect(MusicArrangement.uploadedTrackTwo.beatsPerMinute == 143.6)
        #expect(MusicArrangement.uploadedTrackTwo.catchToneSemitones == 5)
        #expect(MusicArrangement.uploadedTrackTwo.resourceNames == ["music_uploaded_track_2"])
        #expect(MusicArrangement.withIdentifier("uploaded_track_2") == .uploadedTrackTwo)
        // C-major pentatonic shifted up five semitones is F-major pentatonic.
        #expect(abs(GameRules.catchFrequency(forCatch: 1, transposedBy: 5) - 349.23) < 0.05)
    }

    @Test func thirdUploadedTrackPreservesItsGMinorRecordingAndMatchesTheCatchTune() {
        #expect(MusicArrangement.uploadedTrackThree.beatsPerMinute == 129.2)
        #expect(MusicArrangement.uploadedTrackThree.catchToneSemitones == -2)
        #expect(MusicArrangement.uploadedTrackThree.resourceNames == ["music_uploaded_track_3"])
        #expect(MusicArrangement.withIdentifier("uploaded_track_3") == .uploadedTrackThree)
        // Down two semitones gives Bb-major pentatonic, the relative-major scale of G minor.
        #expect(abs(GameRules.catchFrequency(forCatch: 1, transposedBy: -2) - 233.08) < 0.05)
    }

    @Test func fourthUploadedTrackPreservesItsAMajorRecordingAndMatchesTheCatchTune() {
        #expect(MusicArrangement.uploadedTrackFour.beatsPerMinute == 95.7)
        #expect(MusicArrangement.uploadedTrackFour.catchToneSemitones == -3)
        #expect(MusicArrangement.uploadedTrackFour.resourceNames == ["music_uploaded_track_4"])
        #expect(MusicArrangement.withIdentifier("uploaded_track_4") == .uploadedTrackFour)
        // C-major pentatonic down three semitones becomes A-major pentatonic.
        #expect(abs(GameRules.catchFrequency(forCatch: 1, transposedBy: -3) - 220.00) < 0.05)
    }

    @Test func fifthUploadedTrackPreservesItsEMajorRecordingAndMatchesTheCatchTune() {
        #expect(MusicArrangement.uploadedTrackFive.beatsPerMinute == 117.45)
        #expect(MusicArrangement.uploadedTrackFive.catchToneSemitones == 4)
        #expect(MusicArrangement.uploadedTrackFive.resourceNames == ["music_uploaded_track_5"])
        #expect(MusicArrangement.withIdentifier("uploaded_track_5") == .uploadedTrackFive)
        // C-major pentatonic shifted up four semitones becomes E-major pentatonic.
        #expect(abs(GameRules.catchFrequency(forCatch: 1, transposedBy: 4) - 329.63) < 0.05)
    }

    @Test func sixthUploadedTrackPreservesItsEFlatMajorRecordingAndMatchesTheCatchTune() {
        #expect(MusicArrangement.uploadedTrackSix.beatsPerMinute == 112.35)
        #expect(MusicArrangement.uploadedTrackSix.catchToneSemitones == 3)
        #expect(MusicArrangement.uploadedTrackSix.resourceNames == ["music_uploaded_track_6"])
        #expect(MusicArrangement.withIdentifier("uploaded_track_6") == .uploadedTrackSix)
        // C-major pentatonic shifted up three semitones becomes E-flat major.
        #expect(abs(GameRules.catchFrequency(forCatch: 1, transposedBy: 3) - 311.13) < 0.05)
    }

    @Test func aDroppedInSongIsPreferredOverTheLayeredLoop() {
        let loop: Set = ["music_melody", "music_drums", "music_bass"]
        #expect(MusicArrangement.preferred(available: loop) == .layeredLoop)
        #expect(MusicArrangement.preferred(available: loop.union(["music_song"])) == .song)
        #expect(MusicArrangement.preferred(available: loop.union(["music_uploaded_track"])) == .uploadedTrack)
        #expect(MusicArrangement.preferred(available: loop.union(["music_uploaded_track_2"])) == .uploadedTrackTwo)
        #expect(MusicArrangement.preferred(available: loop.union(["music_uploaded_track_3"])) == .uploadedTrackThree)
        #expect(MusicArrangement.preferred(available: loop.union(["music_uploaded_track_4"])) == .uploadedTrackFour)
        #expect(MusicArrangement.preferred(available: loop.union(["music_uploaded_track_5"])) == .uploadedTrackFive)
        #expect(MusicArrangement.preferred(available: loop.union(["music_uploaded_track_6"])) == .uploadedTrackSix)
        #expect(MusicArrangement.preferred(available: loop.union(["music_song", "music_song_instrumental", "music_song_vocals"])) == .songStems)
        // Half a pair of stems falls back to the full mix, or to the loop.
        #expect(MusicArrangement.preferred(available: loop.union(["music_song", "music_song_vocals"])) == .song)
        #expect(MusicArrangement.preferred(available: loop.union(["music_song_instrumental"])) == .layeredLoop)
        #expect(MusicArrangement.preferred(available: []) == nil)
    }

    @Test func soundtrackCatalogShufflesEveryCompleteSongAndUsesLayeredFallback() {
        let bundled = Set(["music_song_instrumental", "music_song_vocals", "music_afrobeat", "music_uploaded_track", "music_uploaded_track_2", "music_uploaded_track_3", "music_uploaded_track_4", "music_uploaded_track_5", "music_uploaded_track_6", "music_melody", "music_drums", "music_bass"])
        #expect(MusicArrangement.playable(available: bundled) == [.songStems, .afrobeat, .uploadedTrack, .uploadedTrackTwo, .uploadedTrackThree, .uploadedTrackFour, .uploadedTrackFive, .uploadedTrackSix])
        #expect(MusicArrangement.playable(available: ["music_melody", "music_drums", "music_bass"]) == [.layeredLoop])
    }

    @Test func soundtrackShuffleAvoidsRepeatingThePreviousSongWhenPossible() {
        let tracks: [MusicArrangement] = [.songStems, .afrobeat]
        #expect(MusicArrangement.next(after: .afrobeat, among: tracks) == .songStems)
        #expect(MusicArrangement.next(after: .songStems, among: [.songStems]) == .songStems)
        #expect(MusicArrangement.next(after: nil, among: []) == nil)
    }

    @Test func catchToneClimbsThePentatonicScaleAndWrapsAfterTwoOctaves() {
        #expect(GameRules.catchFrequency(forCatch: 1) == 261.63)
        #expect(GameRules.catchFrequency(forCatch: 2) == 293.66)
        #expect(GameRules.catchFrequency(forCatch: 6) == 523.26)
        #expect(GameRules.catchFrequency(forCatch: 11) == 261.63)
        let tune = (1...10).map { GameRules.catchFrequency(forCatch: $0) }
        #expect(tune == tune.sorted())
        #expect(tune.allSatisfy { $0 <= 880 })
    }

    // MARK: Streaks, shield and framing

    @Test func everyFifthPerfectInARowPaysAStreakBonus() {
        #expect(!GameRules.isStreakMilestone(0))
        #expect(!GameRules.isStreakMilestone(4))
        #expect(GameRules.isStreakMilestone(5))
        #expect(GameRules.isStreakMilestone(10))
        #expect(GameRules.isStreakMilestone(25))
        #expect(GameRules.streakBonus(forMultiplier: 1) == 300)
        #expect(GameRules.streakBonus(forMultiplier: 3) == 900)
    }

    @Test func theScreenNudgeGrowsWithTheChainAndStopsBeforeItIsTooMuch() {
        // The first Perfect of a chain is the smallest nudge, and every one after
        // it shakes the field a little harder...
        #expect(GameRules.perfectNudgeStrength(forStreak: 1) == GameRules.perfectNudgeStartPoints)
        #expect(GameRules.perfectNudgeStrength(forStreak: 2) > GameRules.perfectNudgeStrength(forStreak: 1))
        #expect(GameRules.perfectNudgeStrength(forStreak: 6) > GameRules.perfectNudgeStrength(forStreak: 3))
        // ...up to a point, so a long chain never makes the field unreadable.
        #expect(GameRules.perfectNudgeStrength(forStreak: 200) == GameRules.perfectNudgeMaximumPoints)
        #expect(GameRules.perfectNudgeStrength(forStreak: 200)
                == GameRules.perfectNudgeStrength(forStreak: 100))
        // A wash is a moment, and it is never drawn as a band across the field.
        #expect(GameRules.laneFlashSeconds < GameRules.hitPopSeconds * 4)
        #expect(GameRules.laneFlashAlpha < 0.5)
        // The Perfect counter pops, and never pops so far that it covers a lane.
        #expect(GameRules.streakPopScale > 1 && GameRules.streakPopScale < 1.4)
    }

    @MainActor @Test func aLongPerfectStreakPaysMilestonesAndArmsOneShield() {
        let (session, _) = autopilotRun(offset: 0, tiles: 40)
        #expect(session.perfectCatches >= GameRules.deepRunShieldStreak)
        #expect(session.shieldArmed)
        #expect(session.streakMilestones >= 1)
        // Tiles are scored as before, plus a milestone bonus for every five.
        #expect(session.score > session.tilesCaught * 120)
    }

    @Test func theFirstRunAlwaysGetsASaveAndLaterRunsOnlySometimesDo() {
        var firstRunRandom = SeedableRandomNumberGenerator(seed: 1)
        #expect(GameRules.shieldPlan(firstRun: true, using: &firstRunRandom) == GameRules.firstRunShieldStreak)

        var random = SeedableRandomNumberGenerator(seed: 99)
        let plans = (0..<400).map { _ in GameRules.shieldPlan(firstRun: false, using: &random) }
        let withSave = plans.compactMap { $0 }
        // Most runs carry no save at all...
        #expect(withSave.count < plans.count / 2)
        #expect(!withSave.isEmpty)
        // ...and a run that does carry one never gives it at a fixed moment.
        #expect(withSave.allSatisfy { GameRules.shieldStreakRange.contains($0) })
        #expect(Set(withSave).count > 1)
    }

    @Test func aSaveArmsAtItsStreakAndALongRunAlwaysGetsOne() {
        #expect(!GameRules.earnsShield(atPerfectStreak: 5, plannedStreak: 6, alreadyEarned: false))
        #expect(GameRules.earnsShield(atPerfectStreak: 6, plannedStreak: 6, alreadyEarned: false))
        #expect(!GameRules.earnsShield(atPerfectStreak: 12, plannedStreak: 12, alreadyEarned: true))
        // A run the draw gave no save to still gets one when it gets far up.
        #expect(!GameRules.earnsShield(
            atPerfectStreak: GameRules.deepRunShieldStreak - 1,
            plannedStreak: nil,
            alreadyEarned: false
        ))
        #expect(GameRules.earnsShield(
            atPerfectStreak: GameRules.deepRunShieldStreak,
            plannedStreak: nil,
            alreadyEarned: false
        ))
        #expect(GameRules.earnsShield(
            atPerfectStreak: GameRules.deepRunShieldStreak + 7,
            plannedStreak: nil,
            alreadyEarned: false
        ))
        // It arrives at or above the x3 combo, so the best moment is also the safest.
        #expect(GameRules.multiplier(forPerfectStreak: GameRules.firstRunShieldStreak) == 3)
    }

    @MainActor @Test func theShieldTakesTheFirstMissAndTheRunCarriesOn() {
        let defaults = UserDefaults(suiteName: "sigil-catch-tests-\(UUID().uuidString)")!
        let haptics = RecordingHaptics()
        let (session, _) = autopilotRun(offset: 0, tiles: 12, defaults: defaults, haptics: haptics)
        #expect(session.shieldArmed)
        let playedBeforeTheMiss = haptics.played.count

        let size = CGSize(width: 390, height: 844)
        var now: TimeInterval = 100
        // Stop steering: the next tile out of the orb's lane is missed.
        while session.phase == .running && session.shieldArmed && now < 160 {
            now += 1.0 / 60.0
            session.update(at: now, size: size)
        }

        #expect(!session.shieldArmed)
        #expect(session.phase == .running)
        #expect(haptics.played.dropFirst(playedBeforeTheMiss).contains(.themeChange))

        // Once spent, the next miss ends the run as usual.
        while session.phase == .running && now < 200 {
            now += 1.0 / 60.0
            session.update(at: now, size: size)
        }
        #expect(session.phase == .gameOver)
    }

    @Test func theGameOverPanelOnlyEverHintsAtTheScoreToBeat() {
        #expect(GameRules.nearMissHint(score: 600, bestScore: 900) == "300 SHORT OF YOUR BEST")
        // Nothing to chase is no hint at all, not a countdown of what is still
        // locked: the panel is about the run that just ended.
        #expect(GameRules.nearMissHint(score: 900, bestScore: 900) == nil)
        #expect(GameRules.nearMissHint(score: 120, bestScore: 0) == nil)
        #expect(GameRules.nearMissHint(score: 1_500, bestScore: 900) == nil)
    }

    // MARK: Review prompt

    @Test func theRatingPromptWaitsForAThirdRunAndANewBest() {
        #expect(!ReviewPrompt.shouldAsk(runsPlayed: 2, isNewBest: true, version: "1.0", lastAskedVersion: nil))
        #expect(!ReviewPrompt.shouldAsk(runsPlayed: 5, isNewBest: false, version: "1.0", lastAskedVersion: nil))
        #expect(ReviewPrompt.shouldAsk(runsPlayed: 3, isNewBest: true, version: "1.0", lastAskedVersion: nil))
        #expect(!ReviewPrompt.shouldAsk(runsPlayed: 9, isNewBest: true, version: "1.0", lastAskedVersion: "1.0"))
        #expect(ReviewPrompt.shouldAsk(runsPlayed: 9, isNewBest: true, version: "1.1", lastAskedVersion: "1.0"))
    }

    @Test func theWriteReviewLinkNeedsANumericAppStoreID() {
        #expect(ReviewPrompt.writeReviewURL(appStoreID: nil) == nil)
        #expect(ReviewPrompt.writeReviewURL(appStoreID: "  ") == nil)
        // Not an App Store id: better to fall back to the system prompt than
        // to open a link to a nonexistent app.
        #expect(ReviewPrompt.writeReviewURL(appStoreID: "SIGIL Catch") == nil)
        #expect(ReviewPrompt.writeReviewURL(appStoreID: "123456789")?.absoluteString
            == "itms-apps://itunes.apple.com/app/id123456789?action=write-review")
    }

    @MainActor @Test func aNewBestOnAThirdRunAsksForAReviewOncePerVersion() {
        let defaults = UserDefaults(suiteName: "sigil-catch-review-\(UUID().uuidString)")!
        defaults.set(2, forKey: ReviewPrompt.runsKey)
        let session = GameSession(defaults: defaults, haptics: RecordingHaptics())
        #expect(session.runsPlayed == 2)

        let size = CGSize(width: 390, height: 844)
        session.beginTouch(x: 195, size: size, now: 0, seed: 5)
        var steering = DragSteering(startX: 195, size: size)
        var now: TimeInterval = 0
        while session.phase == .running && session.tilesCaught < 4 && now < 30 {
            now += 1.0 / 120.0
            if let x = session.lowestTileCenterX(size: size) {
                steering.steer(session, toward: x)
            }
            session.update(at: now, size: size)
        }
        while session.phase == .running && now < 60 {
            now += 1.0 / 60.0
            session.update(at: now, size: size)
        }

        #expect(session.runsPlayed == 3)
        #expect(session.isNewBest)
        #expect(session.reviewPromptPending)

        session.noteReviewPromptShown()
        #expect(!session.reviewPromptPending)
        #expect(defaults.string(forKey: ReviewPrompt.lastAskedVersionKey) == ReviewPrompt.appVersion)
    }

    // MARK: Whole runs

    /// Plays a run by steering the orb to the lowest tile, offset from its centre by `offset`.
    @MainActor private func autopilotRun(
        offset: CGFloat,
        tiles: Int,
        defaults: UserDefaults = .standard,
        haptics: HapticPlaying? = nil
    ) -> (session: GameSession, maxMultiplier: Int) {
        let session = GameSession(defaults: defaults, haptics: haptics)
        let size = CGSize(width: 390, height: 844)
        session.beginTouch(x: 390 / 8, size: size, now: 0, seed: 11)
        var steering = DragSteering(startX: 390 / 8, size: size)
        var now: TimeInterval = 0
        var maxMultiplier = 1
        while session.phase == .running && session.tilesCaught < tiles && now < 60 {
            now += 1.0 / 120.0
            if let x = session.lowestTileCenterX(size: size) {
                steering.steer(session, toward: x + offset)
            }
            session.update(at: now, size: size)
            maxMultiplier = max(maxMultiplier, session.multiplier)
        }
        return (session, maxMultiplier)
    }

    @MainActor @Test func centredCatchesChainPerfectsIntoTheX3Combo() {
        let (session, maxMultiplier) = autopilotRun(offset: 0, tiles: 30)
        #expect(session.tilesCaught >= 30)
        #expect(session.perfectCatches >= 20)
        #expect(maxMultiplier == 3)
        #expect(session.score > session.tilesCaught * 120)
    }

    @MainActor @Test func offCentreCatchesScore60EachAndNeverBuildACombo() {
        let (session, maxMultiplier) = autopilotRun(offset: 30, tiles: 20)
        #expect(session.tilesCaught >= 20)
        #expect(session.perfectCatches <= 2)
        #expect(maxMultiplier == 1)
        #expect(session.score == (session.tilesCaught + session.perfectCatches) * 60)
    }

    @MainActor @Test func aRunShowsSpeedUpWhenTheFirstFasterStageRampsIn() {
        let (session, _) = autopilotRun(offset: 0, tiles: 30)
        #expect(session.tilesCaught >= 30)
        #expect(session.speedUpCues == 1)
        #expect(session.phase == .running)
    }

    @MainActor @Test func musicLayersFollowTilesCaughtNotTheBoostedScore() {
        let (session, _) = autopilotRun(offset: 0, tiles: 30)
        let mix = session.currentMusicMix
        #expect(mix == GameRules.musicMix(forTilesCaught: session.tilesCaught))
        #expect(mix.drums == 1)
        #expect(mix.bass == 1)
        #expect(mix.tempoRate > 1)
    }

    @MainActor @Test func musicToggleFlipsAndIsRemembered() {
        let session = GameSession()
        let before = session.musicEnabled
        session.toggleMusic()
        #expect(session.musicEnabled == !before)
        #expect(GameSession().musicEnabled == !before)
        session.toggleMusic()
        #expect(session.musicEnabled == before)
    }

    @MainActor @Test func screenShakePreferenceIsRememberedAndSettingsCanBeRestored() {
        let defaults = UserDefaults(suiteName: "sigil-catch-settings-\(UUID().uuidString)")!
        let session = GameSession(defaults: defaults, haptics: RecordingHaptics())
        #expect(session.screenShakeEnabled)

        session.toggleScreenShake()
        #expect(!session.screenShakeEnabled)
        #expect(!GameSession(defaults: defaults, haptics: RecordingHaptics()).screenShakeEnabled)

        session.toggleSound()
        session.toggleMusic()
        session.toggleHaptics()
        session.restoreDefaultSettings()

        #expect(session.soundEnabled)
        #expect(session.musicEnabled)
        #expect(session.hapticsEnabled)
        #expect(session.screenShakeEnabled)
        let restored = GameSession(defaults: defaults, haptics: RecordingHaptics())
        #expect(restored.soundEnabled)
        #expect(restored.musicEnabled)
        #expect(restored.hapticsEnabled)
        #expect(restored.screenShakeEnabled)
    }

    @MainActor @Test func settingsFeedbackOnlyBuzzesWhenHapticsAreEnabled() {
        let defaults = UserDefaults(suiteName: "sigil-catch-settings-feedback-\(UUID().uuidString)")!
        let haptics = RecordingHaptics()
        let session = GameSession(defaults: defaults, haptics: haptics)

        session.playSettingsFeedback()
        #expect(haptics.played == [.menuTap])
        #expect(haptics.prepareCount == 1)

        session.toggleHaptics()
        session.playSettingsFeedback()
        #expect(haptics.played == [.menuTap])
        #expect(haptics.prepareCount == 1)
    }

    // MARK: Look and layout

    @Test func holdToStartSitsClearlyBelowTheOrbOnEveryPhone() {
        let promptHeight: CGFloat = 50
        for size in [CGSize(width: 375, height: 647), CGSize(width: 390, height: 763), CGSize(width: 402, height: 806), CGSize(width: 440, height: 878)] {
            let orbBottom = GameRules.ballY(fieldHeight: size.height) + GameRules.ballRadius(fieldWidth: size.width)
            let promptCenter = GameRules.startPromptCenterY(fieldSize: size, promptHeight: promptHeight)
            let promptTop = promptCenter - promptHeight / 2
            #expect(promptTop - orbBottom >= 24, "prompt overlaps the orb on \(size)")
            #expect(promptCenter + promptHeight / 2 <= size.height, "prompt runs off the bottom on \(size)")
        }
    }

    @Test func aNewBestNeedsMoreThanTheOldBest() {
        #expect(GameRules.isNewBest(score: 120, previousBest: 60))
        #expect(!GameRules.isNewBest(score: 60, previousBest: 60))
        #expect(!GameRules.isNewBest(score: 0, previousBest: 0))
        #expect(GameRules.isNewBest(score: 60, previousBest: 0))
    }

    @MainActor @Test func beatingTheSavedBestMarksTheRunAsANewBest() {
        let defaults = UserDefaults(suiteName: "sigil-catch-tests-\(UUID().uuidString)")!
        defaults.set(120, forKey: "sigil-catch-best-v2")
        let (session, _) = autopilotRun(offset: 0, tiles: 6, defaults: defaults)
        #expect(session.score > 120)
        #expect(session.isNewBest)
        #expect(session.bestScore == session.score)

        defaults.set(1_000_000, forKey: "sigil-catch-best-v2")
        let (second, _) = autopilotRun(offset: 0, tiles: 6, defaults: defaults)
        #expect(second.score > 0)
        #expect(!second.isNewBest)
    }

    @Test func theCartoonGameFontIsBundledAndLoads() {
        #expect(GameFonts.register())
        #expect(GameFonts.uiFont(size: 20).fontName == GameFonts.displayName)
    }

    // MARK: Themes

    @Test func themesUnlockInOrderAtPerfectCatchMilestones() {
        let unlocks = GameThemes.all.map(\.unlockPerfects)
        #expect(unlocks.first == 0)
        #expect(unlocks == unlocks.sorted())
        #expect(Set(unlocks).count == unlocks.count)
        #expect(GameThemes.all.count == 40)
        #expect(GameThemes.perfectsPerThemeChange == 10)
        #expect(GameThemes.index(forPerfectCatches: 0) == 0)
        #expect(GameThemes.index(forPerfectCatches: 9) == 0)
        #expect(GameThemes.index(forPerfectCatches: 10) == 1)
        #expect(GameThemes.index(forPerfectCatches: 19) == 1)
        #expect(GameThemes.index(forPerfectCatches: 20) == 2)
        #expect(GameThemes.index(forPerfectCatches: 69) == 6)
        #expect(GameThemes.index(forPerfectCatches: 70) == 7)
    }

    @Test func pastTheLastThemeTheLooksKeepRotatingWithoutTheOpeningOne() {
        let last = GameThemes.all.count - 1
        let lastUnlock = GameThemes.all[last].unlockPerfects
        #expect(GameThemes.index(forPerfectCatches: lastUnlock + GameThemes.perfectsPerThemeChange - 1) == last)
        #expect(GameThemes.index(forPerfectCatches: lastUnlock + GameThemes.perfectsPerThemeChange) == 1)
        #expect(GameThemes.index(forPerfectCatches: lastUnlock + 2 * GameThemes.perfectsPerThemeChange) == 2)
        for step in 0..<40 {
            let index = GameThemes.index(forPerfectCatches: lastUnlock + step * GameThemes.perfectsPerThemeChange)
            #expect((1...last).contains(index))
        }
    }

    @Test func everyThemeHasItsBackgroundAndFourTileTextures() {
        #expect(Set(GameThemes.all.map(\.key)).count == GameThemes.all.count)
        for index in GameThemes.all.indices {
            let theme = GameThemes.all[index]
            #expect(theme.tileColors.count == 4)
            switch theme.art {
            case .textured:
                let background = UIImage(named: GameThemes.backgroundImageName(theme: index))
                #expect(background != nil, "missing \(GameThemes.backgroundImageName(theme: index))")
                for element in 0..<4 {
                    let name = GameThemes.tileImageName(theme: index, element: element)
                    let tile = UIImage(named: name)
                    #expect(tile != nil, "missing \(name)")
                    if let tile {
                        // 270 x 360 art plus 36 px of shadow padding on each side.
                        #expect(tile.size.width * tile.scale == 342)
                        #expect(tile.size.height * tile.scale == 432)
                    }
                }
            case .drawn(let drawn):
                // Drawn looks land in the same frame the generated textures
                // use. One tile is rendered per look: shading one costs about
                // 150k pixels, and the other three elements are the same path
                // with the look's next colour, so rendering all of them just
                // spends minutes on pixels the app itself renders ahead of use.
                let tile = drawn.tileImage(color: theme.tileColors[0], element: 0)
                #expect(tile.size == DrawnTheme.tileSize, "\(theme.key) tile is the wrong size")
                #expect(tile.cgImage != nil, "\(theme.key) tile has no pixels")
            case .remote:
                // A look from the server is downloaded when it is reached, so
                // its art is not in the app to check here.
                continue
            }
        }
    }

    @Test func everyDrawnLookRendersItsBackdrop() {
        for theme in GameThemes.all {
            guard case .drawn(let drawn) = theme.art else { continue }
            let backdrop = drawn.backgroundImage()
            #expect(backdrop.size == DrawnTheme.backgroundSize)
            #expect(backdrop.cgImage != nil)
        }
    }

    @MainActor @Test func aGoodRunMovesThroughThemesAndTheNextRunGoesBackToTheFirst() {
        let (session, _) = autopilotRun(offset: 0, tiles: 30)
        let slot = GameThemes.index(forPerfectCatches: session.perfectCatches)
        #expect(session.perfectCatches >= GameThemes.all[2].unlockPerfects)
        #expect(session.themeIndex == session.lookOrder[slot])
        #expect(session.themeChanges == slot)

        let size = CGSize(width: 390, height: 844)
        var now: TimeInterval = 100
        while session.phase == .running && now < 160 {
            now += 1.0 / 60.0
            session.update(at: now, size: size)
        }
        #expect(session.phase == .gameOver)
        // The death screen keeps the look the run reached...
        #expect(session.themeChanges > 0)
        session.beginTouch(x: 100, size: size, now: now + 1)
        // ...and the next run opens on the first look.
        #expect(session.phase == .running)
        #expect(session.themeIndex == 0)
        #expect(session.perfectCatches == 0)
    }

    @MainActor @Test func aDrawnFrameRendersTheTexturedTiles() {
        let session = GameSession(haptics: RecordingHaptics())
        let size = CGSize(width: 390, height: 844)
        session.beginTouch(x: 195, size: size, now: 0, seed: 3)
        session.update(at: 0.5, size: size)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            session.draw(in: context.cgContext, size: size, now: 0.5)
        }
        #expect(image.size == size)
    }

    // MARK: Haptics

    @Test func eachCatchBuzzesOnceWithTheBiggestMomentWinning() {
        #expect(GameRules.catchHaptic(quality: .good, levelUp: false, themeChanged: false) == .hitLight)
        #expect(GameRules.catchHaptic(quality: .perfect, levelUp: false, themeChanged: false) == .hitPerfect)
        #expect(GameRules.catchHaptic(quality: .perfect, levelUp: true, themeChanged: false) == .levelUp)
        #expect(GameRules.catchHaptic(quality: .good, levelUp: true, themeChanged: true) == .themeChange)
    }

    @MainActor @Test func everyTileTheOrbHitsFiresAHapticAndAMissFiresTheGameOverBuzz() {
        let defaults = UserDefaults(suiteName: "sigil-catch-tests-\(UUID().uuidString)")!
        let haptics = RecordingHaptics()
        let (session, _) = autopilotRun(offset: 0, tiles: 30, defaults: defaults, haptics: haptics)
        #expect(session.hapticsEnabled)
        #expect(haptics.prepareCount >= 1)
        // One buzz a catch, plus the extra tap a chained Perfect earns at 6, 12
        // and 20 in a row.
        #expect(haptics.played.count >= session.tilesCaught)
        #expect(haptics.played.contains(.hitPerfect))
        #expect(haptics.played.contains(.levelUp))
        #expect(haptics.played.contains(.chainTap))
        #expect(haptics.played.filter { $0 == .themeChange }.count == session.themeChanges)

        let size = CGSize(width: 390, height: 844)
        var now: TimeInterval = 100
        while session.phase == .running && now < 160 {
            now += 1.0 / 60.0
            session.update(at: now, size: size)
        }
        #expect(haptics.played.last == .gameOver)

        let before = haptics.played.count
        let (offCentre, _) = autopilotRun(offset: 30, tiles: 10, defaults: defaults, haptics: haptics)
        #expect(offCentre.tilesCaught >= 10)
        #expect(haptics.played.count - before >= offCentre.tilesCaught)
        #expect(haptics.played.suffix(offCentre.tilesCaught).filter { $0 == .hitLight }.count >= 7)
    }

    @MainActor @Test func theHapticsButtonSilencesBuzzesAndTurningItBackOnGivesASampleBuzz() {
        let defaults = UserDefaults(suiteName: "sigil-catch-tests-\(UUID().uuidString)")!
        let haptics = RecordingHaptics()
        let session = GameSession(defaults: defaults, haptics: haptics)
        session.toggleHaptics()
        #expect(!session.hapticsEnabled)
        #expect(!GameSession(defaults: defaults, haptics: RecordingHaptics()).hapticsEnabled)

        let (run, _) = autopilotRun(offset: 0, tiles: 8, defaults: defaults, haptics: haptics)
        #expect(run.tilesCaught >= 8)
        #expect(haptics.played.isEmpty)

        session.toggleHaptics()
        #expect(session.hapticsEnabled)
        #expect(haptics.played == [.switchedOn])
    }

    @Test func everyHapticEventHasAValidCoreHapticsPattern() throws {
        for event in HapticEvent.allCases {
            _ = try GameHaptics.pattern(for: event)
        }
    }
}
