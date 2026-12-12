import CoreGraphics
import Foundation

/// Why a run ended. Missing a tile is the only way to lose: lifting the finger
/// off the ball does not end the run.
enum GameEndCause {
    case missedTile
    /// The scripted first course is finished: its last tile was caught.
    case completedCourse
    /// The player ended the run themselves, from the pause.
    case endedRun
}

enum GameEndReason: String, Equatable {
    case missed = "MISSED"
    case courseCompleted = "YOU'VE GOT IT"
    case runEnded = "RUN ENDED"
}

enum GameRules {
    static let laneCount = 4
    static let restartDelay: TimeInterval = 0.45
    static let maximumFrameDelta: TimeInterval = 0.033
    /// How long the orb takes to close most of the distance to where the hand
    /// has asked it to go: a 45 ms time constant is a critically damped follow
    /// with no overshoot, so the orb never rings around the finger.
    static let ballFollowResponse: CGFloat = 0.028

    /// The orb moves by this share of the thumb's own movement. The hand can
    /// stay low and near the middle of the screen while the orb crosses the
    /// whole field, which is what a fast game asks for.
    static let dragGain: CGFloat = 1.15

    /// The orb's centre stays this far inside the field, as a share of its
    /// width: it is never pinned against an edge the tiles cannot reach from.
    static let ballClampLow: CGFloat = 0.05
    static let ballClampHigh: CGFloat = 0.95

    /// A touch in the top 30% of the screen is the score and the corner
    /// buttons, not the field: it never takes the orb.
    static let ignoredTopShare: CGFloat = 0.3

    /// After a pause, the tiles ramp from standing still back to full speed over
    /// this long, so a resumed run does not jolt.
    static let resumeRampSeconds: Double = 0.3

    static func easedPosition(current: CGFloat, target: CGFloat, delta: CGFloat) -> CGFloat {
        guard delta > 0 else { return current }
        let safeResponse = max(ballFollowResponse, 0.001)
        let progress = 1 - exp(-Double(delta / safeResponse))
        return current + (target - current) * CGFloat(progress)
    }

    // MARK: Hit feedback

    /// The white flash a tile gives as it is struck, and the pop it does with
    /// it: the flash is gone in 60 ms, the pop is back to its size in 120 ms.
    static let hitFlashSeconds: CGFloat = 0.10
    /// How long the struck slab stays on screen cracking apart before only
    /// its flying fragments are left: long enough to read as a break, short
    /// enough that the next pad owns the field.
    static let hitPopSeconds: CGFloat = 0.22
    static let hitPopScale: CGFloat = 1.04
    /// Solid fragments a shattered pad throws: a Perfect breaks it into
    /// more, faster pieces than a Good.
    static let goodFragmentCount = 9
    static let perfectFragmentCount = 16

    /// The ring a Perfect throws off the orb: it starts at 4 units and grows to
    /// 14 over 300 ms, where a unit is a hundredth of the field's width.
    static let perfectRingStartUnits: CGFloat = 4
    static let perfectRingEndUnits: CGFloat = 14
    static let perfectRingSeconds: CGFloat = 0.3

    /// Sparks a catch throws, and how long they live.
    static let goodSparkCount = 6
    static let perfectSparkCount = 10
    static let sparkLifeSeconds: CGFloat = 0.35

    /// The Perfect tune climbs these semitones, one note per Perfect in a row,
    /// and holds the last one until a Good starts it over.
    static let perfectLadderSemitones: [Int] = [0, 2, 4, 7, 9, 12]

    /// Chained Perfects that earn an extra tap on the hit.
    static let chainTapStrengths: [Int] = [6, 12, 20]

    /// How far a missed tile dims the field, and for how long. No shake: a miss
    /// is a quiet end, not an explosion.
    static let missDimAlpha: CGFloat = 0.25
    static let missDimSeconds: CGFloat = 0.25

    /// The lane a Perfect landed in washes in the look's accent for this long, at
    /// this strength: the chain is read on the field, not only on the tile.
    static let laneFlashSeconds: CGFloat = 0.28
    static let laneFlashAlpha: CGFloat = 0.30

    /// The whole screen nudges on a Perfect, for this long. The nudge starts
    /// small and grows with the streak, up to a point, so a long chain is felt
    /// without the field ever being hard to read.
    static let perfectNudgeSeconds: CGFloat = 0.16
    static let perfectNudgeStartPoints: CGFloat = 1.4
    static let perfectNudgePerStreak: CGFloat = 0.7
    static let perfectNudgeMaximumPoints: CGFloat = 6

    /// How far the Perfect counter pops as another one lands.
    static let streakPopScale: CGFloat = 1.2

    /// The share of the screen's nudge a streak of this length earns: it grows
    /// with every Perfect in a row and stops before the field is hard to follow.
    static func perfectNudgeStrength(forStreak streak: Int) -> CGFloat {
        let steps = CGFloat(max(0, streak - 1))
        return min(perfectNudgeMaximumPoints, perfectNudgeStartPoints + steps * perfectNudgePerStreak)
    }

    /// The note a tile of a song's chart plays, in the song's own key: the tile
    /// carries a semitone of the chart's scale, and the key moves it into tune
    /// with the track, so a smash is never out of key.
    static func noteFrequency(semitone: Int, keySemitones: Int = 0) -> Double {
        let pitch = semitone + keySemitones
        return 261.63 * pow(2, Double(pitch) / 12)
    }

    /// A Perfect plays the tile's note full, with the contact's own thump over
    /// it; a Good plays the same note quieter, so the grade is heard as well as
    /// seen. A miss plays no note at all.
    static let perfectNoteVolume: Float = 0.8
    static let goodNoteVolume: Float = 0.4

    /// The note a Perfect in a row plays: the ladder above, held at its top, in
    /// the music's key so a chain stays musical.
    static func perfectLadderFrequency(step: Int, transposedBy semitones: Int = 0) -> Double {
        let index = min(max(step, 0), perfectLadderSemitones.count - 1)
        let semitone = perfectLadderSemitones[index] + semitones
        return 261.63 * pow(2, Double(semitone) / 12)
    }

    // MARK: Pace

