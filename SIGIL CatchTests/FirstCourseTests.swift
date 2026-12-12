import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import SIGIL_Catch

struct FirstCourseTests {
    private var phone: CGSize { CGSize(width: 390, height: 844) }

    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: "sigil-catch-course-\(UUID().uuidString)")!
    }

    @Test func theCourseIsEighteenTilesStartingAndFinishingInTheMiddle() {
        let course = GameRules.firstCourse
        #expect(course.count == 18)
        #expect(course.first?.center == 0.5)
        #expect(course.last?.center == 0.5)
        #expect(course.last?.isGold == true)
        // The opening three are straight and wide, so the first catches are easy.
        #expect(course.prefix(3).allSatisfy { $0.drift == 0 && $0.width == 0.26 })
        // Two tiles teach the centre hit.
        #expect(course[3].hasCentreStripe && course[4].hasCentreStripe)
        // Then the course sways, so the hand learns to follow a moving tile.
        #expect(course[6...9].allSatisfy { $0.drift > 0 })
    }

    @Test func noCourseTileJumpsFurtherAcrossThanTheOrbCanFollow() {
        for (previous, next) in zip(GameRules.firstCourse, GameRules.firstCourse.dropFirst()) {
            #expect(abs(next.center - previous.center) <= GameRules.courseMaximumCentreStep)
        }
    }

    @Test func everyCourseTileStaysInsideTheField() {
        for tile in GameRules.firstCourse {
            #expect(tile.center - tile.width / 2 >= 0)
            #expect(tile.center + tile.width / 2 <= 1)
            // The sway has to stay in the field as well, or a tile would drift
            // off the edge and become unreachable.
            #expect(tile.center - tile.width / 2 - tile.drift >= 0)
            #expect(tile.center + tile.width / 2 + tile.drift <= 1)
        }
    }

    @Test func theCourseFallsAtOneSteadyPaceOfItsOwn() {
        // The course never speeds up with the catches: it is the same lesson
        // whatever the run would otherwise have reached.
        #expect(GameRules.courseFallSpeed > 0)
        #expect(GameRules.courseFallSpeed < GameRules.fallSpeed(forTilesCaught: 0))
        let seconds = Double(GameRules.courseSpawnGapSeconds) * Double(GameRules.firstCourse.count)
        #expect(seconds > 20 && seconds < 30)
    }

    @MainActor private func newPlayerSession(
        defaults: UserDefaults? = nil
    ) -> GameSession {
        let session = GameSession(defaults: defaults ?? freshDefaults())
        session.prepareFirstCourse()
        return session
    }

    @MainActor @Test func aNewPlayerPlaysTheScriptedCourse() {
        let session = newPlayerSession()
        #expect(session.isFirstCoursePending)
        session.beginTouch(x: phone.width / 2, size: phone, now: 0, seed: 7)
        #expect(session.phase == .running)
        #expect(session.isFirstCourseRun)
    }

    @MainActor @Test func aPlayerPastTheirFirstRunKeepsTheOrdinaryGame() {
        let defaults = freshDefaults()
        defaults.set(4, forKey: ReviewPrompt.runsKey)
        let session = GameSession(defaults: defaults)
        session.prepareFirstCourse()
        #expect(!session.isFirstCoursePending)
        session.beginTouch(x: phone.width / 2, size: phone, now: 0, seed: 7)
        #expect(!session.isFirstCourseRun)
    }

    @MainActor @Test func theCourseEndsOnItsOwnAfterItsLastTile() {
        let session = newPlayerSession()
        let size = phone
        session.beginTouch(x: size.width / 2, size: size, now: 0, seed: 7)

        // Steer to keep every tile: the course is short enough to autopilot.
        var steering = DragSteering(startX: size.width / 2, size: size)
        var now: TimeInterval = 0
        while session.phase == .running && now < 90 {
            now += 1.0 / 120.0
            if let x = session.lowestTileCenterX(size: size) {
                steering.steer(session, toward: x)
            }
            session.update(at: now, size: size)
        }

        #expect(session.phase == .gameOver)
        #expect(session.endReason == .courseCompleted)
        // 22 pads are caught: the chord's second pad is an alternative on
        // the same beat, not a 23rd required catch.
        #expect(session.tilesCaught == 22)
        // A Perfect pays 10 and a Good 5, so a first run's score is small.
        #expect(session.score > 0 && session.score <= 220)
        #expect(session.bestCombo > 0)
        #expect(!session.canRevive)
        // The course is done once, and the next run is the ordinary game.
        #expect(!session.isFirstCoursePending)
    }

    @MainActor @Test func theCourseIsRememberedBetweenLaunches() {
        let defaults = freshDefaults()
        let session = GameSession(defaults: defaults)
        session.prepareFirstCourse()
        let size = phone
        session.beginTouch(x: size.width / 2, size: size, now: 0, seed: 7)
        var steering = DragSteering(startX: size.width / 2, size: size)
        var now: TimeInterval = 0
        while session.phase == .running && now < 90 {
            now += 1.0 / 120.0
            if let x = session.lowestTileCenterX(size: size) {
                steering.steer(session, toward: x)
            }
            session.update(at: now, size: size)
        }

        let openedAgain = GameSession(defaults: defaults)
        openedAgain.prepareFirstCourse()
        #expect(!openedAgain.isFirstCoursePending)
        openedAgain.beginTouch(x: size.width / 2, size: size, now: 0, seed: 9)
        #expect(!openedAgain.isFirstCourseRun)
    }

    @MainActor @Test func aMissInTheFirstCourseBreaksTheComboAndTheCourseCarriesOn() {
        let session = newPlayerSession()
        let size = phone
        // The orb starts far out on the left, so the course's first pads are
        // missed. There is no fail in the first course: the run carries on
        // to the last pad instead of ending on the first miss.
        session.beginTouch(x: 20, size: size, now: 0, seed: 7)
        var now: TimeInterval = 0
        while session.phase == .running && now < 30 {
            now += 1.0 / 60.0
            session.update(at: now, size: size)
        }
        #expect(session.phase == .gameOver)
        #expect(session.endReason == .courseCompleted)
        #expect(session.tilesCaught < 22)
        #expect(!session.isFirstCoursePending)

        session.beginTouch(x: size.width / 2, size: size, now: now + 1, seed: 11)
        #expect(session.phase == .running)
        #expect(!session.isFirstCourseRun)
        #expect(session.tilesCaught == 0)
    }

    @Test func aCourseFinishIsNotAMiss() {
        #expect(GameRules.endReason(for: .completedCourse) == .courseCompleted)
        #expect(GameEndReason.courseCompleted.rawValue == "YOU'VE GOT IT")
        #expect(GameRules.endReason(for: .missedTile) == .missed)
    }

    // MARK: The first run's retry and quiet assist

    @Test func theQuietAssistWidensAndSlowsTheCourseOnlyAfterEarlyMisses() {
        // Nothing is widened or slowed before the first run keeps missing.
        let fresh = GameRules.firstRunAssist(forMisses: 0)
        #expect(fresh.widen == 0 && fresh.speed == 1)
        let two = GameRules.firstRunAssist(forMisses: 2)
        #expect(two.widen == 0 && two.speed == 1)

        // Three misses widen every tile by 4 units and slow the fall by 15%.
        let three = GameRules.firstRunAssist(forMisses: 3)
        #expect(abs(three.widen - 0.04) < 0.0001)
        #expect(abs(three.speed - 0.85) < 0.0001)

        // Five widen by 6 units and slow it by 25%, and it never grows past that.
        for misses in 5...40 {
            let assist = GameRules.firstRunAssist(forMisses: misses)
            #expect(abs(assist.widen - 0.06) < 0.0001)
            #expect(abs(assist.speed - 0.75) < 0.0001)
        }
    }

    @MainActor private func runUntilMiss(
        _ session: GameSession,
        size: CGSize,
        from start: TimeInterval
    ) -> TimeInterval {
        var now = start
        while session.phase == .running && now < start + 30 {
            now += 1.0 / 60.0
            session.update(at: now, size: size)
        }
        return now
    }

    @MainActor @Test func aFirstRunWithNoHitsStillFinishesTheCourse() {
        let defaults = freshDefaults()
        let session = newPlayerSession(defaults: defaults)
        let size = phone
        // The orb waits out on the left, so pads are missed before a single
        // hit. No miss ends the course, so it still finishes on its last pad
        // and Part Two opens; there is no try-again panel to offer.
        session.beginTouch(x: 20, size: size, now: 0, seed: 7)
        let now = runUntilMiss(session, size: size, from: 0)

        #expect(session.phase == .gameOver)
        #expect(session.endReason == .courseCompleted)
        #expect(!session.isFirstRunRetry)
        #expect(!session.showsTryAgain)
        #expect(session.isPartTwoUnlocked)

        session.restartRunFromPanel(now: now + 1)
        #expect(session.phase == .running)
        #expect(session.tilesCaught == 0)
        #expect(!session.isFirstCourseRun)
    }

    @MainActor @Test func aFirstRunThatReachesItsHitsOpensPartTwoForGood() {
        let defaults = freshDefaults()
        let session = newPlayerSession(defaults: defaults)
        let size = phone
        session.beginTouch(x: size.width / 2, size: size, now: 0, seed: 7)

        // Keep every tile until the run has its hits.
        var steering = DragSteering(startX: size.width / 2, size: size)
        var now: TimeInterval = 0
        while session.phase == .running && session.tilesCaught < GameRules.firstRunHitsToKeep && now < 60 {
            now += 1.0 / 120.0
            if let x = session.lowestTileCenterX(size: size) {
                steering.steer(session, toward: x)
            }
            session.update(at: now, size: size)
        }
        #expect(session.tilesCaught == GameRules.firstRunHitsToKeep)

        // Then stop steering: later pads are missed, which breaks the combo
        // but never ends the course, and finishing it opens Part Two.
        now = runUntilMiss(session, size: size, from: now)
        #expect(session.phase == .gameOver)
        #expect(session.endReason == .courseCompleted)
        #expect(!session.isFirstRunRetry)
        #expect(session.isPartTwoUnlocked)
        #expect(GameSession(defaults: defaults).isPartTwoUnlocked)
    }

    @MainActor @Test func replayingTheFirstRunNeverTakesPartTwoAway() {
        let defaults = freshDefaults()
        defaults.set(3, forKey: "sigil-catch-first-run-misses")
        defaults.set(true, forKey: "sigil-catch-first-course-completed")
        defaults.set(true, forKey: "sigil-catch-part-two-unlocked")
        let session = newPlayerSession(defaults: defaults)
        #expect(!session.isFirstCoursePending)

        session.replayFirstRun()

        #expect(session.isFirstCoursePending)
        #expect(session.isPartTwoUnlocked)
        #expect(session.firstRunMisses == 0)
    }

    // MARK: Pads and ball shape

    @Test func firstCoursePadsAreLandingPadsNotGiantBlocks() {
        // No pad covers half the field, and the pad height the run judges
        // and draws is a flat slab, far below the old falling-block height.
        #expect(Beatmap.fallback.notes.allSatisfy { $0.width <= 0.34 })
        let pad = GameRules.padHeight(fieldScale: 1)
        let block = GameRules.tileHeight(laneWidth: 390 / 4, screenHeight: 844)
        #expect(pad < block / 3)
    }

    @Test func theBallStaysRoundAtTheBottomOfItsBounce() {
        // Landing squash is slight, so the ball never reads as a flat ellipse.
        #expect(GameRules.bounceSquash(at: 0) > 0.85)
        #expect(GameRules.bounceSquash(at: 1) < 1.1)
        #expect(GameRules.noteScore(for: .perfect) == 10)
        #expect(GameRules.noteScore(for: .good) == 5)
    }

    // MARK: The centre lesson

    @Test func theCentreLessonIsTheTwoStripedTilesFallingSlowly() {
        let striped = GameRules.firstCourse.filter(\.hasCentreStripe)
        #expect(striped.count == GameRules.lessonTiles)
        // The lesson tiles are 26 wide, so a lesson is not a different course.
        #expect(striped.allSatisfy { abs($0.width - 0.26) < 0.0001 })

        // They fall at 13 units a second, where a unit is a hundredth of the
        // field's height, which is slower than the rest of the course.
        let height: CGFloat = 844
        let lesson = GameRules.lessonFallSpeed(fieldHeight: height)
        let course = GameRules.courseFallSpeed * GameRules.fieldScale(forFieldHeight: height)
        #expect(abs(lesson - height * 0.13) < 0.001)
        #expect(lesson < course)

        // Once taught, the stripe is a hint rather than a lesson.
        #expect(GameRules.taughtStripeAlpha < GameRules.lessonStripeAlpha)
    }

    @MainActor @Test func theTwoCentreTilesTeachTheLessonOnceAndItIsNeverSaidAgain() {
        let defaults = freshDefaults()
        let session = newPlayerSession(defaults: defaults)
        let size = phone
        #expect(!session.hasLearnedCentre)

        session.beginTouch(x: size.width / 2, size: size, now: 0, seed: 7)
        var steering = DragSteering(startX: size.width / 2, size: size)
        // The lesson tiles fall at the lesson's slow pace, so the run is given
        // time to reach past them.
        var now: TimeInterval = 0
        while session.phase == .running && session.tilesCaught < GameRules.lessonTiles + 3 && now < 180 {
            now += 1.0 / 120.0
            if let x = session.lowestTileCenterX(size: size) {
                steering.steer(session, toward: x)
            }
            session.update(at: now, size: size)
        }

        #expect(session.tilesCaught >= GameRules.lessonTiles + 3)
        #expect(session.hasLearnedCentre)
        // It is said once, ever: the stripes stay a hint in every later run.
        #expect(GameSession(defaults: defaults).hasLearnedCentre)
    }
}
