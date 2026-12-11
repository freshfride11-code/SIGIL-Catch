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

    @MainActor private func newPlayerSession() -> GameSession {
        let session = GameSession(defaults: freshDefaults())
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
        #expect(session.tilesCaught == GameRules.firstCourse.count)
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

    @MainActor @Test func aRunBeforeTheCourseIsFinishedPlaysItFromTheFirstTile() {
        let session = newPlayerSession()
        let size = phone
        // The orb starts far out on the left, so the course's first tile falls
        // past it: the lesson is left unfinished.
        session.beginTouch(x: 20, size: size, now: 0, seed: 7)
        var now: TimeInterval = 0
        while session.phase == .running && now < 20 {
            now += 1.0 / 60.0
            session.update(at: now, size: size)
        }
        #expect(session.phase == .gameOver)
        #expect(session.endReason == .missed)
        #expect(session.isFirstCoursePending)

        session.beginTouch(x: size.width / 2, size: size, now: now + 1, seed: 11)
        #expect(session.isFirstCourseRun)
        #expect(session.tilesCaught == 0)
    }

    @Test func aCourseFinishIsNotAMiss() {
        #expect(GameRules.endReason(for: .completedCourse) == .courseCompleted)
        #expect(GameEndReason.courseCompleted.rawValue == "YOU'VE GOT IT")
        #expect(GameRules.endReason(for: .missedTile) == .missed)
    }
}