    /// The run speeds up in stages, by tiles caught (not score): each stage
    /// holds a steady pace that creeps up a little, then a short ramp of
    /// `speedRampTiles` catches lifts it to the next. It is a gradual build:
    /// every step is small, and the pace is nowhere near its old two minutes
    /// after five minutes of play, so a run stays playable into its later
    /// rounds rather than running away in the first minute.
    ///
    /// The steps are spaced over the catches a player makes: the first few
    /// minutes are a gentle lift, and the run only reaches its top speed after
    /// a long run, rather than a sprint that tops out a minute in.
    static let speedStages: [(fromCatch: Int, speed: CGFloat)] = [
        (0, 360),
        (30, 390),
        (60, 425),
        (100, 465),
        (150, 510),
        (210, 560),
        (280, 615),
        (360, 675),
        (450, 740),
        (550, 810),
        (660, 885),
        (780, 965),
        (920, 1_050),
        (1_080, 1_140),
        (1_260, 1_240),
        (1_460, 1_350),
        (1_680, 1_470),
    ]
    static let speedRampTiles = 8
    /// Within a stage the pace still creeps up a little, so it never feels
    /// static, but by at most half the step to the next stage, so each ramp is
    /// still felt and the build stays gradual.
    static let inStageSpeedCreep: CGFloat = 1.2
    static let maximumCreepShareOfStep: CGFloat = 0.5

    /// Which pace stage (0 = the opening stage) this many catches has reached.
    static func speedStage(forTilesCaught caught: Int) -> Int {
        let caught = max(0, caught)
        return (speedStages.lastIndex { caught >= $0.fromCatch }) ?? 0
    }

    static func fallSpeed(forTilesCaught caught: Int) -> CGFloat {
        let caught = max(0, caught)
        let stage = speedStage(forTilesCaught: caught)
        let current = speedStages[stage]
        guard stage + 1 < speedStages.count else { return current.speed }
        let next = speedStages[stage + 1]
        let rampStart = next.fromCatch - speedRampTiles
        let creep = min(
            CGFloat(max(0, min(caught, rampStart) - current.fromCatch)) * inStageSpeedCreep,
            (next.speed - current.speed) * maximumCreepShareOfStep
        )
        let plateau = current.speed + creep
        guard caught > rampStart else { return plateau }
        let progress = CGFloat(caught - rampStart) / CGFloat(speedRampTiles)
        return plateau + (next.speed - plateau) * progress
    }

    /// True on the catch where the pace starts ramping up to its next stage: the
    /// game flashes "SPEED UP" then, so the player feels each level-up coming.
    static func speedRampBegins(atTilesCaught caught: Int) -> Bool {
        speedStages.dropFirst().contains { caught == $0.fromCatch - speedRampTiles }
    }

    static var maximumFallSpeed: CGFloat { speedStages.last?.speed ?? 2_300 }

    /// Gap between tiles, in tile heights: roomy at first, and tighter as the
    /// run goes on, but slowly, so the field stays readable far longer.
    static func spawnGapMultiplier(forTilesCaught caught: Int) -> CGFloat {
        max(1.6, 2.0 - CGFloat(max(0, caught)) * 0.0012)
    }

    // MARK: Pattern stages

    /// What a stage of the run looks like. Plain is tiles falling straight
    /// down; each pattern ticket adds its own kind here.
    enum StageKind: Equatable {
        case plain
        case zigzag
    }

    /// A stage of the run that starts at a catch and lasts a number of catches.
    struct PatternStage: Equatable {
        let fromCatch: Int
        let catches: Int
        let kind: StageKind
    }

    /// The run's pattern stages, in catch order. A zigzag stage runs from catch
    /// 120 for 10 catches; the other pattern tickets add theirs here.
    static let patternStages: [PatternStage] = [
        PatternStage(fromCatch: 120, catches: 10, kind: .zigzag),
    ]
    /// Patterns never start before this many catches, so the opening is plain.
    static let patternFirstCatch = 60
    /// A pattern stage is announced this many catches before it starts: the
    /// lanes light up and the PATTERN banner plays, so the player sees it coming.
    static let patternLeadInCatches = 3
    /// How long the lanes stay lit after the announcement.
    static let patternWarningSeconds: CGFloat = 1

    /// The pattern stage this many catches falls in, if any.
    static func patternStage(forTilesCaught caught: Int, in stages: [PatternStage] = patternStages) -> PatternStage? {
        guard caught >= patternFirstCatch else { return nil }
        return stages.first { caught >= $0.fromCatch && caught < $0.fromCatch + $0.catches }
    }

    /// The kind of stage this many catches falls in.
    static func stageKind(forTilesCaught caught: Int, in stages: [PatternStage] = patternStages) -> StageKind {
        patternStage(forTilesCaught: caught, in: stages)?.kind ?? .plain
    }

    /// The quiet gap, in seconds, after a pattern stage before plain tiles return.
    static let patternEndPauseSeconds: CGFloat = 0.8

    /// The lane for the next tile in a zigzag stage: one lane over from the one
    /// before, alternating left and right across the field, so each tile lands
    /// a lane away. At the edges it turns back toward the middle.
    static func zigzagLane(previousLane: Int?) -> Int {
        guard let previousLane, (0..<laneCount).contains(previousLane) else { return 0 }
        if previousLane == 0 { return 1 }
        if previousLane == laneCount - 1 { return laneCount - 2 }
        return previousLane + 1
    }

    /// The gap, in tile heights, a zigzag stage keeps between tiles: never less
    /// than two, so the player always has time to move the orb across a lane.
    static let zigzagMinimumGap: CGFloat = 2

    static func patternStageEnds(atTilesCaught caught: Int, in stages: [PatternStage] = patternStages) -> Bool {
        stages.contains { $0.fromCatch >= patternFirstCatch && caught == $0.fromCatch + $0.catches }
    }

    /// True on the catch where a pattern stage is announced.
    static func patternWarningBegins(atTilesCaught caught: Int, in stages: [PatternStage] = patternStages) -> Bool {
        stages.contains { $0.fromCatch >= patternFirstCatch && caught == $0.fromCatch - patternLeadInCatches }
    }

    // MARK: First course

    /// One tile of the scripted first run's course. Every new player meets the
    /// same 18 tiles in the same order, so the first run teaches the game the
    /// same way every time. A course tile is placed by its own centre and width
    /// rather than by a lane, so the course is the same shape on every screen.
    struct CourseTile: Equatable {
        /// The tile's centre, as a share of the field's width (0.5 is the middle).
        let center: CGFloat
        /// The tile's width, as a share of the field's width.
        let width: CGFloat
        /// How far the tile sways either side of its centre on its way down, as
        /// a share of the field's width. Zero falls straight.
        let drift: CGFloat
        /// The bright line down the tile's middle that teaches a Perfect catch.
        let hasCentreStripe: Bool
        /// The course's last tile, drawn in gold.
        let isGold: Bool

        init(
            center: CGFloat,
            width: CGFloat,
            drift: CGFloat = 0,
            hasCentreStripe: Bool = false,
            isGold: Bool = false
        ) {
            self.center = center
            self.width = width
            self.drift = drift
            self.hasCentreStripe = hasCentreStripe
            self.isGold = isGold
        }
    }

    /// The first run's course: three straight tiles opening the field, then two
    /// with a bright middle that teach the centre hit, then a zigzag that sways,
    /// then straight and swaying tiles mixed, and a gold tile to finish on.
    /// Consecutive centres never move more than `courseMaximumCentreStep`, so
    /// the orb always has time to follow the course across.
    static let firstCourse: [CourseTile] = [
        CourseTile(center: 0.50, width: 0.26),
        CourseTile(center: 0.42, width: 0.26),
        CourseTile(center: 0.58, width: 0.26),
        CourseTile(center: 0.38, width: 0.26, hasCentreStripe: true),
        CourseTile(center: 0.62, width: 0.26, hasCentreStripe: true),
        CourseTile(center: 0.50, width: 0.22),
        CourseTile(center: 0.50, width: 0.22, drift: 0.10),
        CourseTile(center: 0.40, width: 0.22, drift: 0.10),
        CourseTile(center: 0.60, width: 0.22, drift: 0.10),
        CourseTile(center: 0.50, width: 0.22, drift: 0.10),
        CourseTile(center: 0.36, width: 0.22),
        CourseTile(center: 0.58, width: 0.22, drift: 0.10),
        CourseTile(center: 0.44, width: 0.22),
        CourseTile(center: 0.64, width: 0.22, drift: 0.10),
        CourseTile(center: 0.50, width: 0.22),
        CourseTile(center: 0.50, width: 0.22, drift: 0.10),
        CourseTile(center: 0.50, width: 0.22),
        CourseTile(center: 0.50, width: 0.22, drift: 0.10, isGold: true),
    ]

    /// The furthest a tile's centre may move from one course tile to the next.
    static let courseMaximumCentreStep: CGFloat = 0.24

    /// The scripted course falls at one steady pace, so every new player meets
    /// the same tiles at the same speed whatever song is playing: a little
    /// slower than the game's opening pace, because it is the first minute.
    static let courseFallSpeed: CGFloat = 320

    /// How long the course takes from one tile to the next, so its 18 tiles
    /// last about 25 seconds.
    static let courseSpawnGapSeconds: CGFloat = 1.35
    static var courseSpawnGap: CGFloat { courseFallSpeed * courseSpawnGapSeconds }

    /// How fast a swaying course tile crosses from one side of its drift to the
    /// other: about one sway per fall.
    static let courseDriftRate: CGFloat = 2.6

    /// Where the course's first tile waits, frozen, for the player's first
    /// touch: near the top of the field so the fall is seen from its start.
    static func courseStartTop(fieldHeight: CGFloat) -> CGFloat {
        max(0, fieldHeight) * 0.12
    }

    /// Hits a first run must reach before it counts as taught: short of this a
    /// miss is a try again, and at this the player has got it.
    static let firstRunHitsToKeep = 5

    /// The quiet assist the first run gives, by the misses it has taken: every
    /// tile of the course widens by these units and the course falls by this
    /// share of its pace. It is never announced, and it starts over when the
    /// course is finished.
    static let firstRunAssists: [(misses: Int, widenUnits: CGFloat, speedScale: CGFloat)] = [
        (5, 6, 0.75),
        (3, 4, 0.85),
    ]

    static func firstRunAssist(forMisses misses: Int) -> (widen: CGFloat, speed: CGFloat) {
        guard let assist = firstRunAssists
            .last(where: { misses >= $0.misses }) else { return (0, 1) }
        // The widen is a share of the field's width, which is how a course tile
        // is placed, so four units is four hundredths of the field.
        return (assist.widenUnits / 100, assist.speedScale)
    }

    /// The two tiles of the first course that teach the centre hit, told by the
    /// bright stripe down their middle. They fall at 13 units a second, where a
    /// unit is a hundredth of the field's height, so the caption on them can be
    /// read while they come down.
    static let lessonFallUnitsPerSecond: CGFloat = 13

    static func lessonFallSpeed(fieldHeight: CGFloat) -> CGFloat {
        max(0, fieldHeight) * lessonFallUnitsPerSecond / 100
    }

    /// The lesson is taught on one tile and repeated on the next, and the second
    /// is the last time it is ever said.
    static let lessonTiles = 2

    /// What the stripe fades to once the lesson has been taught: the middle of a
    /// tile is a hint from then on, not a lesson.
    static let taughtStripeAlpha: CGFloat = 0.15
    static let lessonStripeAlpha: CGFloat = 0.85

    /// How long the captions stay up after a lesson tile is caught.
    static let lessonCaptionSeconds: CGFloat = 1.6

    // MARK: Field

    /// The widest the field is drawn. On an iPhone Duo's inner display, or an
    /// iPad, four lanes across the whole screen would each be as wide as a
    /// small phone, so the game keeps a phone-shaped column in the middle and
    /// the look fills the screen around it.
    static let maximumFieldWidth: CGFloat = 560

    static func fieldWidth(for width: CGFloat) -> CGFloat {
        min(max(width, 0), maximumFieldWidth)
    }

    /// The field height the pace was tuned on: a standard iPhone's screen.
    /// An iPhone Duo's inner display is half as tall again, and at the same
    /// speed its tiles would take half as long again to reach the orb. The pace
    /// scales with the height instead, so a run keeps the timing the song asks
    /// for on every screen.
    static let referenceFieldHeight: CGFloat = 852

    static func fieldScale(forFieldHeight fieldHeight: CGFloat) -> CGFloat {
        guard fieldHeight > 0 else { return 1 }
        return min(2, max(0.6, fieldHeight / referenceFieldHeight))
    }

    // MARK: Song pacing

    /// A run plays to the pace of the song that is playing, so a fast track is
    /// felt in the fall and a slow one breathes. It is scaled against the
    /// bundled song's 132.5 BPM, so the pace the game has always had stays
    /// where it is. The square root keeps the pacing musical: a track twice as
    /// fast does not make its tiles twice as hard to read.
    static func tempoScale(forBeatsPerMinute beatsPerMinute: Double) -> CGFloat {
        guard beatsPerMinute > 0 else { return 1 }
        return CGFloat((beatsPerMinute / songBeatsPerMinute).squareRoot())
    }

    /// The fall speed for a run at this song's pace.
    static func fallSpeed(forTilesCaught caught: Int, beatsPerMinute: Double) -> CGFloat {
        fallSpeed(forTilesCaught: caught) * tempoScale(forBeatsPerMinute: beatsPerMinute)
    }

    /// The fall speed for a run at this song's pace on a field this tall: the
    /// speed grows with the height, so the tiles cross a taller field in the
    /// time they cross a phone's, and the run stays paced to the song.
    static func fallSpeed(
        forTilesCaught caught: Int,
        beatsPerMinute: Double,
        fieldHeight: CGFloat
    ) -> CGFloat {
        fallSpeed(forTilesCaught: caught, beatsPerMinute: beatsPerMinute)
            * fieldScale(forFieldHeight: fieldHeight)
    }

    /// The gap between tiles at this song's pace: a faster track keeps its
    /// tiles a little further apart in seconds, so a burst of beats is read as a
    /// burst rather than as a wall.
    static func spawnGapMultiplier(forTilesCaught caught: Int, beatsPerMinute: Double) -> CGFloat {
        spawnGapMultiplier(forTilesCaught: caught) / tempoScale(forBeatsPerMinute: beatsPerMinute)
    }

    /// Double tiles (two lanes at once) only start once the build is well in,
    /// so the opening minutes are one tile at a time.
    static let doubleTilesFromCatch = 150

    static func shouldSpawnDoubleTile<R: RandomNumberGenerator>(forTilesCaught caught: Int, using generator: inout R) -> Bool {
        guard caught >= doubleTilesFromCatch else { return false }
        return Double.random(in: 0..<1, using: &generator) < 0.25
    }

    static func differentLane<R: RandomNumberGenerator>(from lane: Int, using generator: inout R) -> Int {
        guard (0..<laneCount).contains(lane) else {
            return Int.random(in: 0..<laneCount, using: &generator)
        }
        var other = Int.random(in: 0..<(laneCount - 1), using: &generator)
        if other >= lane {
            other += 1
        }
        return other
    }

    static func tileHeight(laneWidth: CGFloat, screenHeight: CGFloat) -> CGFloat {
        min(laneWidth * 1.4, screenHeight * 0.15)
    }

    static func nextLane<R: RandomNumberGenerator>(
        previousLane: Int?,
        using generator: inout R
    ) -> Int {
        guard let previousLane, (0..<laneCount).contains(previousLane) else {
            return Int.random(in: 0..<laneCount, using: &generator)
        }

        if Double.random(in: 0..<1, using: &generator) < 0.85 {
            return differentLane(from: previousLane, using: &generator)
        }

        return Int.random(in: 0..<laneCount, using: &generator)
    }

    static func circleIntersectsRectangle(
        center: CGPoint,
        radius: CGFloat,
        rectangle: CGRect
    ) -> Bool {
        let closestX = min(max(center.x, rectangle.minX), rectangle.maxX)
        let closestY = min(max(center.y, rectangle.minY), rectangle.maxY)
        let dx = center.x - closestX
        let dy = center.y - closestY
        return dx * dx + dy * dy <= radius * radius
    }

    static func horizontalSweepIntersectsRectangle(
        fromX: CGFloat,
        toX: CGFloat,
        centerY: CGFloat,
        radius: CGFloat,
        rectangle: CGRect
    ) -> Bool {
        let closestY = min(max(centerY, rectangle.minY), rectangle.maxY)
        let verticalDistance = abs(centerY - closestY)
        guard verticalDistance <= radius else { return false }

        let horizontalReach = sqrt(max(0, radius * radius - verticalDistance * verticalDistance))
        let sweepMinX = min(fromX, toX)
        let sweepMaxX = max(fromX, toX)
        return sweepMaxX >= rectangle.minX - horizontalReach
            && sweepMinX <= rectangle.maxX + horizontalReach
    }

    static func hasMissedTile(tileTop: CGFloat, ballY: CGFloat, ballRadius: CGFloat) -> Bool {
        tileTop > ballY + ballRadius
    }

    static func endReason(for cause: GameEndCause) -> GameEndReason {
        switch cause {
        case .missedTile:
            return .missed
        case .completedCourse:
            return .courseCompleted
        case .endedRun:
            return .runEnded
        }
    }

    static func canRestart(now: TimeInterval, deathTime: TimeInterval?) -> Bool {
        guard let deathTime else { return true }
        return now - deathTime >= restartDelay
    }

    static func frameDelta(previousTime: TimeInterval, currentTime: TimeInterval) -> TimeInterval {
        min(max(currentTime - previousTime, 0), maximumFrameDelta)
    }

    static func bestScoreProgress(score: Int, bestScore: Int) -> CGFloat {
        guard bestScore > 0 else { return 0 }
        return min(1, CGFloat(max(0, score)) / CGFloat(bestScore))
    }

    /// The catch tone climbs C major pentatonic (the music's key) one note per
    /// catch over two octaves, C4 to A5, then starts the climb again, so a
    /// streak of catches plays a rising tune that never turns shrill.
    /// `transposedBy` moves the tune into another key, in semitones (the bundled
    /// song is in A-flat major: -4).
    static func catchFrequency(forCatch catchNumber: Int, transposedBy semitones: Int = 0) -> Double {
        let pentatonic: [Double] = [261.63, 293.66, 329.63, 392.00, 440.00]
        let step = max(catchNumber - 1, 0) % (pentatonic.count * 2)
        let octave = step / pentatonic.count
        let frequency = pentatonic[step % pentatonic.count] * pow(2, Double(octave))
        return semitones == 0 ? frequency : frequency * pow(2, Double(semitones) / 12)
    }

    // MARK: Perfect catches and combo

    /// A catch is Perfect when the orb's centre is within this fraction of the
    /// tile's width from the tile's centre (about 20 pt either side on a phone).
    static let perfectCatchTolerance: CGFloat = 0.22

    static func catchQuality(ballX: CGFloat, tileMidX: CGFloat, tileWidth: CGFloat) -> CatchQuality {
        abs(ballX - tileMidX) <= max(0, tileWidth) * perfectCatchTolerance ? .perfect : .good
    }

    // MARK: Judged on the beat

    /// A catch is in the tile's centre third when the orb's centre is within a
    /// sixth of the tile's width either side of its middle.
    static let centreThirdShare: CGFloat = 1.0 / 6.0

    static func isCentreThird(ballX: CGFloat, tileMidX: CGFloat, tileWidth: CGFloat) -> Bool {
        abs(ballX - tileMidX) <= max(0, tileWidth) * centreThirdShare
    }
    /// A pad is a wide, flat landing place rather than a tall falling block: this
    /// many points tall, scaled with the field, so the ball lands on it rather
    /// than in front of it.
    static let padHeightPoints: CGFloat = 32

    static func padHeight(fieldScale: CGFloat) -> CGFloat {
        max(16, padHeightPoints * max(0.6, fieldScale))
    }

    // MARK: The bounce

    /// The ball bounces once a beat, by itself: the player only steers it across
    /// the field. Its top of bounce is this many ball radii above its landing
    /// line, and it squashes a little as it lands, so the beat is seen even with
    /// the sound off.
    static let bounceRadii: CGFloat = 2.8
    /// A slight squash on landing only. Anything deeper, combined with the
    /// width compensation in the draw, turns the ball into a flat ellipse
    /// instead of a ball.
    static let landSquash: CGFloat = 0.05

    /// Where the ball is in its bounce, from 0 as it lands on the beat to 1 at
    /// the top of the bounce. It is the beat's own fraction, so the bounce is
    /// read from the music's clock and never from a frame.
    static func bouncePhase(position: Double, beatsPerMinute: Double) -> CGFloat {
        let beat = max(0, position) * max(30, beatsPerMinute) / 60
        let fraction = beat - beat.rounded(.down)
        return CGFloat(sin(.pi * fraction))
    }

    /// The ball stretches as it rises and squashes as it lands, by this much, so
    /// the beat is seen even with the sound off.
    static func bounceSquash(at bounce: CGFloat) -> CGFloat {
        let height = max(0, min(1, bounce))
        return 1 + 0.02 * height - landSquash * (1 - height)
    }

    /// A first course's pads are worth this much: a Perfect ten, a Good five, a
    /// miss nothing. A first run's score stays small enough to read at a glance.
    static let perfectNoteScore = 10
    static let goodNoteScore = 5
    static func noteScore(for quality: CatchQuality) -> Int {
        quality == .perfect ? perfectNoteScore : goodNoteScore
    }

    /// How far a pad may be from the note and still be caught: a Good is any
    /// overlap within this window either side of the beat, whatever the speed.
    static let padCatchWindowSeconds: Double = 0.18

    /// A pad is in its centre when the ball is within this share of the pad's
    /// width from its middle.
    static let perfectPadShare: CGFloat = 0.34

    static func padIsCentred(ballX: CGFloat, tileMidX: CGFloat, tileWidth: CGFloat) -> Bool {
        abs(ballX - tileMidX) <= max(0, tileWidth) * perfectPadShare
    }

    /// The grade of a pad catch: on its beat and in the pad's centre a Perfect,
    /// any overlap within the window a Good. It is the same at every speed.
    static func padQuality(gap: Double, centred: Bool) -> CatchQuality {
        centred && abs(gap) <= perfectWindowSeconds ? .perfect : .good
    }


    /// A miss breaks the combo rather than the run while the first course is
    /// played, so a new player is never thrown out in their opening seconds.
    static let firstCourseNoFail = true

    /// The perfect catches in a row, and the best run of them, that a first
    /// course's end panel reports.
    static func courseLine(hits: Int, total: Int, perfects: Int, bestCombo: Int) -> String {
        "\(hits) / \(total) pads · \(perfects) perfect · combo \(bestCombo)"
    }

    /// A pad is caught on its beat. A catch within this many seconds of the
    /// note, in the pad's centre, is a Perfect...
    static let perfectWindowSeconds: Double = 0.10
    /// ...and a catch within this window of the note, anywhere on the tile, is a
    /// Good. The windows are fixed: falling faster never tightens them.
    static let goodWindowSeconds: Double = 0.18

    /// The orb is over a tile when its centre is within half the tile's width
    /// plus the orb's own reach of the tile's middle.
    static func ballIsOverTile(
        ballX: CGFloat,
        ballRadius: CGFloat,
        tileMidX: CGFloat,
        tileWidth: CGFloat
    ) -> Bool {
        abs(ballX - tileMidX) <= max(0, tileWidth) / 2 + max(0, ballRadius)
    }

    /// The grade of a catch `gap` seconds from its note (negative is early).
    static func beatQuality(gap: Double, centred: Bool) -> CatchQuality {
        centred && abs(gap) <= perfectWindowSeconds ? .perfect : .good
    }

    /// A chart tile is missed once its beat has passed the Good window without
    /// the orb catching it: the note's moment is over, so the tile is a miss even
    /// while it is still on the field. Tiles with no note are judged by the
    /// existing rule, that they have fallen past the orb.
    static func missedBeat(noteTime: Double?, chartPosition: Double) -> Bool {
        guard let noteTime else { return false }
        return chartPosition - noteTime > goodWindowSeconds
    }

    /// Perfect catches in a row raise the multiplier: x2 from the 3rd, x3 from the 6th.
    static let comboThresholds: [(streak: Int, multiplier: Int)] = [(6, 3), (3, 2)]

    static func multiplier(forPerfectStreak streak: Int) -> Int {
        comboThresholds.first { streak >= $0.streak }?.multiplier ?? 1
    }

    /// Every tile caught is worth five; a Perfect doubles it to ten. The
    /// combo multiplier is a streak honour, not a points multiplier, so a
    /// score stays small and readable in every mode, not just the first
    /// course: no run pays out in the thousands for ordinary play.
    static let pointsPerTile = 5

    static func points(for quality: CatchQuality, multiplier: Int) -> Int {
        noteScore(for: quality)
    }

    /// Best scores saved under the old 60-per-tile scoring are not carried
    /// into the sane scale; the best key is versioned instead (see
    /// GameSession.bestKey), so a legacy best simply starts again at zero.
    static func migratedBestScore(legacyBest: Int) -> Int {
        max(0, legacyBest)
    }

    // MARK: Streak rewards

    /// Every five Perfects in a row is a milestone: a bonus and a callout, so a
    /// long streak keeps paying instead of flattening out at x3.
    static let streakMilestone = 5

    static func isStreakMilestone(_ streak: Int) -> Bool {
        streak > 0 && streak.isMultiple(of: streakMilestone)
    }

    /// A milestone pays five tiles' worth: a flat 25, whatever the streak
    /// multiplier says, so bonuses cannot inflate a score into thousands.
    static func streakBonus(forMultiplier multiplier: Int) -> Int {
        pointsPerTile * streakMilestone
    }

    // MARK: Save-me shield

    /// The very first run a player ever plays arms a save at this streak, so the
    /// mechanic is taught once before it is ever a surprise.
    static let firstRunShieldStreak = 6

    /// After that only some runs carry a save at all. A save in every run would
    /// make missing a tile free, which is the one thing it must never be.
    static let shieldRunChance = 0.4

    /// When a run does carry one it arms somewhere in this range, so even the
    /// runs that do have a save never give it at a predictable moment.
    static let shieldStreakRange = 6...14

    /// A great run is never cut down without a chance to be saved: this many
    /// Perfects in a row arms one even when the draw said no. Long enough that
    /// most runs never reach it.
    static let deepRunShieldStreak = 18

    /// Where this run's save comes from, drawn once as the run starts so the
    /// moment cannot shift under the player. `nil` means this run carries none.
    static func shieldPlan(firstRun: Bool, using rng: inout some RandomNumberGenerator) -> Int? {
        if firstRun { return firstRunShieldStreak }
        guard Double.random(in: 0..<1, using: &rng) < shieldRunChance else { return nil }
        return Int.random(in: shieldStreakRange, using: &rng)
    }

    /// One save a run at most: earning it again after it breaks would make
    /// missing free.
    static func earnsShield(atPerfectStreak streak: Int, plannedStreak: Int?, alreadyEarned: Bool) -> Bool {
        guard !alreadyEarned, streak > 0 else { return false }
        if streak >= deepRunShieldStreak { return true }
        guard let plannedStreak else { return false }
        return streak >= plannedStreak
    }

    // MARK: Game-over framing

    /// What the player was close to, so the next run has a target: the points
    /// between them and their best. Nothing else — a run that just ended is a
    /// score to chase, not a reminder of how much is still locked away.
    static func nearMissHint(score: Int, bestScore: Int) -> String? {
        guard bestScore > 0, score < bestScore else { return nil }
        return "\((bestScore - score).formatted()) SHORT OF YOUR BEST"
    }

    // MARK: Sound pacing

    /// Tiles can be caught ten times a second at top speed. Element sounds and
    /// the Perfect chime are spaced out so fast streaks stay musical, not noisy;
    /// the pitched catch tone still plays on every catch.
    static let minimumElementSoundGap: TimeInterval = 0.15
    static let minimumCatchToneGap: TimeInterval = 0.11
    static let minimumPerfectChimeGap: TimeInterval = 0.25

    static func shouldPlay(now: TimeInterval, lastPlayed: TimeInterval?, minimumGap: TimeInterval) -> Bool {
        guard let lastPlayed else { return true }
        return now - lastPlayed >= minimumGap
    }

    // MARK: Adaptive music

    static let drumsEntryCatches = 10
    static let bassEntryCatches = 25
    static let fullMelodyCatches = 50
    /// When the music is a song split into instrumental and vocals, the singing
    /// is there from the first tile. A song plays open from its start; only the
    /// layered loop opens up as the run builds.
    static let vocalsEntryCatches = 0
    /// The bundled song ("Light It Up"): 132.5 BPM, A-flat major (4 semitones below C).
    static let songBeatsPerMinute: Double = 132.5
    static let songKeySemitonesFromC = -4
    static let closedMelodyCutoff: Float = 900
    static let openMelodyCutoff: Float = 20_000
    static let maximumMusicTempoRate: Float = 1.08

    /// What the layered loop should sound like after this many catches: the
    /// melody plays from the start behind a low-pass filter that opens fully at
    /// 50, drums join at 10 and bass at 25. A bundled song is a finished mix and
    /// plays open from its first tile. The tempo rises with the fall speed, up
    /// to 8% faster. It follows tiles caught rather than the score, so Perfect
    /// bonuses do not rush the build-up.
    static func musicMix(forTilesCaught caught: Int) -> MusicMix {
        let caught = max(0, caught)
        let progress = min(1, Float(caught) / Float(fullMelodyCatches))
        let cutoff = caught >= fullMelodyCatches
            ? openMelodyCutoff
            : closedMelodyCutoff * pow(openMelodyCutoff / closedMelodyCutoff, progress * 0.8)
        let baseSpeed = fallSpeed(forTilesCaught: 0)
        let speedProgress = Float((fallSpeed(forTilesCaught: caught) - baseSpeed) / (maximumFallSpeed - baseSpeed))
        return MusicMix(
            drums: caught >= drumsEntryCatches ? 1 : 0,
            bass: caught >= bassEntryCatches ? 1 : 0,
            melody: 1,
            vocals: caught >= vocalsEntryCatches ? 1 : 0,
            melodyCutoff: cutoff,
            tempoRate: 1 + (maximumMusicTempoRate - 1) * min(1, max(0, speedProgress))
        )
    }
}

enum CatchQuality: Equatable {
    case good
    case perfect
}

/// Target levels for the three music layers (0 silent, 1 full), the melody's
/// low-pass cutoff in Hz, and the playback tempo (1 = original 128 BPM).
struct MusicMix: Equatable {
    var drums: Float
    var bass: Float
    var melody: Float
    /// Only used by a song split into instrumental + vocals.
    var vocals: Float
    var melodyCutoff: Float
    var tempoRate: Float
}

/// Bundled soundtrack entries. Complete song entries are shuffled between runs;
/// the layered loop is retained as a fallback when no complete song is bundled.
/// - `songStems`: `music_song_instrumental` + `music_song_vocals` (e.g. a Suno
///   two-stem export). Both stems play from the start; the vocals join at
///   `vocalsEntryCatches`.
/// - `song`: one full-mix file, `music_song`. It plays open from the start.
/// - `afrobeat`: one continuous excerpt of the supplied song in `music_afrobeat`,
///   beginning at 0:34 and running to the recording's end.
/// - `uploadedTrack`: one full-mix song in `music_uploaded_track`; its measured
///   tempo is about 92 BPM and its tonal center is F minor.
/// - `uploadedTrackTwo`: one full-mix song in `music_uploaded_track_2`; about
///   144 BPM in F major, with a dedicated load cap to preserve its full length.
/// - `uploadedTrackThree`: one full-mix song in `music_uploaded_track_3`; about
///   129 BPM in G minor, with the same long-track cap to preserve its full length.
/// - `uploadedTrackFour`: one full-mix song in `music_uploaded_track_4`; about
///   96 BPM in A major, with the long-track cap to preserve its full length.
/// - `uploadedTrackFive`: one full-mix song in `music_uploaded_track_5`; about
///   117 BPM in E major, with an extended cap to preserve its full length.
/// - `uploadedTrackSix`: one full-mix song in `music_uploaded_track_6`; about
///   112 BPM in E-flat major, preserved by the extended long-track cap.
/// - `layeredLoop`: the original 30 s loop split into melody, drums and bass.
/// Each file may be .m4a, .mp3 or .wav. Add future songs here with their asset,
/// tempo and key so the run-start shuffle can include them automatically.
enum MusicArrangement: CaseIterable, Equatable, Hashable {
    /// "Bounce with Me": the intro song, hand-charted (112 BPM, C major).
    /// It plays whole, never cut into loop parts, so its chart stays in sync.
    case bounceWithMe
    case songStems
    case song
    case afrobeat
    case uploadedTrack
    case uploadedTrackTwo
    case uploadedTrackThree
    case uploadedTrackFour
    case uploadedTrackFive
    case uploadedTrackSix
    case layeredLoop

    var resourceNames: [String] {
        switch self {
        case .bounceWithMe: ["music_bounce_with_me"]
        case .songStems: ["music_song_instrumental", "music_song_vocals"]
        case .song: ["music_song"]
        case .afrobeat: ["music_afrobeat"]
        case .uploadedTrack: ["music_uploaded_track"]
        case .uploadedTrackTwo: ["music_uploaded_track_2"]
        case .uploadedTrackThree: ["music_uploaded_track_3"]
        case .uploadedTrackFour: ["music_uploaded_track_4"]
        case .uploadedTrackFive: ["music_uploaded_track_5"]
        case .uploadedTrackSix: ["music_uploaded_track_6"]
        case .layeredLoop: ["music_melody", "music_drums", "music_bass"]
        }
    }

    var isStandaloneSong: Bool { self != .layeredLoop }

    /// Stable name for this arrangement, used by music recommendations.
    var identifier: String {
        switch self {
        case .bounceWithMe: return "bounce_with_me"
        case .songStems: return "song_stems"
        case .song: return "song"
        case .afrobeat: return "afrobeat"
        case .uploadedTrack: return "uploaded_track"
        case .uploadedTrackTwo: return "uploaded_track_2"
        case .uploadedTrackThree: return "uploaded_track_3"
        case .uploadedTrackFour: return "uploaded_track_4"
        case .uploadedTrackFive: return "uploaded_track_5"
        case .uploadedTrackSix: return "uploaded_track_6"
        case .layeredLoop: return "layered_loop"
        }
    }

    static func withIdentifier(_ identifier: String) -> MusicArrangement? {
        allCases.first { $0.identifier == identifier }
    }

    /// Tempo of the music, for effects that pulse on the beat.
    var beatsPerMinute: Double {
        switch self {
        case .bounceWithMe: 112
        case .songStems, .song: GameRules.songBeatsPerMinute
        case .afrobeat: 112.5
        case .uploadedTrack: 92.3
        case .uploadedTrackTwo: 143.6
        case .uploadedTrackThree: 129.2
        case .uploadedTrackFour: 95.7
        case .uploadedTrackFive: 117.45
        case .uploadedTrackSix: 112.35
        case .layeredLoop: 128
        }
    }

    /// How far to move the Perfect catch tune so it sits in the music's key.
    var catchToneSemitones: Int {
        switch self {
        case .bounceWithMe: 0
        case .songStems, .song: GameRules.songKeySemitonesFromC
        case .afrobeat: 5
        // F minor's notes fit the game's C-major pentatonic chime shifted to Eb.
        case .uploadedTrack: 3
        case .uploadedTrackTwo: 5
        // Bb-major pentatonic (down two semitones) sits within G natural minor.
        case .uploadedTrackThree: -2
        // The C-major pentatonic shifted down three semitones is A major pentatonic.
        case .uploadedTrackFour: -3
        // Four semitones up gives E-major pentatonic, relative major of C-sharp minor.
        case .uploadedTrackFive: 4
        // Three semitones up gives E-flat-major pentatonic, relative major of G minor.
        case .uploadedTrackSix: 3
        case .layeredLoop: 0
        }
    }

    /// The kind of music this is, so the music a player listens to elsewhere
    /// can tilt which of the game's songs plays next. It never names the
    /// player's own track: only this track's own kind is ever compared.
    var genre: String {
        switch self {
        case .bounceWithMe, .songStems, .song: "Pop"
        case .afrobeat: "Afrobeat"
        case .layeredLoop: "Game"
        default: "Uploaded"
        }
    }

    /// Complete songs that can actually play, or the layered loop as a fallback.
    static func playable(available: Set<String>) -> [MusicArrangement] {
        let complete = allCases.filter { arrangement in
            arrangement.resourceNames.allSatisfy(available.contains)
        }
        let songs = complete.filter(\.isStandaloneSong)
        return songs.isEmpty ? complete : songs
    }

    /// Pick a random playable entry without repeating the immediately previous one.
    static func next(after previous: MusicArrangement?, among available: [MusicArrangement]) -> MusicArrangement? {
        guard !available.isEmpty else { return nil }
        let alternatives = available.filter { $0 != previous }
        return (alternatives.isEmpty ? available : alternatives).randomElement()
    }

    /// The first complete arrangement, retained for older callers and tests.
    static func preferred(available: Set<String>) -> MusicArrangement? {
        playable(available: available).first
    }

    /// Every file name the app was built with. Anything else in the music
    /// bucket was sent off the songs page after this build was made.
    static let knownResourceNames: Set<String> = Set(allCases.flatMap(\.resourceNames))
}

/// One track the game can play: a bundled arrangement, or a song sent off the
/// songs page under a name this build never knew.
///
/// A sent song behaves like any other complete song once it is on the device:
/// it plays as a whole and loops. Its tempo and key were never measured, so the
/// run keeps the bundled song's pace and the catch tune stays in its key, and
/// the shuffle treats it as one more song rather than repeating it after itself.
struct Soundtrack: Hashable {
    /// The bundled arrangement, or nil for a song sent later.
    let arrangement: MusicArrangement?
    /// The song's resource name (`music_my_song`), or nil for a bundled one.
    let uploadedName: String?

    static func bundled(_ arrangement: MusicArrangement) -> Soundtrack {
        Soundtrack(arrangement: arrangement, uploadedName: nil)
    }

    static func uploaded(_ name: String) -> Soundtrack {
        Soundtrack(arrangement: nil, uploadedName: name)
    }

    private init(arrangement: MusicArrangement?, uploadedName: String?) {
        self.arrangement = arrangement
        self.uploadedName = uploadedName
    }

    /// True for a song that arrived from the songs page, not from the build.
    var isUploaded: Bool { arrangement == nil }

    var resourceNames: [String] {
        if let arrangement { return arrangement.resourceNames }
        return uploadedName.map { [$0] } ?? []
    }

    /// Stable name, used by the shuffle and by music recommendations.
    var identifier: String { arrangement?.identifier ?? uploadedName ?? "" }

    /// Tempo of the music, for effects that pulse on the beat.
    var beatsPerMinute: Double { arrangement?.beatsPerMinute ?? GameRules.songBeatsPerMinute }

    /// How far to move the Perfect catch tune so it sits in the music's key.
    var catchToneSemitones: Int { arrangement?.catchToneSemitones ?? GameRules.songKeySemitonesFromC }

    /// A complete song, as opposed to layers that build up as the run goes.
    var isStandaloneSong: Bool { arrangement?.isStandaloneSong ?? true }

    /// The kind of music this is, for a taste a player brought with them.
    var genre: String { arrangement?.genre ?? "Uploaded" }
}

/// What one catch earned.
struct CatchAward: Equatable {
    let quality: CatchQuality
    let points: Int
    let multiplier: Int
    let multiplierIncreased: Bool
    let comboBroken: Bool
}

/// Tracks Perfect catches in a row. A good (off-centre) catch breaks the combo
/// and drops the multiplier back to x1; missing a tile ends the run anyway.
struct ComboTracker: Equatable {
    private(set) var perfectStreak = 0

    var multiplier: Int { GameRules.multiplier(forPerfectStreak: perfectStreak) }

    mutating func register(_ quality: CatchQuality) -> CatchAward {
        let previousMultiplier = multiplier
        switch quality {
        case .perfect:
            perfectStreak += 1
        case .good:
            perfectStreak = 0
        }
        let current = multiplier
        return CatchAward(
            quality: quality,
            points: GameRules.points(for: quality, multiplier: current),
            multiplier: current,
            multiplierIncreased: current > previousMultiplier,
            comboBroken: quality == .good && previousMultiplier > 1
        )
    }

    mutating func reset() {
        perfectStreak = 0
    }
}

// MARK: Haptics

extension GameRules {
    /// One buzz per catch, the most exciting thing that happened winning:
    /// a new look beats a level-up, which beats a Perfect, which beats a plain hit.
    static func catchHaptic(quality: CatchQuality, levelUp: Bool, themeChanged: Bool) -> HapticEvent {
        if themeChanged { return .themeChange }
        if levelUp { return .levelUp }
        return quality == .perfect ? .hitPerfect : .hitLight
    }
}

// MARK: Layout

extension GameRules {
    /// The orb sits this far down the play field.
    static let ballHeightFraction: CGFloat = 0.78
    /// Clear space between the bottom of the orb and the top of "Hold to start",
    /// so the prompt never looks squashed against the orb or its glow.
    static let startPromptGap: CGFloat = 30

    static func ballY(fieldHeight: CGFloat) -> CGFloat {
        fieldHeight * ballHeightFraction
    }

    static func ballRadius(fieldWidth: CGFloat) -> CGFloat {
        min((fieldWidth / CGFloat(laneCount)) * 0.28, 34)
    }

    /// Where the orb's centre is allowed to sit across the field: a share of the
    /// field's width, which keeps it clear of both edges whatever its size. This
    /// is the drag's own limit, and the radius is clamped to it as well, so a
    /// narrow field never produces a range that runs backwards.
    static func clampedBallX(_ x: CGFloat, fieldWidth: CGFloat, radius: CGFloat) -> CGFloat {
        let low = max(radius, fieldWidth * ballClampLow)
        let high = min(fieldWidth - radius, fieldWidth * ballClampHigh)
        guard high >= low else { return fieldWidth / 2 }
        return min(max(x, low), high)
    }

    /// The orb's target for a thumb at `x` that started at `startX` while the
    /// orb was at `startBallX`. The orb moves by the thumb's own movement times
    /// the drag gain, so the hand never has to travel the whole field.
    static func dragTarget(
        startBallX: CGFloat,
        startX: CGFloat,
        thumbX: CGFloat,
        fieldWidth: CGFloat,
        radius: CGFloat
    ) -> CGFloat {
        let moved = startBallX + (thumbX - startX) * dragGain
        return clampedBallX(moved, fieldWidth: fieldWidth, radius: radius)
    }

    /// True when a touch at this height is on the field rather than on the score
    /// and the corner buttons above it.
    static func isOnField(y: CGFloat, fieldHeight: CGFloat) -> Bool {
        guard fieldHeight > 0 else { return true }
        return y >= fieldHeight * ignoredTopShare
    }

    /// How much of full speed the tiles fall at, `ramp` seconds into a run that
    /// has just been resumed: 0 is standing still, 1 is the run's own pace.
    static func resumeRamp(fraction: Double) -> CGFloat {
        guard fraction > 0 else { return 0 }
        guard fraction < 1 else { return 1 }
        return CGFloat(fraction)
    }

    /// Centre y of the "Hold to start" prompt: below the orb with `startPromptGap`
    /// of space, but never pushed off the bottom of the field.
    static func startPromptCenterY(fieldSize: CGSize, promptHeight: CGFloat) -> CGFloat {
        let orbBottom = ballY(fieldHeight: fieldSize.height) + ballRadius(fieldWidth: fieldSize.width)
        let below = orbBottom + startPromptGap + promptHeight / 2
        return min(below, fieldSize.height - promptHeight / 2 - 6)
    }

    /// A run sets a new best once it scores more than the best it started with.
    static func isNewBest(score: Int, previousBest: Int) -> Bool {
        score > 0 && score > previousBest
    }
}

struct SeedableRandomNumberGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return value ^ (value >> 31)
    }
}
