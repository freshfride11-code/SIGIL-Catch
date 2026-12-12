import AVFoundation
import SwiftUI
import UIKit
import UserNotifications

private enum SigilElement: Int, CaseIterable {
    case fire
    case water
    case leaf
    case lightning

    var color: UIColor {
        switch self {
        case .fire: UIColor(red: 1, green: 0.60, blue: 0.36, alpha: 1)
        case .water: UIColor(red: 0.42, green: 0.75, blue: 1, alpha: 1)
        case .leaf: UIColor(red: 0.52, green: 0.90, blue: 0.60, alpha: 1)
        case .lightning: UIColor(red: 1, green: 0.89, blue: 0.45, alpha: 1)
        }
    }

    var darkerColor: UIColor {
        switch self {
        case .fire: UIColor(red: 0.91, green: 0.31, blue: 0.11, alpha: 1)
        case .water: UIColor(red: 0.18, green: 0.47, blue: 0.84, alpha: 1)
        case .leaf: UIColor(red: 0.18, green: 0.64, blue: 0.32, alpha: 1)
        case .lightning: UIColor(red: 0.88, green: 0.66, blue: 0.02, alpha: 1)
        }
    }

    var catchEffect: GameAudio.Effect {
        switch self {
        case .fire: .fire
        case .water: .water
        case .leaf: .leaf
        case .lightning: .lightning
        }
    }
}

private struct FallingTile {
    let id: UInt64
    let lane: Int
    let element: SigilElement
    /// The look this tile was dropped in; a theme change rolls down the screen
    /// as new tiles arrive instead of repainting tiles mid-fall.
    let theme: Int
    var top: CGFloat
    /// Where the tile sits across the field, when it is placed by its own centre
    /// rather than by a lane: a chart's tile, or one of the scripted course's.
    var place: TilePlacement?
    /// The music-clock time of the note the tile is caught on, when the tile is
    /// the song's chart: it is put that far from the orb on every frame, so it
    /// reaches the orb exactly on its note rather than when the frames happen to
    /// get it there.
    var noteTime: Double?
    /// The note the tile plays, in semitones above the song's key, when it is the
    /// song's chart: a smash is heard as the tune carrying on rather than as a
    /// hit of its own.
    var semitone: Int?
}

/// Where a tile sits across the field, and the marks it carries, as it falls.
private struct TilePlacement {
    /// Its centre and width, as shares of the field's width.
    let center: CGFloat
    let width: CGFloat
    /// How far it sways either side of its centre, as a share of the field.
    let drift: CGFloat
    let hasCentreStripe: Bool
    let isGold: Bool
    /// Seconds this tile has been falling, which drives its sway.
    var age: CGFloat

    init(
        center: CGFloat,
        width: CGFloat,
        drift: CGFloat = 0,
        hasCentreStripe: Bool = false,
        isGold: Bool = false,
        age: CGFloat = 0
    ) {
        self.center = center
        self.width = width
        self.drift = drift
        self.hasCentreStripe = hasCentreStripe
        self.isGold = isGold
        self.age = age
    }

    init(_ tile: GameRules.CourseTile, age: CGFloat = 0) {
        self.init(
            center: tile.center,
            width: tile.width,
            drift: tile.drift,
            hasCentreStripe: tile.hasCentreStripe,
            isGold: tile.isGold,
            age: age
        )
    }
}

private struct CatchParticle {
    var x: CGFloat
    var y: CGFloat
    var velocityX: CGFloat
    var velocityY: CGFloat
    var age: CGFloat
    let lifetime: CGFloat
    let color: UIColor
}

/// A tile answering the hit: it cracks from the point the ball struck it,
/// flashes, and breaks apart where it was, so the contact is seen at the
/// spot it happened and the tile plainly does not survive it.
private struct CatchFlash {
    let rect: CGRect
    let impact: CGPoint
    let color: UIColor
    var age: CGFloat
    let quality: CatchQuality
}

/// One solid piece of a shattered pad, flying out of the break and falling
/// under gravity. Drawn as a rotated slab chunk, never a soft spark: the
/// player has to see the tile itself come apart.
private struct TileFragment {
    var x: CGFloat
    var y: CGFloat
    var velocityX: CGFloat
    var velocityY: CGFloat
    var angle: CGFloat
    let spin: CGFloat
    let width: CGFloat
    let height: CGFloat
    var age: CGFloat
    let lifetime: CGFloat
    let color: UIColor
}

/// The ring a Perfect throws off the orb, growing out of the catch point.
private struct PerfectRing {
    let x: CGFloat
    let y: CGFloat
    var age: CGFloat
}

/// The lane a Perfect landed in, washing in the look's own accent for a moment,
/// so the chain is read on the field as well as on the tile that was struck.
private struct LaneFlash {
    let lane: Int
    var age: CGFloat
    let color: UIColor
}

/// "PERFECT" / "x2" text that pops up where a tile was caught.
private struct FloatingLabel {
    let text: String
    let x: CGFloat
    var y: CGFloat
    var age: CGFloat
    let lifetime: CGFloat
    let color: UIColor
    let size: CGFloat
    /// Tilt in radians, for a hand-stuck sticker look.
    var tilt: CGFloat = 0
}

private struct BallTrailPoint {
    let x: CGFloat
    var age: CGFloat
}

@MainActor
final class GameSession: ObservableObject {
    @Published private(set) var score = 0
    @Published private(set) var bestScore: Int
    @Published private(set) var phase: GamePhase = .ready
    @Published private(set) var endReason: GameEndReason?
    @Published private(set) var scorePulse = 0
    /// The best run of perfects this run's pads have made, which the course's
    /// end panel reports with the hits and perfects.
    @Published private(set) var bestCombo = 0
    /// Where the ball is in its bounce, from 0 as it lands on the beat to 1 at
    /// the top. It is read from the music's clock, so the ball bounces to the
    /// song and never to a frame.
    /// Not @Published on purpose: it changes every frame, and publishing it
/// re-rendered the whole SwiftUI HUD every frame — the lag. Only the
/// canvas reads it, in draw.
    private(set) var bounce: CGFloat = 0
    /// True during the count-in before the first pad: the ball is bouncing on the
    /// music and the field says to drag, so the first pad is never a surprise.
    @Published private(set) var isCountingIn = false
    @Published private(set) var soundEnabled: Bool
    @Published private(set) var hapticsEnabled: Bool
    @Published private(set) var musicEnabled: Bool
    @Published private(set) var screenShakeEnabled: Bool
    @Published private(set) var multiplier = 1
    @Published private(set) var perfectStreak = 0
    /// Counts Perfects, so the Perfect counter in the HUD pops on each one.
    @Published private(set) var streakPulse = 0
    /// A save earned by a long Perfect streak: the next missed tile breaks it
    /// instead of ending the run.
    @Published private(set) var shieldArmed = false
    /// True once this run beats the best score it started with.
    @Published private(set) var isNewBest = false
    /// Set when a finished run has earned the App Store rating prompt.
    @Published private(set) var reviewPromptPending = false
    /// Index into `GameThemes.all`: the tile texture and background on screen.
    /// Advances after each ten cumulative Perfect catches and resets on a new run.
    @Published private(set) var themeIndex = 0
    /// Theme changes seen this run.
    private(set) var themeChanges = 0
    /// The look each milestone slot shows in this run; slot 0 is always the opening look.
    private(set) var lookOrder = GameThemes.lookOrder(seed: 0)
    /// The milestone slot the run is in (an index into `lookOrder`).
    private var themeSlot = 0
    /// Personalized music: on by default. Off means random tracks and nothing stored.
    @Published private(set) var personalizedMusic: Bool
    /// True once the soundtrack is decoded. A run does not start before
    /// then: it would begin to silence and join the music half a beat late.
    @Published private(set) var audioReady = false

    /// True when the soundtrack and the opening look's art are decoded. The
    /// opening screen waits for this and no more, so the game opens quickly
    /// while the other looks finish painting behind it.
    var launchReady: Bool { audioReady && themeArt.openingReady }
    private let recommender: any MusicRecommendationProviding
    /// The best score when this run started.
    private var bestAtRunStart = 0
    /// Tiles caught this run. Difficulty and the catch tune follow this, not the
    /// score, so Perfect bonuses do not speed the tiles up.
    private(set) var tilesCaught = 0
    private(set) var perfectCatches = 0
    /// "SPEED UP" cues shown this run, one as each faster stage starts ramping in.
    private(set) var speedUpCues = 0
    /// Streak milestones (every five Perfects) passed this run.
    private(set) var streakMilestones = 0
    /// Runs finished, which paces the App Store rating prompt.
    private(set) var runsPlayed: Int
    /// Shields earned this run; a second one would make missing free.
    private var shieldsEarned = 0
    /// The Perfect streak this run's save is drawn to arrive at, decided once
    /// when the run starts. `nil` means this run carries no save of its own.
    private var shieldPlanStreak: Int?

    /// True while this run is the scripted first course: the same tiles, in the
    /// same order, at a steady pace, the one time a new player meets the game.
    private(set) var isFirstCourseRun = false
    /// True when the first run that just ended was short of its hits: the panel
    /// offers one large Try again, and Part Two stays hidden.
    @Published private(set) var isFirstRunRetry = false
    /// How many first runs have been left short of their hits, which the quiet
    /// assist follows. Saved on the device.
    private(set) var firstRunMisses: Int
    /// True once a first run has reached its hits, which parts the game in two
    /// and opens Part Two. It is never taken away again.
    @Published private(set) var isPartTwoUnlocked: Bool
    /// The scripted first course has not been finished on this device yet, so
    /// the next run is the course.
    var isFirstCoursePending: Bool { playsFirstCourse && !hasCompletedFirstCourse }
    /// Whether a new player's first run is the scripted course. The app turns
    /// this on at launch for a player who has never finished the course, so the
    /// lesson is the game's opening while other callers keep the runs they had.
    @Published var playsFirstCourse = false

    /// Decides whether the next run is the scripted first course: a player who
    /// has never finished it, and who either has not played yet or has already
    /// started the course. A player with runs behind them keeps the game they
    /// have, so the lesson is only ever a new player's opening.
    func prepareFirstCourse() {
        guard !hasCompletedFirstCourse else {
            playsFirstCourse = false
            return
        }
        playsFirstCourse = runsPlayed == 0 || defaults.bool(forKey: Self.firstCourseStartedKey)
    }
    /// True once the scripted first course has been finished on this device.
    private var hasCompletedFirstCourse = false

    /// True once the two lesson tiles have taught the centre hit on this device:
    /// after them nothing more is said about the centre and the stripe fades.
    @Published private(set) var hasLearnedCentre: Bool

    /// Best score under the current scoring. The first course pays 10/5 a
    /// pad, so a best saved under the old 60-per-tile scoring (six figures)
    /// is not comparable and is left behind under its old key.
    private static let bestKey = "sigil-catch-best-v3"
    private static let soundKey = "sigil-catch-sound-enabled"
    private static let hapticsKey = "sigil-catch-haptics-enabled"
    private static let musicKey = "sigil-catch-music-enabled"
    private static let screenShakeKey = "sigil-catch-screen-shake-enabled"
    private static let personalizedMusicKey = "sigil-catch-personalized-music"
    private static let firstCourseKey = "sigil-catch-first-course-completed"
    private static let firstCourseStartedKey = "sigil-catch-first-course-started"
    private static let firstRunMissesKey = "sigil-catch-first-run-misses"
    private static let partTwoUnlockedKey = "sigil-catch-part-two-unlocked"
    private static let learnedCentreKey = "sigil-catch-learned-centre"

    private let audio: GameAudio
    /// The device's own sound and picture delay, set on the sound check screen:
    /// a run is judged on the beat the player hears, so the music's clock is
    /// read against it.
    let calibration = SoundCalibration.shared
    /// The course this run plays, shipped with the game as JSON: its pads are
    /// authored rather than generated from a song at run time, so the beats are
    /// the ones that were written and the music plays at their tempo.
    private let beatmap = Beatmap.firstCourse

    /// A tick for the sound check: the same short tone the game plays to, so the
    /// player taps along to the sound the run is judged by.
    func playCalibrationBeat() {
        guard soundEnabled else { return }
        audio.playTone(frequency: SoundCalibration.metronomeTone, volume: 0.7)
    }
    private var combo = ComboTracker()
    private var floatingLabels: [FloatingLabel] = []
    private var comboGlow: CGFloat = 0
    private var perfectFlashRemaining: CGFloat = 0
    private var lastElementSoundTime: TimeInterval?
    private var lastPerfectChimeTime: TimeInterval?
    private var lastCatchToneTime: TimeInterval?
    private let haptics: HapticPlaying
    private let themeArt = ThemeArt.shared
    private var beam = EdgeBeam()
    private var themeFlashRemaining: CGFloat = 0
    /// Seconds left of a pattern stage's announcement, while the lanes are lit.
    private var patternWarningRemaining: CGFloat = 0
    /// True while a lesson tile is on the field, which falls at the lesson's own
    /// slower pace so the caption on it can be read.
    private var lessonOnField = false
    /// Lesson tiles caught this run, so the second one is the last lesson.
    private var lessonCatches = 0
    private var tiles: [FallingTile] = []
    /// The song's chart for this run, and the next tile of it that has not been
    /// put on the field. A song gives the same chart every time, so a run that
    /// practices the same track practices the same fall.
    private(set) var chart = SongChart.make(from: Beatmap.fallback)
    private var chartIndex = 0
    /// The music's own clock, in seconds into the part this round plays, read
    /// from the music's player on every frame and never counted in frames.
    private var musicClock: Double = 0
    /// The music's clock at the start of the part this round plays, so the chart
    /// counts its beats from the start of its own part.
    private var roundStartClock: Double = 0
    /// The chart's own time: it follows the music's clock while the run is live,
    /// and is held while the field is held, so a breather never costs a note.
    private var chartPosition: Double = 0
    private var chartAnchorClock: Double = 0
    private var chartAnchorPosition: Double = 0
    /// True when the music this run plays has no round hand-over — the layered
    /// loop, or a run played without music — so the chart is played again from
    /// its first note when it ends instead of running out under the run.
    private var chartLoops = false
    private var particles: [CatchParticle] = []
    /// The tiles answering a hit, and the rings Perfects throw off.
    private var catchFlashes: [CatchFlash] = []
    private var fragments: [TileFragment] = []
    private var rings: [PerfectRing] = []
    /// The lanes Perfects washed, and the seconds left of the screen's nudge.
    private var laneFlashes: [LaneFlash] = []
    private var perfectNudgeRemaining: CGFloat = 0
    /// How hard the nudge in progress shakes, fixed as the Perfect landed: it
    /// grows with the streak, so a longer chain is felt harder.
    private var perfectNudgeStrength: CGFloat = 0
    /// The system's Reduce Motion setting: it takes away the shake, the ring and
    /// the confetti, and leaves the flash that says the tile was struck.
    private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }
    private var random = SeedableRandomNumberGenerator(seed: 1)
    private(set) var currentRunSeed: UInt64?
    /// The seed the next run is built from when two people play the same run
    /// over a FaceTime call: the group's seed, so both fields carry the same
    /// tiles. Set by `PlayTogether`, and nil while the game is played alone.
    var sharedRunSeed: UInt64?
    private var nextTileID: UInt64 = 0
    private var previousLane: Int?
    private var distanceToNextSpawn: CGFloat = 0
    private var lastFrameTime: TimeInterval?
    private var lastDeathTime: TimeInterval?
    private var playSize = CGSize.zero
    private(set) var ballX: CGFloat = 0
    private var targetBallX: CGFloat = 0
    /// Where the orb and the thumb were when this drag began, which is what the
    /// relative drag measures the thumb's movement from.
    private var dragStartBallX: CGFloat = 0
    private var dragStartX: CGFloat?
    /// Seconds left of the ramp from standing still back to the run's pace after
    /// a pause, so a resumed run eases in rather than jolting.
    private var resumeRampRemaining: Double = 0
    private var ballTrail: [BallTrailPoint] = []
    private var deathFlashRemaining: CGFloat = 0
    private var deathShakeRemaining: CGFloat = 0
    private var shieldFlashRemaining: CGFloat = 0
    /// The orb is drawn once into an image and reused, instead of rebuilding its
    /// gradient and glow on every frame.
    private var orbSprite: UIImage?
    private var orbSpriteRadius: CGFloat = -1
    /// Callout text sizes already measured, so the label is not measured again
    /// on every frame of its pop.
    private var labelSizes: [String: CGSize] = [:]
    /// The catch count the music mix was last set for.
    private var musicMixCatches = -1
    /// Whether this run's track has been handed to the recommender yet.
    private var notedArrangementForRun = false
    /// Whether this run's milestone has counted for its track yet.
    private var notedMilestoneForRun = false
    /// The one local reminder, replaced by the next finished run.
    private static let reminderID = "ballaster-comeback"
    /// One optional revive a run, offered only from the game-over panel.
    @Published private(set) var revivesUsed = false
    /// Whether this run has been counted in `runsPlayed`; a revived run counts once.
    private var runCounted = false
    /// The milestone the run just passed, while its celebration is on screen.
    @Published private(set) var celebration: ScoreMilestone?
    /// Seconds left of the celebration's breather on the field.
    @Published private(set) var celebrationRemaining: Double = 0
    /// Milestones this run has already celebrated, so one is never shown twice.
    private var celebratedMilestones: Set<ScoreMilestone> = []
    /// How the run stands against the other players, in the game's own scores.
    /// Set from the game's own table when a run takes one, so nothing is read
    /// from Game Center and nothing is sent anywhere.
    private var percentileMarks: [PercentileMark] = []
    /// The mark the run just passed, while its banner is over the field, and
    /// the seconds left of that banner. The run carries on underneath it.
    @Published private(set) var percentileMark: Int?
    @Published private(set) var percentileMarkRemaining: Double = 0
    /// Marks this run has already shown, so one is never shown twice.
    private var shownPercentileMarks: Set<Int> = []
    /// True once this run has shown its mark: a run shows at most one, so a
    /// mark is a moment in a run rather than a running commentary.
    private var percentileShownThisRun = false
    /// The round the song has moved to while the field finishes: nothing new
    /// falls, and the run carries on until the last tile is caught or has
    /// passed the orb, so the field is never wiped in front of the player.
    @Published private(set) var pendingRound: Int?
    /// The round the run's song is on: the song's part plays one round after
    /// another, each one faster.
    @Published private(set) var round = 1
    /// The seconds left of a new round's breather: the run is held, the field
    /// is cleared and the banner says get ready, then the run carries on at the
    /// music's faster pace. The music keeps playing through the breather.
    @Published private(set) var roundBreakRemaining: Double = 0
    /// True when this round's breather counts down 5, 4, 3, 2, 1, 0 under the
    /// round. It is shown every round of a new player's first games, and every
    /// few rounds after that, rather than all the time.
    @Published private(set) var roundCountdown = false
    private var roundShakeRemaining: CGFloat = 0
    /// Interstitials shown this session, so a session is not a wall of ads.
    private(set) var interstitialsShown = 0
    private var lastInterstitialAt: TimeInterval?

    /// A finished run is followed by the one full-screen ad on every second
    /// run, at least three minutes after the one before it, and after a few runs
    /// in all, so a new player is not met with an ad at once. The run just
    /// ended is over, so nothing is paused for it; an ad that stacks on the
    /// revive offer would be two full-screen ads in a row.
    private static let interstitialRunGap = 2
    private static let interstitialSecondsGap: TimeInterval = 180
    private static let maximumInterstitialsPerSession = 4
    private static let minimumRunsBeforeInterstitial = 3

    /// True when the run that just ended may be followed by the interstitial.
    /// Never on a run that sets a record, and never while the rating prompt is
    /// about to open, so only one thing is put in front of the player.
    func shouldShowInterstitial(at now: TimeInterval) -> Bool {
        guard phase == .gameOver, !canRevive, !isNewBest, !reviewPromptPending else {
            return false
        }
        guard runsPlayed >= Self.minimumRunsBeforeInterstitial,
              interstitialsShown < Self.maximumInterstitialsPerSession,
              runsPlayed.isMultiple(of: Self.interstitialRunGap) else { return false }
        if let lastInterstitialAt, now - lastInterstitialAt < Self.interstitialSecondsGap {
            return false
        }
        return true
    }

    /// Records the interstitial the panel showed, which paces the next one.
    func noteInterstitialShown(at now: TimeInterval) {
        interstitialsShown += 1
        lastInterstitialAt = now
    }

    /// Celebrates a score the run just passed. The field is cleared for a
    /// breather, so the run carries on from a clear field rather than through
    /// tiles left behind by the popup, and the clap is played with it.
    private func startCelebrationIfNeeded() {
        guard phase == .running, celebration == nil else { return }
        let passed = ScoreMilestone.allCases.filter {
            score >= $0.rawValue && !celebratedMilestones.contains($0)
        }
        guard let milestone = passed.last else { return }
        for reached in passed { celebratedMilestones.insert(reached) }
        celebration = milestone
        celebrationRemaining = milestone.breatherSeconds
        if milestone.holdsTheRun {
            tiles.removeAll(keepingCapacity: true)
            distanceToNextSpawn = 0
        }
        if soundEnabled {
            // A fanfare of two chimes, so a score worth celebrating has a
            // sound of its own rather than one catch's chime.
            audio.play(.comboUp, volume: 0.9)
            audio.play(.perfect, volume: 0.55)
        }
        if hapticsEnabled {
            haptics.play(.themeChange)
        }
    }

    /// Ends a celebration the player tapped through, so the run comes back at
    /// once with the field already clear.
    func dismissCelebration() {
        guard celebration != nil else { return }
        celebration = nil
        celebrationRemaining = 0
        distanceToNextSpawn = 0
        lastFrameTime = ProcessInfo.processInfo.systemUptime
    }

    /// Puts yesterday's card up, the first time the game is opened on a day: the
    /// runs of the day before added up. Nothing is put up when yesterday had no
    /// run, and it is not asked for again once it has been shown today, so the
    /// card is a moment when the game opens rather than one before every run.
    func showYesterdayCardIfNeeded() {
        guard yesterday == nil, launchReady, phase == .ready else { return }
        guard let day = daily.card() else { return }
        daily.save(in: defaults)
        yesterday = day
    }

    /// Puts yesterday's card away, so the start screen is the game again and the
    /// run is one tap from here.
    func dismissYesterdayCard() {
        guard yesterday != nil else { return }
        yesterday = nil
    }

    /// The marks a run can show: the game's own table in every other game, so
    /// a run has one moment rather than a constant reading. The first run a new
    /// player plays always has it.
    private static let percentileRunGap = 2

    /// A mark the run just passed: "better than 35% of players". It is a banner
    /// over the field for a moment with a trophy, and the run carries on under
    /// it — nothing is held, cleared or stopped. Each mark shows once a run.
    private func showPercentileMarkIfNeeded() {
        // The scripted first run is a lesson, not a score to compare: it stays
        // clear of a banner until the player is in the game proper.
        guard phase == .running, !isFirstCourseRun, percentileMark == nil, !percentileShownThisRun,
              !percentileMarks.isEmpty else { return }
        let passed = ScorePercentile.passed(
            score: score,
            by: percentileMarks,
            shown: shownPercentileMarks
        )
        // A run that jumps over a mark shows the highest it passed: the ones
        // below it are behind the run now, and are marked as shown with it.
        guard let mark = passed.max(by: { $0.score < $1.score }) else { return }
        for reached in passed { shownPercentileMarks.insert(reached.percent) }
        percentileShownThisRun = true
        percentileMark = mark.percent
        percentileMarkRemaining = 2.4
        if soundEnabled {
            audio.play(.comboUp, volume: 0.6)
        }
        if hapticsEnabled {
            haptics.play(.themeChange)
        }
    }

    /// The song moved to a new round. The tiles finish first, falling as they
    /// normally do: nothing new falls, the run carries on, and the field is
    /// prepared for the next round only once the last tile is caught or has
    /// passed the orb, so no tile is wiped in front of the player.
    ///
    /// The next round is this run's round plus one, never a number the music
    /// hands over: a track that is restarted under a run counts its parts from
    /// one again, and a round that read two twice would be no round at all.
    func beginRound() {
        // The scripted first course is one short lesson with its own pace: the
        // song's rounds do not break into it, so the 18 tiles run through at
        // the pace they were written at.
        guard phase == .running, !isFirstCourseRun,
              roundBreakRemaining == 0, pendingRound == nil else { return }
        let next = round + 1
        guard !tiles.isEmpty else {
            startRoundBreak(next)
            return
        }
        pendingRound = next
        distanceToNextSpawn = 0
    }

    /// The field is clear, so the new round's breather takes over: the run
    /// holds, the countdown sits under the best score, and it carries on at
    /// the music's faster pace when the count ends.
    private func startRoundBreak(_ round: Int) {
        guard phase == .running, roundBreakRemaining == 0 else { return }
        self.round = round
        // A new player sees the countdown every round until the game has been
        // played a few times; after that it is held at times, every third
        // round, so the later rounds are not all a wait.
        roundCountdown = Self.showsCountdown(round: round, runsPlayed: runsPlayed)
        roundBreakRemaining = roundCountdown ? Self.countdownSeconds : Self.shortBreakSeconds
        roundShakeRemaining = Self.roundShakeSeconds
        // The field is already clear: nothing falls for the breather, so no
        // tile can end the run behind the banner the player is reading.
        tiles.removeAll(keepingCapacity: true)
        distanceToNextSpawn = 0
        // The song's part has started again under the banner: the chart begins
        // at its first note once the count ends, so the new round is the same
        // chart as the last one, one step faster.
        chartIndex = 0
        roundStartClock = audio.musicTime() ?? 0
        musicClock = 0
        chartPosition = 0
        chartAnchorClock = 0
        chartAnchorPosition = 0
        if soundEnabled {
            audio.play(.comboUp, volume: 0.7)
        }
        if hapticsEnabled {
            // The field shakes into the new round; the hand feels it too.
            haptics.play(.shake)
        }
    }

    /// The countdown runs 5, 4, 3, 2, 1, 0 over this long, and the shorter
    /// breather that says the round's number without a count lasts this long.
    /// A player's first runs count down every round, and after that every
    /// third round counts rather than all of them.
    static let countdownSeconds: Double = 5.4
    static let roundShakeSeconds: CGFloat = 0.3
    private static let shortBreakSeconds: Double = 1.1
    private static let firstRunsWithCountdown = 3
    private static let countdownEveryRounds = 3

    /// True when the round's breather counts down: a player's first runs count
    /// every round, and after that every third round counts.
    static func showsCountdown(round: Int, runsPlayed: Int) -> Bool {
        runsPlayed < firstRunsWithCountdown || round.isMultiple(of: countdownEveryRounds)
    }

    /// True when the game-over panel may offer a revive: the run is over and
    /// none has been used. Whether an ad is ready never changes this. The
    /// scripted first course is never revived: it is one short lesson.
    var canRevive: Bool {
        phase == .gameOver && !revivesUsed && endReason != .courseCompleted && endReason != .runEnded
    }

    private let defaults: UserDefaults
    /// The days this device's runs add up on, which is what the card the game
    /// opens with is made from. Kept on the device between launches.
    private var daily: DailyPerformance
    /// Yesterday's runs, while its card is over the start screen: it is put up
    /// once a day, and gone as soon as the player taps it away.
    @Published private(set) var yesterday: DailyPerformance.Day?

    init(defaults: UserDefaults = .standard, haptics: HapticPlaying? = nil) {
        self.defaults = defaults
        self.daily = DailyPerformance.stored(in: defaults)
        self.haptics = haptics ?? GameHaptics()
        // The device decides how much music it decodes: an older phone holds
        // fewer songs and fewer parts of each, so it never stutters for them.
        let profile = DeviceProfile.shared
        audio = GameAudio(
            songParts: profile.songParts,
            maximumUploadedSongs: profile.maximumUploadedSongs
        )
        bestScore = defaults.integer(forKey: Self.bestKey)
        soundEnabled = defaults.object(forKey: Self.soundKey) as? Bool ?? true
        hapticsEnabled = defaults.object(forKey: Self.hapticsKey) as? Bool ?? true
        musicEnabled = defaults.object(forKey: Self.musicKey) as? Bool ?? true
        screenShakeEnabled = defaults.object(forKey: Self.screenShakeKey) as? Bool ?? true
        runsPlayed = defaults.integer(forKey: ReviewPrompt.runsKey)
        hasCompletedFirstCourse = defaults.bool(forKey: Self.firstCourseKey)
        firstRunMisses = defaults.integer(forKey: Self.firstRunMissesKey)
        isPartTwoUnlocked = defaults.bool(forKey: Self.partTwoUnlockedKey)
        hasLearnedCentre = defaults.bool(forKey: Self.learnedCentreKey)
        personalizedMusic = defaults.object(forKey: Self.personalizedMusicKey) as? Bool ?? true
        recommender = SupabaseMusicRecommender(
            local: LocalMusicRecommender(defaults: defaults),
            defaults: defaults
        )
        // The audio starts decoding as the app opens. The first run waits for
        // it here rather than starting without a track, and every run after is
        // ready before the player can tap.
        audio.onLoaded = { [weak self] in self?.audioReady = true }
        // The song's parts play one after another: at each hand-over the run
        // shakes, says get ready for the next round and speeds up with it. The
        // run counts its own rounds rather than taking the music's number: the
        // music starts again at one whenever it is restarted under a run, and a
        // round is a round of this run, not of the track's own count.
        audio.onRoundChanged = { [weak self] _ in self?.beginRound() }
        if audio.isLoaded { audioReady = true }
    }

    /// Sound effects are the master audio switch; turning them off also mutes music.
    func toggleSound() {
        soundEnabled.toggle()
        defaults.set(soundEnabled, forKey: Self.soundKey)
        syncMusicPlayback()
    }

    /// The music button turns only the music on or off; effects keep playing.
    func toggleMusic() {
        musicEnabled.toggle()
        defaults.set(musicEnabled, forKey: Self.musicKey)
        syncMusicPlayback()
    }

    var currentMusicMix: MusicMix {
        GameRules.musicMix(forTilesCaught: tilesCaught)
    }

    private var musicAllowed: Bool { soundEnabled && musicEnabled }

    private func syncMusicPlayback() {
        if phase == .running && musicAllowed {
            if !audio.isMusicPlaying {
                audio.startMusic(mix: currentMusicMix)
            }
        } else if audio.isMusicPlaying {
            audio.stopMusic(dramatic: false)
        }
    }

    func toggleHaptics() {
        hapticsEnabled.toggle()
        defaults.set(hapticsEnabled, forKey: Self.hapticsKey)
        if hapticsEnabled {
            haptics.prepare()
            haptics.play(.switchedOn)
        }
    }

    func toggleScreenShake() {
        screenShakeEnabled.toggle()
        defaults.set(screenShakeEnabled, forKey: Self.screenShakeKey)
    }

    /// Plays the menu chime when sound is enabled and a light tap when haptics are enabled.
    func playSettingsFeedback() {
        if soundEnabled {
            audio.play(.comboUp, volume: 0.38)
        }
        if hapticsEnabled {
            haptics.prepare()
            haptics.play(.menuTap)
        }
    }

    /// Turns personalized music on or off. Off uses the random track choice and
    /// stores nothing about the music on this device.
    func togglePersonalizedMusic() {
        personalizedMusic.toggle()
        defaults.set(personalizedMusic, forKey: Self.personalizedMusicKey)
        if !personalizedMusic {
            audio.preferredArrangement = nil
        }
    }

    /// Forgets what this device has learned about music choices.
    func resetMusicRecommendationData() {
        recommender.resetStoredData()
    }

    /// True when both the service URL and its public key are entered, so the
    /// music service is connected and its answers are used. Settings shows it,
    /// so a missing key is visible rather than silent.
    var musicRecommendationsConnected: Bool {
        let url = ApiKeyManager.shared.get(key: SupabaseMusicRecommender.baseURLKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let key = ApiKeyManager.shared.get(key: SupabaseMusicRecommender.anonKeyKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return !(url ?? "").isEmpty && !(key ?? "").isEmpty
    }

    /// Restores player-facing options without changing the saved best score.
    func restoreDefaultSettings() {
        soundEnabled = true
        musicEnabled = true
        hapticsEnabled = true
        screenShakeEnabled = true
        personalizedMusic = true
        defaults.set(personalizedMusic, forKey: Self.personalizedMusicKey)
        defaults.set(soundEnabled, forKey: Self.soundKey)
        defaults.set(musicEnabled, forKey: Self.musicKey)
        defaults.set(hapticsEnabled, forKey: Self.hapticsKey)
        defaults.set(screenShakeEnabled, forKey: Self.screenShakeKey)
        syncMusicPlayback()
    }

    var theme: GameTheme { GameThemes.all[themeIndex] }

    /// A touch on the play field.
    /// - On the start screen it starts a run.
    /// - While running it takes back control of the orb (no restart).
    /// - On the game-over screen it starts the next run straight away, once the
    ///   short restart delay has passed, so a run is one tap from the last.
    func beginTouch(x: CGFloat, size: CGSize, now: TimeInterval, y: CGFloat? = nil, seed: UInt64? = nil) {
        guard size.width > 0, size.height > 0 else { return }
        // A touch on the score, the best pill or a corner button is not a touch
        // on the field: the run is steered from below that band, so the hand
        // never takes the orb by reaching for the HUD.
        if phase == .running, let y, !GameRules.isOnField(y: y, fieldHeight: size.height) {
            return
        }
        // A revived run starts on the player's hand: the ad is gone, and a
        // 3, 2, 1 countdown runs before the tiles fall again, so play never
        // begins behind the ad or without the player ready for it.
        if phase == .running, revivePending {
            revivePending = false
            reviveCountdownRemaining = Self.reviveCountdownSeconds
            lastFrameTime = now
            distanceToNextSpawn = 0
            beginDrag(x: x, size: size)
            if musicAllowed {
                audio.startMusic(mix: currentMusicMix)
            }
            if hapticsEnabled {
                haptics.play(.menuTap)
            }
            return
        }
        // A paused run takes the touch back where it paused: the orb stays on
        // the spot it was left, and the drag starts from there, so resuming
        // never jumps it. The tiles ramp back to their pace over a moment.
        if phase == .running, isPaused {
            isPaused = false
            lastFrameTime = now
            resumeRampRemaining = GameRules.resumeRampSeconds
            // The chart is anchored where the pause left it, so the music that
            // played on under the held field never counts a note twice.
            anchorChart()
            if musicAllowed {
                audio.resumePausedMusic()
            }
            beginDrag(x: x, size: size)
            if hapticsEnabled {
                haptics.play(.menuTap)
            }
            return
        }
        guard phase != .running, GameRules.canRestart(now: now, deathTime: lastDeathTime) else { return }
        // No run until the soundtrack and every look's art are decoded: the
        // prompt says so on screen, and opening in a moment is the price.
        guard launchReady else { return }
        // A held run takes no touch: nothing starts while an ad is over the
        // game, so the ad's own taps never start or steer a run behind it.
        guard !isSuspended else { return }

        playSize = size
        score = 0
        tilesCaught = 0
        perfectCatches = 0
        bestCombo = 0
        bounce = 0
        speedUpCues = 0
        streakMilestones = 0
        shieldsEarned = 0
        shieldArmed = false
        shieldFlashRemaining = 0
        deathFlashRemaining = 0
        deathShakeRemaining = 0
        bestAtRunStart = bestScore
        isNewBest = false
        // A prompt the player skipped by playing again can be earned again next run.
        reviewPromptPending = false
        isFirstRunRetry = false
        lessonCatches = 0
        lessonOnField = false
        themeIndex = 0
        themeChanges = 0
        themeFlashRemaining = 0
        patternWarningRemaining = 0
        themeSlot = 0
        lastElementSoundTime = nil
        lastPerfectChimeTime = nil
        lastCatchToneTime = nil
        musicMixCatches = -1
        revivesUsed = false
        runCounted = false
        celebration = nil
        celebrationRemaining = 0
        celebratedMilestones.removeAll()
        percentileMark = nil
        percentileMarkRemaining = 0
        shownPercentileMarks.removeAll()
        // The marks are the game's own, in every other game: a run shows one
        // moment, and the first run a new player plays always has it.
        percentileMarks = runsPlayed.isMultiple(of: Self.percentileRunGap)
            ? ScorePercentile.table
            : []
        percentileShownThisRun = false
        round = 1
        isPaused = false
        pendingRound = nil
        revivePending = false
        reviveCountdownRemaining = 0
        roundBreakRemaining = 0
        roundCountdown = false
        roundShakeRemaining = 0
        combo.reset()
        multiplier = 1
        perfectStreak = 0
        streakPulse = 0
        comboGlow = 0
        floatingLabels.removeAll(keepingCapacity: true)
        laneFlashes.removeAll(keepingCapacity: true)
        perfectNudgeRemaining = 0
        perfectNudgeStrength = 0
        endReason = nil
        tiles.removeAll(keepingCapacity: true)
        particles.removeAll(keepingCapacity: true)
        fragments.removeAll(keepingCapacity: true)
        catchFlashes.removeAll(keepingCapacity: true)
        ballTrail.removeAll(keepingCapacity: true)
        nextTileID = 0
        previousLane = nil
        // A new player's first run is the scripted course: the same 18 tiles in
        // the same order, so the game teaches itself the same way every time.
        isFirstCourseRun = isFirstCoursePending
        if isFirstCourseRun {
            // The course is marked as begun, so a player who leaves in the
            // middle of it comes back to the lesson rather than to a game they
            // have not been taught.
            defaults.set(true, forKey: Self.firstCourseStartedKey)
            playsFirstCourse = true
        }
        let runSeed = seed ?? sharedRunSeed ?? Self.randomSeed()
        currentRunSeed = runSeed
        random = SeedableRandomNumberGenerator(seed: runSeed)
        // The first run a player ever plays always gets a save; after that it is
        // drawn per run, so a save is a moment, not a given. The draw uses its
        // own seed so the tiles a run spawns stay exactly as they were.
        var shieldRandom = SeedableRandomNumberGenerator(seed: runSeed ^ 0x5A1E_5EED_5A1E_5EED)
        shieldPlanStreak = GameRules.shieldPlan(firstRun: runsPlayed == 0, using: &shieldRandom)

        let radius = ballRadius(in: size)
        ballX = min(max(x, radius), size.width - radius)
        targetBallX = ballX
        // The first touch of a run is where its drag starts from.
        dragStartBallX = ballX
        dragStartX = x
        resumeRampRemaining = 0
        lastFrameTime = now
        if hapticsEnabled {
            haptics.prepare()
        }
        lookOrder = GameThemes.lookOrder(seed: runSeed)
        // The opening look and the looks this run can reach. A run shuffles
        // which look fills each milestone, so its whole window is set from the
        // order here, before play: no milestone goes to the disk for a look.
        themeArt.prefetch(around: 0, looks: lookOrder, dropping: true)

        // The track for this run: the cached recommendation when personalization
        // is on and it is in the catalogue, otherwise the rotation's choice. A
        // sent song is a candidate like any other, so taste can favour it too.
        var preferred: Soundtrack?
        if personalizedMusic, let cached = recommender.cachedRecommendation() {
            preferred = audio.catalogue.first { $0.identifier == cached.arrangementID }
        }
        audio.preferredArrangement = preferred
        audio.selectTrackForNewRun()
        notedArrangementForRun = false
        notedMilestoneForRun = false
        // The run plays the song's own chart: every tile of it carries the beat
        // it is caught on, so the run is the music it is played to.
        chart = makeChartForRun()
        chartIndex = 0
        musicClock = 0
        // The layered loop never hands over to a new round, so its chart is
        // played again and again; a song's chart is one part, and its round
        // starts it over. The first course never loops: it ends on its last pad.
        chartLoops = !isFirstCourseRun
            && (audio.selectedSoundtrack == nil
                || audio.selectedSoundtrack?.arrangement == .layeredLoop)
        // The music starts from its part's first sample with the run, so the
        // chart counts its beats from there.
        roundStartClock = 0
        chartPosition = 0
        chartAnchorClock = 0
        chartAnchorPosition = 0
        // The run's pads come from its chart alone, first course included:
        // one spawning system, so no duplicate opening tile falls alongside
        // the first pad. They are put on the field a look-ahead before their
        // beats, during the count-in.
        spawnChartTiles(
            ballY: GameRules.ballY(fieldHeight: size.height),
            tileHeight: GameRules.padHeight(
                fieldScale: GameRules.fieldScale(forFieldHeight: size.height)
            ),
            speed: GameRules.fallSpeed(
                forTilesCaught: 0,
                beatsPerMinute: audio.beatsPerMinute,
                fieldHeight: size.height
            )
        )
        // A run has started: the reminder that brought the player back has
        // done its job.
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [Self.reminderID])
        phase = .running
        if musicAllowed {
            audio.startMusic(mix: currentMusicMix)
        }
    }

    /// Starts a drag from where the hand is now: the orb's own position and the
    /// thumb's are the two ends the relative drag measures from.
    private func beginDrag(x: CGFloat, size: CGSize) {
        playSize = size
        dragStartBallX = ballX
        dragStartX = x
    }

    func moveTouch(x: CGFloat, size: CGSize) {
        guard phase == .running else { return }
        playSize = size
        let radius = ballRadius(in: size)
        guard let startX = dragStartX else {
            // A run steered without a drag of its own (a keyboard, a revived
            // run's countdown) takes the finger as an absolute position.
            targetBallX = GameRules.clampedBallX(x, fieldWidth: size.width, radius: radius)
            return
        }
        targetBallX = GameRules.dragTarget(
            startBallX: dragStartBallX,
            startX: startX,
            thumbX: x,
            fieldWidth: size.width,
            radius: radius
        )
    }

    /// Moves the orb a lane with the arrow keys, so an iPad with a keyboard
    /// plays without reaching for the screen. The orb glides there the way it
    /// does under a finger, so the run stays readable.
    func steer(byLanes lanes: Int, size: CGSize) {
        guard phase == .running, lanes != 0, size.width > 0 else { return }
        let laneWidth = size.width / CGFloat(GameRules.laneCount)
        let radius = ballRadius(in: size)
        let next = targetBallX + CGFloat(lanes) * laneWidth
        targetBallX = GameRules.clampedBallX(next, fieldWidth: size.width, radius: radius)
        // The keys are not a drag: the next finger starts its own.
        dragStartX = nil
    }

    /// True while the run is held: the app is away from the screen, or an ad is
    /// over the game. Nothing moves and nothing falls until it is lifted, so a
    /// run never dies in another app or behind an ad.
    @Published private(set) var isSuspended = false

    /// True while the run is paused because the finger lifted: the tiles stop
    /// where they are and the orb waits, so a hand off the screen pauses the
    /// game rather than playing on without one. Touching the screen again
    /// resumes from that spot, and the banner at the top of the page is the
    /// pause's own moment.
    @Published private(set) var isPaused = false

    /// Pauses the run where it is when the finger leaves the screen, and pauses
    /// the music with it so the pause is silent rather than a song playing over
    /// a stopped field. Touching the screen again resumes both from that spot.
    func endTouch(now: TimeInterval) {
        guard phase == .running, !isSuspended, !isPaused else { return }
        // The finger lifting is the moment another app has the screen: the
        // music playing there is read here, so a pause names the taste the
        // player left with.
        MusicListeningSignal.shared.refresh()
        isPaused = true
        lastFrameTime = now
        audio.pauseMusic()
        if hapticsEnabled {
            haptics.play(.menuTap)
        }
    }

    func update(at now: TimeInterval, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        playSize = size

        // A fold or an unfold changes the field under the run in the middle of
        // it: the orb is brought inside the new width rather than left where
        // the wider field allowed it to sit.
        let edgeRadius = min(ballRadius(in: size), size.width / 2)
        if ballX < edgeRadius { ballX = edgeRadius }
        if ballX > size.width - edgeRadius { ballX = size.width - edgeRadius }
        targetBallX = GameRules.clampedBallX(targetBallX, fieldWidth: size.width, radius: edgeRadius)

        let dt = lastFrameTime.map { GameRules.frameDelta(previousTime: $0, currentTime: now) } ?? 0
        lastFrameTime = now
        updateVisualEffects(delta: CGFloat(dt))
        audio.update(delta: dt)
        // The music's own clock is read on every frame, held run or not: a tile
        // is placed by it, so the chart never loses the music it is played to.
        advanceMusicClock(by: dt)

        // A run that is held does not move: the app is away or an ad is over
        // the game, so no tile falls behind another app or behind the ad.
        guard !isSuspended else { return }

        // A run paused because the finger lifted does not move either: the
        // tiles wait where they are until the screen is touched again, so a
        // pause never costs the run a tile or a moment of the song.
        guard !isPaused else { return }

        // The orb follows the hand whenever the run is on screen. A celebration
        // or a round breather holds the tiles, never the player's control of the
        // orb: waiting for the next round is still playing, and the orb is the
        // one thing the hand owns the whole time.
        let delta = CGFloat(dt)
        let previousBallX = ballX
        if phase == .running {
            ballX = GameRules.easedPosition(current: ballX, target: targetBallX, delta: delta)
            updateBallTrail(from: previousBallX, to: ballX)
        }

        // A celebration holds the run for its breather: the field is empty and
        // nothing falls, so no tile behind the popup can end the run it
        // celebrates. A hundred thousand is a banner over a run that carries on.
        if let current = celebration, current.holdsTheRun {
            celebrationRemaining -= dt
            if celebrationRemaining <= 0 {
                celebration = nil
                celebrationRemaining = 0
                distanceToNextSpawn = 0
                // The field is let go of: the chart is anchored to the music
                // again rather than counting the notes the banner held.
                anchorChart()
            }
            return
        }
        if celebration != nil {
            celebrationRemaining -= dt
            if celebrationRemaining <= 0 {
                celebration = nil
                celebrationRemaining = 0
            }
        }

        // A new round of the song holds the run for its breather: the field was
        // cleared and nothing falls under the get-ready banner, so the tiles all
        // finish before the round starts again at the music's faster pace.
        if roundBreakRemaining > 0 {
            roundBreakRemaining -= dt
            if roundBreakRemaining <= 0 {
                roundBreakRemaining = 0
                distanceToNextSpawn = 0
                // The new part of the song has started under the banner: the
                // chart begins again at its first note rather than reading the
                // beats the banner held the run over.
                anchorChart()
            }
            return
        }

        guard phase == .running else { return }

        // A revived run holds for the player's hand, then counts 3, 2, 1 in the
        // same circle a round counts down in, so the tiles fall only once the
        // player has started it by touching the screen.
        if revivePending { return }
        if reviveCountdownRemaining > 0 {
            reviveCountdownRemaining -= dt
            if reviveCountdownRemaining <= 0 {
                reviveCountdownRemaining = 0
                distanceToNextSpawn = 0
                anchorChart()
            }
            return
        }

        // The run is live: the chart is moved on to the music's own clock, so
        // its tiles are placed by the beats of the song that is playing.
        advanceChart()

        // The ball bounces by itself, once a beat: where in its bounce it is is
        // the beat's own fraction, read from the music's clock, so the bounce is
        // the song and never a frame. The player only steers across the field.
        bounce = GameRules.bouncePhase(position: chartPosition, beatsPerMinute: chart.beatsPerMinute)
        // The music counts four beats in before the first pad: the ball bounces on
        // the spot and the field says to drag, so the first pad is no surprise.
        let firstPad = chart.tiles.first.map { chart.noteTime(of: $0) } ?? 0
        let countingIn = chartPosition < firstPad
        if countingIn != isCountingIn { isCountingIn = countingIn }

        let laneWidth = size.width / CGFloat(GameRules.laneCount)
        // The pads are wide and flat, so a pad reads as a place to land rather
        // than a block falling in front of the ball.
        let fieldScale = GameRules.fieldScale(forFieldHeight: size.height)
        let tileHeight = GameRules.padHeight(fieldScale: fieldScale)
        let ballY = GameRules.ballY(fieldHeight: size.height)
        let radius = ballRadius(in: size)
        // The quiet assist slows the course as the first run keeps being left
        // short, without a word being said about it.
        let assist = GameRules.firstRunAssist(forMisses: firstRunMisses)
        let speed = lessonOnField
            ? GameRules.lessonFallSpeed(fieldHeight: size.height)
            : GameRules.fallSpeed(
                forTilesCaught: tilesCaught,
                beatsPerMinute: audio.beatsPerMinute,
                fieldHeight: size.height
            ) * assist.speed
        // A resumed run ramps back to its pace over a moment: the tiles are
        // already moving, so they ease in rather than jolt from a standstill.
        var ramp: CGFloat = 1
        if resumeRampRemaining > 0 {
            resumeRampRemaining = max(0, resumeRampRemaining - dt)
            ramp = GameRules.resumeRamp(
                fraction: 1 - resumeRampRemaining / GameRules.resumeRampSeconds
            )
        }
        let travel = speed * delta * ramp

        // A screen that shows the field late is drawn that much earlier, so the
        // tile the player sees reach the orb is the one they hear on the beat.
        let drawnPosition = chartPosition + calibration.visualOffset

        for index in tiles.indices {
            if let noteTime = tiles[index].noteTime {
                // A tile of the song's chart is put where its note says, on
                // every frame: it reaches the orb exactly on its beat, so a
                // faster run spreads its tiles further apart instead of hitting
                // them sooner, and a stalled frame never lands a tile early.
                tiles[index].top = ballY - tileHeight / 2
                    - CGFloat(noteTime - drawnPosition) * speed
            } else {
                tiles[index].top += travel
            }
            if tiles[index].place != nil {
                tiles[index].place?.age += delta
            }
        }

        if pendingRound != nil {
            // The field is finishing for the next round: nothing new falls, so
            // the last tile on screen is the last one the player sees.
            distanceToNextSpawn = 0
        } else {
            // Every run plays the course that ships with the game: its pads are
            // put on the field a look-ahead before their own beats.
            distanceToNextSpawn = 0
            spawnChartTiles(ballY: ballY, tileHeight: tileHeight, speed: speed)
        }

        let catchRadius = radius * 1.08
        var caughtIDs = Set<UInt64>()
        var droppedIDs = Set<UInt64>()
        var shieldBroke = false
        for tile in tiles {
            if caughtIDs.contains(tile.id) || droppedIDs.contains(tile.id) { continue }
            let tileRect = rect(for: tile, laneWidth: laneWidth, tileHeight: tileHeight, fieldWidth: size.width)
            // Feedback is at the ball, where the landing happens, not at the
            // pad's centre off to one side of it.
            let hitPoint = CGPoint(x: ballX, y: ballY)

            // A pad is judged on its own beat: the ball has to be over it
            // when the beat lands. Being over it early counts for nothing
            // until the beat arrives, and the Good window runs the same
            // distance late, so a pad is never decided before its moment.
            if let noteTime = tile.noteTime {
                let gap = noteTime - chartPosition
                let overPad = GameRules.ballIsOverTile(
                    ballX: ballX,
                    ballRadius: radius,
                    tileMidX: tileRect.midX,
                    tileWidth: tileRect.width
                )
                // Catch on the beat (a frame or two early at most, so the
                // flash lands with the note), or late inside the window.
                if overPad, gap <= 0.03, gap >= -GameRules.padCatchWindowSeconds {
                    let centred = GameRules.padIsCentred(
                        ballX: ballX,
                        tileMidX: tileRect.midX,
                        tileWidth: tileRect.width
                    )
                    caughtIDs.insert(tile.id)
                    // A chord's other pad is an alternative on the same beat:
                    // catching one settles the beat, the other is not a miss.
                    for other in tiles where other.id != tile.id
                        && other.noteTime != nil
                        && abs((other.noteTime ?? 0) - noteTime) < 0.001 {
                        droppedIDs.insert(other.id)
                    }
                    catchTile(
                        tile,
                        quality: GameRules.padQuality(gap: gap, centred: centred),
                        at: hitPoint,
                        now: now
                    )
                    continue
                }
                // Inside the window, early or late: nothing is decided yet.
                if gap >= -GameRules.padCatchWindowSeconds { continue }
                // The beat and its whole window have passed: this pad is missed.
                droppedIDs.insert(tile.id)
                for other in tiles where other.id != tile.id
                    && other.noteTime != nil
                    && abs((other.noteTime ?? 0) - noteTime) < 0.001 {
                    droppedIDs.insert(other.id)
                }
                if isFirstCourseRun {
                    // No fail in the first course: the combo breaks, the pad
                    // is gone, and the ball keeps bouncing to the next beat.
                    breakCombo(at: hitPoint, now: now)
                    continue
                } else if shieldArmed {
                    breakShield(at: now, y: ballY)
                    shieldBroke = true
                    break
                } else if pendingRound != nil {
                    continue
                } else {
                    finish(with: .missedTile, at: now)
                    break
                }
            }

            if GameRules.horizontalSweepIntersectsRectangle(
                fromX: previousBallX,
                toX: ballX,
                centerY: ballY,
                radius: catchRadius,
                rectangle: tileRect
            ) {
                caughtIDs.insert(tile.id)
                let quality = GameRules.catchQuality(ballX: ballX, tileMidX: tileRect.midX, tileWidth: tileRect.width)
                catchTile(tile, quality: quality, at: hitPoint, now: now)
            } else if GameRules.hasMissedTile(tileTop: tile.top, ballY: ballY, ballRadius: radius) {
                if shieldArmed {
                    // The shield takes the hit and clears everything that got past,
                    // so a fast pair cannot break it and kill the run at once.
                    breakShield(at: now, y: ballY)
                    shieldBroke = true
                    break
                } else if pendingRound != nil {
                    // The field is finishing for the next round: the last tile
                    // falls past the orb as it normally would rather than
                    // ending a run that is already on its way to the next one.
                    droppedIDs.insert(tile.id)
                    continue
                } else {
                    finish(with: .missedTile, at: now)
                    break
                }
            }
        }
        if !caughtIDs.isEmpty {
            tiles.removeAll { caughtIDs.contains($0.id) }
        }
        if !droppedIDs.isEmpty {
            tiles.removeAll { droppedIDs.contains($0.id) }
        }
        if shieldBroke {
            // The shield takes the tiles that got past it and the notes whose
            // beats it covered, so nothing behind the flash ends the run.
            tiles.removeAll {
                GameRules.hasMissedTile(tileTop: $0.top, ballY: ballY, ballRadius: radius)
                    || GameRules.missedBeat(noteTime: $0.noteTime, chartPosition: chartPosition)
            }
        }
        // The course's last pad has been caught and the field is clear: the run is
        // over, and its end panel says the pads hit, the perfects and the best
        // combo rather than a score in the thousands.
        if isFirstCourseRun, tiles.isEmpty, phase == .running,
           chartIndex >= chart.tiles.count, !chart.tiles.isEmpty {
            finish(with: .completedCourse, at: now)
            return
        }
        // The last tile has played out: the new round's breather takes over
        // now, so the field is prepared only once the tiles have finished.
        if let pending = pendingRound, tiles.isEmpty, phase == .running {
            pendingRound = nil
            startRoundBreak(pending)
        }
        // The mix only changes when another tile is caught; pushing the same
        // levels at the audio engine every frame is work for nothing.
        if phase == .running, tilesCaught != musicMixCatches {
            musicMixCatches = tilesCaught
            audio.setMusicMix(currentMusicMix)
        }
        // A score the run just passed is celebrated here, after the catch that
        // crossed it, so the celebration lands on the moment it earned.
        startCelebrationIfNeeded()
        // How the run stands against the other players, shown as it passes
        // each mark without holding the run.
        showPercentileMarkIfNeeded()
        noteArrangementForRun()
    }

    /// Records the run's track once it is known — the bundled audio loads in the
    /// background, so the choice can land after the run has started — and asks
    /// for the next run's suggestion while this one plays. Both hop off the
    /// frame path and never block it.
    private func noteArrangementForRun() {
        guard !notedArrangementForRun else { return }
        guard personalizedMusic else {
            notedArrangementForRun = true
            return
        }
        guard let chosen = audio.selectedSoundtrack else { return }
        notedArrangementForRun = true

        let recommender = self.recommender
        Task { await recommender.record(.arrangementSelected(chosen.identifier)) }
        let context = RecommendationContext(
            regionCode: nil,
            candidateIDs: catalogueIDs(for: chosen),
            recentArrangementIDs: [chosen.identifier],
            personalizationEnabled: personalizedMusic,
            listeningGenre: MusicListeningSignal.shared.topGenre
        )
        Task { _ = await recommender.recommendation(for: context) }
    }

    /// Every track the next run could play, listed for the recommender with the
    /// one this run is playing first. It is the live catalogue, so songs sent
    /// off the songs page are candidates too.
    private func catalogueIDs(for playing: Soundtrack) -> [String] {
        var ids = audio.catalogue.map(\.identifier)
        if !ids.contains(playing.identifier) {
            ids.insert(playing.identifier, at: 0)
        }
        return ids
    }

    /// The track that carried the run to its first milestone is the one the
    /// player kept: that counts once per run as the one positive signal the
    /// game sends, so the mix follows what a player actually plays well with.
    /// It carries no score, no missed tile and no failure reason.
    private func noteMilestoneForRun() {
        guard personalizedMusic, !notedMilestoneForRun,
              let chosen = audio.selectedSoundtrack else { return }
        notedMilestoneForRun = true

        let recommender = self.recommender
        let context = RecommendationContext(
            regionCode: nil,
            candidateIDs: catalogueIDs(for: chosen),
            recentArrangementIDs: [chosen.identifier],
            personalizationEnabled: personalizedMusic,
            listeningGenre: MusicListeningSignal.shared.topGenre
        )
        Task {
            await recommender.record(.playbackMilestone(chosen.identifier))
            // The next run's suggestion follows the signal just recorded.
            _ = await recommender.recommendation(for: context)
        }
    }

    /// Called when the app comes back to the screen: iOS stops the audio while
    /// it is away, so a run that is still going starts its music again here
    /// instead of carrying on in silence.
    func resumeMusic() {
        guard phase == .running, musicAllowed else { return }
        // Back from another app: the music it was playing is read here, so the
        // next run's suggestion has the taste the player left with.
        MusicListeningSignal.shared.refresh()
        audio.resumeMusicIfNeeded()
    }

    /// Holds the run: the app went away to another app, or an ad is over the
    /// game. Nothing moves or falls while it is held, and the clock is taken
    /// again on the way back, so the run never jumps for the time it waited.
    func suspend() {
        guard !isSuspended else { return }
        isSuspended = true
        lastFrameTime = ProcessInfo.processInfo.systemUptime
    }

    /// Lets the run carry on where it was held, and starts its music again:
    /// iOS stops the audio while the app is away or an ad is up, so the run
    /// would otherwise carry on in silence.
    func resume() {
        guard isSuspended else { return }
        isSuspended = false
        lastFrameTime = ProcessInfo.processInfo.systemUptime
        // The chart is anchored where the hold left it, so the music that kept
        // playing while the app was away never counts against the run.
        anchorChart()
        // A run paused by a lifted finger stays paused: its music waits with
        // it, and starting it here would play over a stopped field.
        if musicAllowed, !isPaused {
            audio.resumeMusicIfNeeded()
        }
    }

    /// Leaves one local reminder for tomorrow, so asking for notifications has
    /// a purpose: nothing is sent when the player has not allowed them.
    private func scheduleComebackReminder() {
        let best = bestScore
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized
                    || settings.authorizationStatus == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = "Beat your best"
            content.body = "Your best is \(best) points. One more run in Ballaster?"
            content.sound = .default
            try? await center.add(UNNotificationRequest(
                identifier: Self.reminderID,
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(
                    timeInterval: 20 * 60 * 60,
                    repeats: false
                )
            ))
        }
    }

    /// Centre x of the lowest tile still falling (nil when there is none).
    /// Lets tests steer the orb like a player would.
    func lowestTileCenterX(size: CGSize) -> CGFloat? {
        let laneWidth = size.width / CGFloat(GameRules.laneCount)
        let tileHeight = GameRules.padHeight(
            fieldScale: GameRules.fieldScale(forFieldHeight: size.height)
        )
        return tiles.max { $0.top < $1.top }
            .map { rect(for: $0, laneWidth: laneWidth, tileHeight: tileHeight, fieldWidth: size.width).midX }
    }

    /// Ends the run from the pause: the field is held, so nothing is lost by
    /// stopping here, and the panel shows the score the run reached.
    func endRun() {
        guard phase == .running else { return }
        isPaused = false
        finish(with: .endedRun, at: ProcessInfo.processInfo.systemUptime)
    }

    /// The app went away or something took the screen: the run pauses fully and
    /// does not start itself again when the player comes back. Only their touch
    /// does, from the pause, exactly where they left it.
    func pauseForSystem() {
        guard phase == .running, !isPaused else { return }
        isPaused = true
        lastFrameTime = ProcessInfo.processInfo.systemUptime
        audio.pauseMusic()
    }

    /// True while the field itself is moving, which is the only time the canvas
    /// is redrawn: a paused run, a round breather, a celebration and the start
    /// screen keep the frame they have, so a still screen costs the phone
    /// nothing and the run does not heat it for no reason.
    var isFieldMoving: Bool {
        switch phase {
        case .running:
            guard !isPaused, !isSuspended else { return false }
            // The orb follows the hand even while the tiles are held for a
            // breather, so the field is drawn while it is on its way to the
            // finger rather than left where it was.
            if abs(targetBallX - ballX) > 0.5 { return true }
            guard reviveCountdownRemaining == 0,
                  roundBreakRemaining == 0 else { return false }
            if let celebration, celebration.holdsTheRun { return false }
            return true
        default:
            // The end of a run still has a callout or a flash to play out, so
            // it is drawn until they are done rather than left mid-animation.
            return deathFlashRemaining > 0 || deathShakeRemaining > 0 || !floatingLabels.isEmpty || !fragments.isEmpty || !catchFlashes.isEmpty
        }
    }

    func draw(in context: CGContext, size: CGSize, now: TimeInterval) {
        guard size.width > 0, size.height > 0 else { return }
        let laneWidth = size.width / CGFloat(GameRules.laneCount)
        // Pads are drawn at the same flat height the run judges them at.
        // Drawing them at the old falling-block height while judging them as
        // pads is what turned them into giant blocks covering the field.
        let tileHeight = GameRules.padHeight(
            fieldScale: GameRules.fieldScale(forFieldHeight: size.height)
        )
        let style = beamStyle(at: now)

        // The frame's glow goes under the pieces, so falling tiles stay crisp.
        // It is the first effect a phone that cannot take it gives up.
        if DeviceProfile.shared.drawsBloom {
            beam.drawBloom(in: context, size: size, now: now, style: style)
        }

        context.saveGState()
        // The field shakes when the run ends, and hard when the song comes
        // round into another round: the stronger of the two wins. A Perfect adds
        // a nudge of its own that grows with the chain, so a long run of them
        // is felt in the field as well as in the hand.
        let deathShake = deathShakeRemaining / 0.34
        let roundShake = roundShakeRemaining / Self.roundShakeSeconds
        let strength = max(deathShake, roundShake)
        let nudge = min(1, perfectNudgeRemaining / GameRules.perfectNudgeSeconds)
        if screenShakeEnabled && !reduceMotion && (strength > 0 || nudge > 0) {
            var offset: CGFloat = 0
            if strength > 0 {
                offset += sin(now * (roundShake > deathShake ? 70 : 95)) * 7 * strength
            }
            if nudge > 0 {
                offset += sin(now * 120) * perfectNudgeStrength * nudge
            }
            context.translateBy(x: offset, y: 0)
        }

        // The lanes light up in the theme's accent while a pattern is announced.
        let warning = min(1, patternWarningRemaining / GameRules.patternWarningSeconds)
        context.setLineWidth(0.7 + 1.3 * warning)
        context.setStrokeColor(warning > 0
            ? theme.accent.withAlphaComponent(0.2 + 0.6 * warning).cgColor
            : theme.laneLine.cgColor)
        for lane in 1..<GameRules.laneCount {
            let x = CGFloat(lane) * laneWidth
            context.beginPath()
            context.move(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x, y: size.height))
            context.strokePath()
        }

        // A Perfect washes the lane it landed in, under the tiles, so the chain
        // is read on the field without hiding the tiles that follow it.
        drawLaneFlashes(laneWidth: laneWidth, fieldHeight: size.height, in: context)

        for tile in tiles {
            draw(tile: tile, laneWidth: laneWidth, tileHeight: tileHeight, fieldWidth: size.width, in: context)
        }

        // The start screen is the ball alone on the floor: no pad under or
        // behind it. The first pad arrives after the count-in, ahead of
        // the ball, like every other pad.

        let radius = ballRadius(in: size)
        let ballLandingY = GameRules.ballY(fieldHeight: size.height)
        // The ball bounces by itself, once a beat: on the start screen it bounces
        // on its own clock, so the beat is seen before the run has begun.
        // Only a live run bounces. A paused, ready or finished field is a
        // still frame, so the ball rests round on its landing line there
        // instead of freezing mid-squash as a flat ellipse.
        let isLive = phase == .running && !isPaused && !isSuspended
        let ballBounce = isLive ? bounce : 0
        let ballDrawY = ballLandingY - ballBounce * radius * GameRules.bounceRadii
        let ballSquash = isLive ? GameRules.bounceSquash(at: ballBounce) : 1
        let ballDrawX = phase == .ready ? size.width / 2 : ballX
        // The tiles answering their hit sit over the field, under the orb.
        drawCatchFlashes(in: context)
        drawFragments(in: context)
        drawPerfectRings(in: context)
        drawBallTrail(y: ballLandingY, radius: radius, in: context)
        drawParticles(in: context)

        if shieldArmed {
            drawShield(x: ballDrawX, y: ballDrawY, radius: radius, now: now, in: context)
        }
        // The ball's shadow on the landing line shows how high it is: wide and
        // faint as it lands, small and dark at the top of its bounce.
        let shadowWidth = radius * (1.7 - 0.7 * ballBounce)
        let shadowAlpha = 0.30 * (1 - 0.55 * ballBounce)
        context.saveGState()
        context.setFillColor(UIColor.black.withAlphaComponent(shadowAlpha).cgColor)
        context.fillEllipse(in: CGRect(
            x: ballDrawX - shadowWidth / 2,
            y: ballLandingY - radius * 0.18,
            width: shadowWidth,
            height: radius * 0.36
        ))
        context.restoreGState()

        drawBall(x: ballDrawX, y: ballDrawY, radius: radius, squash: ballSquash, in: context)
        drawFloatingLabels(in: context)
        context.restoreGState()

        // Whole-field washes sit outside the shake, so no edge is left unpainted.
        if shieldFlashRemaining > 0 {
            let alpha = 0.22 * (shieldFlashRemaining / 0.5)
            context.setFillColor(UIColor(red: 0.27, green: 0.90, blue: 1, alpha: alpha).cgColor)
            context.fill(CGRect(origin: .zero, size: size))
        }

        if themeFlashRemaining > 0 {
            let alpha = 0.30 * (themeFlashRemaining / 0.35)
            context.setFillColor(UIColor.white.withAlphaComponent(alpha).cgColor)
            context.fill(CGRect(origin: .zero, size: size))
        }

        // A miss dims the field and nothing else: no shake, no red flash, no
        // explosion. The run is over, and the panel is what says so.
        if deathFlashRemaining > 0 {
            let alpha = GameRules.missDimAlpha * (deathFlashRemaining / CGFloat(GameRules.missDimSeconds))
            context.setFillColor(UIColor.black.withAlphaComponent(alpha).cgColor)
            context.fill(CGRect(origin: .zero, size: size))
        }

        // The rim goes on last: it is the frame the field sits in.
        beam.drawFrame(in: context, size: size, now: now, style: style)
    }

    /// The course a run plays: the beatmap that ships with the game, written as
    /// JSON at its own tempo. Nothing is generated from the song at run time, so
    /// the pads are the ones that were authored and every run meets the same pads
    /// on the same beats.
    private func makeChartForRun() -> SongChart {
        if isFirstCourseRun {
            // The first course is the authored beatmap, and the music is
            // played at its tempo, so a pad lands on the beat that is heard.
            audio.beatmapBeatsPerMinute = beatmap.bpm
            return SongChart.make(from: beatmap)
        }
        // Every later run plays its song's own chart at the song's own tempo,
        // shaped to the part of the song this round plays.
        audio.beatmapBeatsPerMinute = nil
        let bpm = audio.beatsPerMinute
        let beats = audio.roundPartSeconds.map { $0 * bpm / 60 }
        return SongChart.make(
            identifier: audio.selectedSoundtrack?.identifier
                ?? SongChart.fallbackIdentifier,
            beatsPerMinute: bpm,
            beats: beats
        )
    }

    /// Reads the music's own clock for this frame. A run with no music keeps a
    /// clock of its own, so a silent run still plays to its chart.
    private func advanceMusicClock(by delta: Double) {
        guard let clock = audio.musicTime() else {
            musicClock += delta
            return
        }
        // The sound reaches the player's ears a little after the music plays,
        // and the sound check measures how far: the run is judged on the beat
        // the player hears, so the music's clock is moved by that delay.
        let intoPart = max(0, clock - roundStartClock - calibration.audioOffset)
        // A player the engine restarted under the run starts its clock again —
        // the app came back from another app, or a call ended mid-run. The
        // chart goes back to the song's opening with it, so its tiles are on
        // the beats again rather than half a song behind them.
        if intoPart < musicClock - 0.25 {
            musicClock = intoPart
            rewindChart()
            return
        }
        // A stalled frame must not eat the notes it skipped: the chart waits
        // where it is and the music catches up to it.
        if intoPart - musicClock > 0.2 {
            musicClock = intoPart
            anchorChart()
            return
        }
        musicClock = intoPart
    }

    /// Puts the chart back to the opening of a music that just restarted under
    /// the run: the tiles of the part before it are cleared, so every tile on
    /// the field is the song's own again.
    private func rewindChart() {
        chartIndex = 0
        chartPosition = musicClock
        chartAnchorPosition = chartPosition
        chartAnchorClock = musicClock
        tiles.removeAll { $0.noteTime != nil }
        distanceToNextSpawn = 0
    }

    /// Moves the chart on to the music's clock, so a tile lands on its note.
    private func advanceChart() {
        chartPosition = chartAnchorPosition + max(0, musicClock - chartAnchorClock)
    }

    /// Anchors the chart to the music's clock wherever the field is held, so a
    /// breather, a pause or a revival never costs the run a note.
    private func anchorChart() {
        chartAnchorPosition = chartPosition
        chartAnchorClock = musicClock
    }

    /// Puts the chart's tiles on the field a look-ahead before their notes, so a
    /// tile is seen falling well before the beat it is caught on. A note whose
    /// beat was passed while the field was held is left out rather than thrown
    /// in behind the orb.
    private func spawnChartTiles(ballY: CGFloat, tileHeight: CGFloat, speed: CGFloat) {
        guard !chart.tiles.isEmpty else { return }
        // The field above the orb is the look-ahead: a note is put on the field
        // when the top of the screen is as far from the orb as the note is
        // from now. A faster run therefore sees its tiles further ahead.
        let lead = Double((ballY + tileHeight) / max(1, speed))
        spawnChartNotes(lead: lead)
        // A music with no round hand-over — the layered loop, or a run played
        // without music — keeps playing, so the chart starts again from its
        // first note rather than leaving the run falling to an empty field.
        guard chartLoops, let last = chart.tiles.last else { return }
        let cycle = chart.noteTime(of: last)
            + SongChart.secondsPerBeat(beatsPerMinute: chart.beatsPerMinute)
        guard cycle > 1 else { return }
        while chartIndex >= chart.tiles.count, chartPosition >= cycle {
            chartIndex = 0
            chartPosition -= cycle
            chartAnchorPosition = chartPosition
            chartAnchorClock = musicClock
            spawnChartNotes(lead: lead)
        }
    }

    /// Puts every note of the chart that is a look-ahead away on the field.
    private func spawnChartNotes(lead: Double) {
        while chartIndex < chart.tiles.count {
            let chartTile = chart.tiles[chartIndex]
            let note = chart.noteTime(of: chartTile)
            if note - chartPosition > lead { break }
            chartIndex += 1
            guard note > chartPosition else { continue }
            appendTile(for: chartTile, noteTime: note)
        }
    }

    /// Puts one tile of the chart on the field, at the place and with the shape
    /// the song itself gives it. A pattern stage draws the chart's ribbon across
    /// the lanes, so the stage follows the song rather than inventing a path.
    private func appendTile(for chartTile: ChartTile, noteTime: Double) {
        let lane: Int
        let place: TilePlacement
        if GameRules.stageKind(forTilesCaught: tilesCaught) == .zigzag {
            lane = GameRules.zigzagLane(previousLane: previousLane)
            place = TilePlacement(
                center: SongChart.centre(ofLane: lane),
                width: chartTile.kind == .ribbon ? chartTile.width : SongChart.ribbonWidth
            )
        } else {
            lane = SongChart.lane(ofCentre: chartTile.center)
            place = TilePlacement(center: chartTile.center, width: chartTile.width)
        }
        // The first course's fourth and fifth pads teach the centre hit, and
        // its last pad is gold: the marks ride on the chart's own pads.
        let markedPlace = TilePlacement(
            center: place.center,
            width: place.width,
            drift: place.drift,
            hasCentreStripe: isFirstCourseRun && (chartTile.id == 3 || chartTile.id == 4),
            isGold: isFirstCourseRun && chartTile.id == chart.tiles.count - 1
        )
        if markedPlace.hasCentreStripe, !hasLearnedCentre {
            lessonOnField = true
        }
        let element = SigilElement.allCases.randomElement(using: &random) ?? .fire
        tiles.append(FallingTile(
            id: nextTileID,
            lane: lane,
            element: element,
            theme: themeIndex,
            top: 0,
            place: markedPlace,
            noteTime: noteTime,
            semitone: chartTile.semitone
        ))
        nextTileID &+= 1
        previousLane = lane
    }

    /// Where a tile is on the field. A tile placed by its own centre and width
    /// sits where its place says, and a swaying one has moved a little either
    /// side of it; a tile with no place fills its lane the way it always has.
    private func rect(for tile: FallingTile, laneWidth: CGFloat, tileHeight: CGFloat, fieldWidth: CGFloat) -> CGRect {
        guard let place = tile.place else {
            return CGRect(
                x: CGFloat(tile.lane) * laneWidth + 4,
                y: tile.top,
                width: max(1, laneWidth - 8),
                height: tileHeight
            )
        }
        let width = max(1, place.width * fieldWidth)
        let sway = place.drift * fieldWidth * sin(place.age * GameRules.courseDriftRate)
        let center = place.center * fieldWidth + sway
        return CGRect(
            x: center - width / 2,
            y: tile.top,
            width: width,
            height: tileHeight
        )
    }

    /// Adds a callout over the field, keeping the newest few rather than letting
    /// a long streak cost the frame its labels.
    private func appendLabel(_ label: FloatingLabel) {
        floatingLabels.append(label)
        if floatingLabels.count > 6 {
            floatingLabels.removeFirst(floatingLabels.count - 6)
        }
    }

    private func catchTile(_ tile: FallingTile, quality: CatchQuality, at point: CGPoint, now: TimeInterval) {
        let award = combo.register(quality)
        tilesCaught += 1
        // The first course pays a Perfect 10 and a Good 5, with no multiplier
        // or streak bonus on top: its score stays small enough to read, and
        // the end panel's pads/perfects/combo line is the result that matters.
        score += isFirstCourseRun ? GameRules.noteScore(for: quality) : award.points
        scorePulse &+= 1
        multiplier = isFirstCourseRun ? 1 : award.multiplier
        perfectStreak = combo.perfectStreak
        bestCombo = max(bestCombo, perfectStreak)
        if quality == .perfect {
            perfectCatches += 1
            streakPulse &+= 1
        }

        // Every fifth Perfect in a row pays a bonus, so a long streak keeps
        // rewarding instead of flattening out at x3.
        let streakMilestone = !isFirstCourseRun && GameRules.isStreakMilestone(perfectStreak)
        if streakMilestone {
            streakMilestones += 1
            score += GameRules.streakBonus(forMultiplier: award.multiplier)
            scorePulse &+= 1
            noteMilestoneForRun()
        }

        // A long Perfect streak arms the orb's one shield.
        let earnedShield = !isFirstCourseRun && GameRules.earnsShield(
            atPerfectStreak: perfectStreak,
            plannedStreak: shieldPlanStreak,
            alreadyEarned: shieldsEarned > 0
        )
        if earnedShield {
            shieldsEarned += 1
            shieldArmed = true
        }

        if score > bestScore {
            bestScore = score
            defaults.set(bestScore, forKey: Self.bestKey)
        }
        if !isNewBest && GameRules.isNewBest(score: score, previousBest: bestAtRunStart) {
            isNewBest = true
            // Only a real record gets the callout, not the very first run.
            if bestAtRunStart > 0 {
                floatingLabels.append(FloatingLabel(
                    text: "NEW BEST!",
                    x: playSize.width / 2,
                    y: playSize.height * 0.32,
                    age: 0,
                    lifetime: 1.3,
                    color: UIColor(red: 0.62, green: 1, blue: 0.27, alpha: 1),
                    size: 34,
                    tilt: 0.07
                ))
            }
        }

        let themeChanged = advanceThemeIfNeeded()
        // A Perfect washes its own lane and nudges the whole screen, so a chain
        // of them is felt in the field and not only in the tile.
        if quality == .perfect {
            notePerfectFeedback(inLane: tile.lane)
        }
        let tileColors = GameThemes.theme(at: tile.theme)?.tileColors ?? []
        let sparkColor = tileColors.indices.contains(tile.element.rawValue) ? tileColors[tile.element.rawValue] : tile.element.color
        // The tile itself answers the hit: it flashes white and pops, so the
        // contact is seen at the spot it happened, on the tile that was struck.
        let laneWidth = playSize.width / CGFloat(GameRules.laneCount)
        let tileHeight = GameRules.padHeight(
            fieldScale: GameRules.fieldScale(forFieldHeight: playSize.height)
        )
        let struckRect = rect(for: tile, laneWidth: laneWidth, tileHeight: tileHeight, fieldWidth: playSize.width)
        catchFlashes.append(CatchFlash(
            rect: struckRect,
            impact: point,
            color: sparkColor,
            age: 0,
            quality: quality
        ))
        // The ball cracks the tile and the tile breaks: solid chunks of the
        // slab itself fly out of the break. This is the meaning of a hit —
        // land on a tile, the tile shatters, the note plays.
        if !reduceMotion {
            let fragmentCount = quality == .perfect
                ? GameRules.perfectFragmentCount
                : GameRules.goodFragmentCount
            for index in 0..<fragmentCount {
                let share = fragmentCount > 1
                    ? CGFloat(index) / CGFloat(fragmentCount - 1)
                    : 0.5
                let originX = struckRect.minX + struckRect.width * (0.08 + 0.84 * share)
                let away = (originX - point.x) / max(1, struckRect.width)
                fragments.append(TileFragment(
                    x: originX,
                    y: struckRect.midY,
                    velocityX: away * CGFloat.random(in: 260...520, using: &random)
                        + CGFloat.random(in: -60...60, using: &random),
                    velocityY: CGFloat.random(
                        in: quality == .perfect ? -420...(-180) : -300...(-120),
                        using: &random
                    ),
                    angle: CGFloat.random(in: -0.6...0.6, using: &random),
                    spin: CGFloat.random(in: -9...9, using: &random),
                    width: struckRect.width / CGFloat(fragmentCount) * CGFloat.random(in: 0.9...1.7, using: &random),
                    height: struckRect.height * CGFloat.random(in: 0.35...0.8, using: &random),
                    age: 0,
                    lifetime: CGFloat.random(in: 0.45...0.75, using: &random),
                    color: sparkColor
                ))
            }
            if fragments.count > 90 {
                fragments.removeFirst(fragments.count - 90)
            }
        }
        // Sparks: six off a Good, ten off a Perfect, gone in 350 ms. Reduce
        // Motion keeps the flash and drops the confetti.
        let burst = reduceMotion
            ? 0
            : (quality == .perfect ? GameRules.perfectSparkCount : GameRules.goodSparkCount)
        for _ in 0..<burst {
            let angle = CGFloat.random(in: 0...(2 * .pi), using: &random)
            let velocity = CGFloat.random(in: 90...(quality == .perfect ? 260 : 190), using: &random)
            particles.append(CatchParticle(
                x: point.x,
                y: point.y,
                velocityX: cos(angle) * velocity,
                velocityY: sin(angle) * velocity,
                age: 0,
                lifetime: CGFloat.random(in: 0.24...GameRules.sparkLifeSeconds, using: &random),
                color: sparkColor
            ))
        }

        // The two lesson tiles teach the centre hit. A Perfect on one says the
        // centre scores more, and a Good says how close it was; the second tile
        // repeats it, and after that the lesson is never said again.
        let isLesson = tile.place?.hasCentreStripe == true && !hasLearnedCentre
        if isLesson {
            if quality == .perfect {
                perfectFlashRemaining = 0.22
                if !reduceMotion {
                    rings.append(PerfectRing(x: point.x, y: point.y, age: 0))
                }
                appendLabel(FloatingLabel(
                    text: "PERFECT",
                    x: point.x,
                    y: point.y - 46,
                    age: 0,
                    lifetime: 0.7,
                    color: UIColor(red: 1, green: 0.72, blue: 0.2, alpha: 1),
                    size: 27,
                    tilt: 0.08
                ))
            } else {
                appendLabel(FloatingLabel(
                    text: "GOOD",
                    x: point.x,
                    y: point.y - 46,
                    age: 0,
                    lifetime: 0.7,
                    color: UIColor(red: 0.27, green: 0.90, blue: 1, alpha: 1),
                    size: 25,
                    tilt: -0.08
                ))
            }
            appendLabel(FloatingLabel(
                text: quality == .perfect
                    ? "Centre hits score more."
                    : "Closer to the centre = Perfect.",
                x: playSize.width / 2,
                y: playSize.height * 0.52,
                age: 0,
                lifetime: GameRules.lessonCaptionSeconds,
                color: UIColor.white,
                size: 22,
                tilt: 0
            ))
            lessonCatches += 1
            if lessonCatches >= GameRules.lessonTiles {
                hasLearnedCentre = true
                defaults.set(true, forKey: Self.learnedCentreKey)
                lessonOnField = false
            }
        } else if quality == .perfect {
            perfectFlashRemaining = 0.22
            // The ring grows off the orb, unless Reduce Motion is on.
            if !reduceMotion {
                rings.append(PerfectRing(x: point.x, y: point.y, age: 0))
            }
            let text = award.multiplier > 1 ? "PERFECT! x\(award.multiplier)" : "PERFECT!"
            appendLabel(FloatingLabel(
                text: text,
                x: point.x,
                y: point.y - 46,
                age: 0,
                lifetime: 0.7,
                color: award.multiplier > 1 ? UIColor(red: 1, green: 0.89, blue: 0.22, alpha: 1) : UIColor(red: 1, green: 0.72, blue: 0.2, alpha: 1),
                size: award.multiplierIncreased ? 30 : 25,
                tilt: perfectCatches.isMultiple(of: 2) ? -0.09 : 0.09
            ))
        }

        // A tile of the song's chart says its grade where the beat landed, so a
        // Good is read on the field and not only felt in the hand. The scripted
        // course keeps its own lesson words instead.
        if tile.noteTime != nil, quality == .good, !isLesson {
            appendLabel(FloatingLabel(
                text: "GOOD",
                x: point.x,
                y: point.y - 42,
                age: 0,
                lifetime: 0.55,
                color: UIColor(red: 0.27, green: 0.90, blue: 1, alpha: 1),
                size: 21,
                tilt: perfectCatches.isMultiple(of: 2) ? -0.06 : 0.06
            ))
        }

        if streakMilestone {
            floatingLabels.append(FloatingLabel(
                text: "STREAK \(perfectStreak)!",
                x: playSize.width / 2,
                y: playSize.height * 0.30,
                age: 0,
                lifetime: 1.2,
                color: UIColor(red: 1, green: 0.89, blue: 0.22, alpha: 1),
                size: 42,
                tilt: streakMilestones.isMultiple(of: 2) ? 0.06 : -0.06
            ))
            if floatingLabels.count > 6 {
                floatingLabels.removeFirst(floatingLabels.count - 6)
            }
        }

        if earnedShield {
            shieldFlashRemaining = 0.45
            floatingLabels.append(FloatingLabel(
                text: "SHIELD UP!",
                x: point.x,
                y: point.y - 74,
                age: 0,
                lifetime: 1.1,
                color: UIColor(red: 0.27, green: 0.90, blue: 1, alpha: 1),
                size: 30,
                tilt: -0.05
            ))
            if floatingLabels.count > 6 {
                floatingLabels.removeFirst(floatingLabels.count - 6)
            }
        }

        // A pattern stage is announced a few catches ahead: the lanes light up,
        // a PATTERN banner pops and a rising tone plays, so it is never a surprise.
        if GameRules.patternWarningBegins(atTilesCaught: tilesCaught) {
            patternWarningRemaining = GameRules.patternWarningSeconds
            floatingLabels.append(FloatingLabel(
                text: "PATTERN!",
                x: playSize.width / 2,
                y: playSize.height * 0.36,
                age: 0,
                lifetime: 1.1,
                color: UIColor(red: 1, green: 0.78, blue: 0.2, alpha: 1),
                size: 38,
                tilt: 0.05
            ))
            if floatingLabels.count > 6 {
                floatingLabels.removeFirst(floatingLabels.count - 6)
            }
            if soundEnabled {
                audio.play(.comboUp, volume: 0.6)
            }
        }

        // A pattern stage ends with a short gap before the plain tiles return, so
        // the player can reset. The gap is distance at the current speed: the
        // tiles already falling keep moving through it.
        if GameRules.patternStageEnds(atTilesCaught: tilesCaught) {
            distanceToNextSpawn += GameRules.fallSpeed(
                forTilesCaught: tilesCaught,
                beatsPerMinute: audio.beatsPerMinute,
                fieldHeight: playSize.height
            ) * GameRules.patternEndPauseSeconds
        }

        if GameRules.stageKind(forTilesCaught: tilesCaught) == .zigzag {
            // The orb has just glided across to this tile's lane: a ring of sparks
            // at the landing and a soft whoosh tell the player the move landed.
            let ringCount = DeviceProfile.shared.sparkCount(perfect: false)
            for index in 0..<ringCount {
                let angle = CGFloat(index) / CGFloat(ringCount) * 2 * .pi
                particles.append(CatchParticle(
                    x: point.x,
                    y: point.y,
                    velocityX: cos(angle) * 120,
                    velocityY: sin(angle) * 120,
                    age: 0,
                    lifetime: 0.32,
                    color: UIColor(red: 0.72, green: 0.35, blue: 1, alpha: 1)
                ))
            }
            if soundEnabled {
                audio.play(.leaf, volume: 0.5, vary: true)
            }
            if hapticsEnabled {
                haptics.play(.tileCatch)
            }
        }

        let speedingUp = GameRules.speedRampBegins(atTilesCaught: tilesCaught)
        if speedingUp {
            speedUpCues += 1
            floatingLabels.append(FloatingLabel(
                text: "SPEED UP!",
                x: playSize.width / 2,
                y: playSize.height * 0.42,
                age: 0,
                lifetime: 1.1,
                color: UIColor(red: 0.27, green: 0.90, blue: 1, alpha: 1),
                size: 38,
                tilt: -0.06
            ))
            if floatingLabels.count > 6 {
                floatingLabels.removeFirst(floatingLabels.count - 6)
            }
        }

        if soundEnabled {
            // The hit itself: the tile's own element at 0.7, which is the sound
            // of the contact and plays on every catch.
            audio.play(tile.element.catchEffect, volume: 0.7, vary: true)
            lastElementSoundTime = now
            if let semitone = tile.semitone {
                // A tile of the song's chart plays its own note in the song's
                // key: full on a Perfect with the contact's thump over it, and
                // quieter on a Good. A miss plays no note, so the melody has a
                // hole in it for that beat rather than a buzzer over it.
                audio.playTone(
                    frequency: GameRules.noteFrequency(
                        semitone: semitone,
                        keySemitones: audio.catchToneSemitones
                    ),
                    volume: quality == .perfect
                        ? GameRules.perfectNoteVolume
                        : GameRules.goodNoteVolume
                )
            } else if quality == .perfect,
               // The scripted course has no notes of its own, so its Perfects
               // still climb the tune's ladder.
               GameRules.shouldPlay(now: now, lastPlayed: lastCatchToneTime, minimumGap: GameRules.minimumCatchToneGap) {
                audio.playTone(
                    frequency: GameRules.perfectLadderFrequency(
                        step: perfectStreak - 1,
                        transposedBy: audio.catchToneSemitones
                    ),
                    volume: 0.55
                )
                lastCatchToneTime = now
            }
            if streakMilestone {
                // Every fifth Perfect in a row is brighter: the fanfare with the
                // chain's own chime over it, so the fifth is heard as the
                // chain's biggest note rather than as one more of the same.
                audio.play(.comboUp, volume: 0.7)
                audio.play(.perfect, volume: 0.7)
                lastPerfectChimeTime = now
            } else if award.multiplierIncreased || speedingUp || themeChanged || earnedShield {
                audio.play(.comboUp, volume: 0.5)
            } else if quality == .perfect,
                      GameRules.shouldPlay(now: now, lastPlayed: lastPerfectChimeTime, minimumGap: GameRules.minimumPerfectChimeGap) {
                audio.play(.perfect, volume: 0.22)
                lastPerfectChimeTime = now
            }
        }
        if hapticsEnabled {
            // One buzz per catch, the biggest thing that happened picking it:
            // a streak milestone or a fresh shield outranks the multiplier.
            haptics.play(GameRules.catchHaptic(
                quality: quality,
                levelUp: award.multiplierIncreased || speedingUp || streakMilestone || earnedShield,
                themeChanged: themeChanged
            ))
            // A chained Perfect earns one extra tap at 6, 12 and 20 in a row,
            // so a long chain is felt as well as heard.
            if quality == .perfect, GameRules.chainTapStrengths.contains(perfectStreak) {
                haptics.play(.chainTap)
            }
            // And the fifth in a row is the chain's biggest hit of all.
            if streakMilestone {
                haptics.play(.perfectChain)
            }
        }

        // The scripted course's last tile was the gold one: it is caught with a
        // flourish of its own, so a new player's first run ends on a reward.
        if tile.place?.isGold == true {
            playFirstCourseFlourish()
        }
    }

    /// A Perfect has landed: its lane washes in the look's accent and the whole
    /// screen nudges. The nudge grows with the length of the chain, so a long
    /// run of Perfects is felt harder than a short one, and neither ever holds
    /// the field or reaches the next tile.
    private func notePerfectFeedback(inLane lane: Int) {
        laneFlashes.append(LaneFlash(lane: lane, age: 0, color: theme.accent))
        // Reduce Motion takes the screen's nudge away and keeps the wash, which
        // says the chain landed without moving the field under it.
        guard !reduceMotion else { return }
        perfectNudgeRemaining = GameRules.perfectNudgeSeconds
        perfectNudgeStrength = GameRules.perfectNudgeStrength(forStreak: perfectStreak)
    }

    /// The flourish the scripted first course finishes on: a burst of gold from
    /// the orb and the finish's own chime, and the course then ends on its own
    /// when the field is clear. The words are the end panel's, so they are not
    /// said twice.
    private func playFirstCourseFlourish() {
        hasCompletedFirstCourse = true
        defaults.set(true, forKey: Self.firstCourseKey)
        // The course is finished, so the quiet assist starts over for the next
        // player who plays it, exactly as if it had never been used.
        firstRunMisses = 0
        defaults.set(0, forKey: Self.firstRunMissesKey)
        isFirstRunRetry = false
        let origin = CGPoint(x: playSize.width / 2, y: GameRules.ballY(fieldHeight: playSize.height))
        let count = DeviceProfile.shared.sparkCount(perfect: true)
        for _ in 0..<count {
            let angle = CGFloat.random(in: 0...(2 * .pi), using: &random)
            let velocity = CGFloat.random(in: 90...300, using: &random)
            particles.append(CatchParticle(
                x: origin.x,
                y: origin.y,
                velocityX: cos(angle) * velocity,
                velocityY: sin(angle) * velocity,
                age: 0,
                lifetime: CGFloat.random(in: 0.45...0.85, using: &random),
                color: Self.courseGold
            ))
        }
        floatingLabels.append(FloatingLabel(
            text: "GOLD!",
            x: playSize.width / 2,
            y: playSize.height * 0.34,
            age: 0,
            lifetime: 1.2,
            color: Self.courseGold,
            size: 38,
            tilt: 0.04
        ))
        if floatingLabels.count > 6 {
            floatingLabels.removeFirst(floatingLabels.count - 6)
        }
        if soundEnabled {
            audio.play(.comboUp, volume: 0.9)
            audio.play(.perfect, volume: 0.7)
        }
        if hapticsEnabled {
            haptics.play(.themeChange)
        }
    }

    /// Moves to the next look at a Perfect-catch milestone, with a callout and a
    /// flash. Returns true when the theme changed.
    private func advanceThemeIfNeeded() -> Bool {
        let slot = GameThemes.index(forPerfectCatches: perfectCatches)
        guard slot != themeSlot else { return false }
        themeSlot = slot
        let next = lookOrder[slot % lookOrder.count]
        themeIndex = next
        themeChanges += 1
        themeFlashRemaining = 0.35
        // The looks this run can still reach are decoded from the run's window,
        // so a theme change reads nothing off the device and paints no pixel.
        themeArt.prefetch(around: slot, looks: lookOrder, dropping: false)
        floatingLabels.append(FloatingLabel(
            text: GameThemes.all[next].name,
            x: playSize.width / 2,
            y: playSize.height * 0.36,
            age: 0,
            lifetime: 1.5,
            color: GameThemes.all[next].accent,
            size: 36,
            tilt: themeChanges.isMultiple(of: 2) ? 0.06 : -0.06
        ))
        if floatingLabels.count > 6 {
            floatingLabels.removeFirst(floatingLabels.count - 6)
        }
        return true
    }

    /// A miss before the first course is finished: the combo breaks, the pad is
    /// gone and the run carries on, so a new player is never thrown out in their
    /// opening seconds. The word is said at the ball, which is where the miss
    /// happened, with its own soft sound and tap.
    private func breakCombo(at point: CGPoint, now: TimeInterval) {
        combo.reset()
        multiplier = 1
        perfectStreak = 0
        comboGlow = 0
        perfectFlashRemaining = 0
        appendLabel(FloatingLabel(
            text: "MISS",
            x: point.x,
            y: point.y - 26,
            age: 0,
            lifetime: 0.6,
            color: UIColor(red: 1, green: 0.42, blue: 0.55, alpha: 1),
            size: 26,
            tilt: -0.05
        ))
        if hapticsEnabled {
            haptics.play(.miss)
        }
    }

    /// The shield takes a missed tile instead of the run: it burns out with a
    /// flash and a callout, and the tiles it swept past are cleared.
    private func breakShield(at now: TimeInterval, y: CGFloat) {
        shieldArmed = false
        shieldFlashRemaining = 0.5
        deathShakeRemaining = 0.18
        floatingLabels.append(FloatingLabel(
            text: "SAVED!",
            x: playSize.width / 2,
            y: y - 24,
            age: 0,
            lifetime: 1.1,
            color: UIColor(red: 0.27, green: 0.90, blue: 1, alpha: 1),
            size: 40,
            tilt: 0.05
        ))
        if floatingLabels.count > 6 {
            floatingLabels.removeFirst(floatingLabels.count - 6)
        }
        if soundEnabled {
            audio.play(.comboUp, volume: 0.6)
        }
        if hapticsEnabled {
            // The field shakes here, so the hand shakes with it.
            haptics.play(.shake)
        }
    }

    /// Starts the next run from the panel's own button, on the field it was last
    /// played on, so one tap is all a try again asks for. It is the same as
    /// touching the field, only reached without one.
    func restartRunFromPanel(now: TimeInterval) {
        guard phase == .gameOver,
              GameRules.canRestart(now: now, deathTime: lastDeathTime),
              playSize.width > 0 else { return }
        beginTouch(x: playSize.width / 2, size: playSize, now: now)
    }

    /// Makes the next run the first course again, from Settings: the lesson plays
    /// from its first tile, and Part Two stays unlocked. The quiet assist starts
    /// over with it, so the course is the one a new player meets.
    func replayFirstRun() {
        hasCompletedFirstCourse = false
        defaults.set(false, forKey: Self.firstCourseKey)
        playsFirstCourse = true
        firstRunMisses = 0
        defaults.set(0, forKey: Self.firstRunMissesKey)
        isFirstRunRetry = false
        isFirstCourseRun = false
    }

    /// The game-over panel's headline: a first run left short of its hits is not
    /// a loss, it is one more try; a finished course is its own words.
    var gameOverHeadline: String {
        if isFirstRunRetry { return "SO CLOSE — ONE MORE?" }
        return endReason?.rawValue ?? ""
    }

    /// True on a first run that was left short: the panel offers one large Try
    /// again, and nothing from Part Two is shown.
    var showsTryAgain: Bool { isFirstRunRetry }

    private func finish(with cause: GameEndCause, at now: TimeInterval) {
        guard phase == .running else { return }
        endReason = GameRules.endReason(for: cause)
        // The course has been played to its last pad: it is finished for good, so
        // the run after it is the game proper and no longer a lesson.
        if cause == .completedCourse {
            hasCompletedFirstCourse = true
            defaults.set(true, forKey: Self.firstCourseKey)
            firstRunMisses = 0
            defaults.set(0, forKey: Self.firstRunMissesKey)
            isPartTwoUnlocked = true
            defaults.set(true, forKey: Self.partTwoUnlockedKey)
        }
        // A first run left short of its hits is the try again: one more is
        // offered, and Part Two stays hidden. A first run that reaches them has
        // taught the game, and Part Two opens for good.
        if isFirstCourseRun, cause == .missedTile {
            if tilesCaught < GameRules.firstRunHitsToKeep {
                isFirstRunRetry = true
                firstRunMisses += 1
                defaults.set(firstRunMisses, forKey: Self.firstRunMissesKey)
            } else {
                isFirstRunRetry = false
                isPartTwoUnlocked = true
                defaults.set(true, forKey: Self.partTwoUnlockedKey)
            }
        }
        lastDeathTime = now
        lastFrameTime = now
        // A missed tile dims the field for a moment; the scripted course's own
        // finish and a run the player ended are quiet endings, so they get
        // neither.
        let isQuietFinish = cause == .completedCourse || cause == .endedRun
        deathFlashRemaining = cause == .missedTile ? CGFloat(GameRules.missDimSeconds) : 0
        deathShakeRemaining = 0
        isPaused = false
        pendingRound = nil
        revivePending = false
        reviveCountdownRemaining = 0
        phase = .gameOver
        multiplier = 1
        perfectStreak = 0
        shieldArmed = false
        combo.reset()
        // The field is finished: nothing is left of a Perfect's wash or the
        // nudge it gave, so the panel sits on a still field.
        laneFlashes.removeAll(keepingCapacity: true)
        perfectNudgeRemaining = 0
        perfectNudgeStrength = 0

        // A run revived once still counts as a single run played.
        if !runCounted {
            runCounted = true
            runsPlayed += 1
            defaults.set(runsPlayed, forKey: ReviewPrompt.runsKey)
            // The run is added to the day it ended on, which is what the card
            // the game opens with adds up. Nothing about a score changes: the
            // best score and the leaderboard are told as before.
            daily.record(score: score)
            daily.save(in: defaults)
        }
        if ReviewPrompt.shouldAsk(
            runsPlayed: runsPlayed,
            isNewBest: isNewBest,
            lastAskedVersion: defaults.string(forKey: ReviewPrompt.lastAskedVersionKey)
        ) {
            reviewPromptPending = true
        }

        audio.stopMusic(dramatic: !isQuietFinish)
        if soundEnabled, !isQuietFinish {
            audio.play(.gameOver, volume: 0.9)
        }
        if hapticsEnabled, !isQuietFinish {
            haptics.play(.gameOver)
        }
        scheduleComebackReminder()
    }

    /// Carries a run on after the game-over panel, once the player has watched
    /// the whole rewarded ad. The tile that ended the run is cleared and the
    /// run waits for the player's hand: nothing falls until they touch, and
    /// then a 3, 2, 1 countdown runs before play starts again; score, tiles
    /// caught and Perfects stay.
    func revive(at now: TimeInterval) {
        guard phase == .gameOver, !revivesUsed else { return }
        revivesUsed = true
        let radius = ballRadius(in: playSize)
        let ballY = GameRules.ballY(fieldHeight: playSize.height)
        tiles.removeAll {
            GameRules.hasMissedTile(tileTop: $0.top, ballY: ballY, ballRadius: radius)
        }
        endReason = nil
        lastFrameTime = now
        deathFlashRemaining = 0
        deathShakeRemaining = 0
        revivePending = true
        reviveCountdownRemaining = 0
        phase = .running
    }

    /// True once the revive ad is watched and the run waits for the player to
    /// put a hand back on the screen, so the countdown starts on their touch
    /// rather than behind the ad. Nothing falls while it waits.
    @Published private(set) var revivePending = false
    /// Seconds left of the revive's countdown, 3, 2, 1, before the run falls
    /// again: the same circle a round counts down in.
    @Published private(set) var reviveCountdownRemaining: Double = 0
    static let reviveCountdownSeconds: Double = 3

    /// Records that the rating prompt was shown, so the game asks at most once
    /// per version.
    func noteReviewPromptShown() {
        reviewPromptPending = false
        defaults.set(ReviewPrompt.appVersion, forKey: ReviewPrompt.lastAskedVersionKey)
    }

    private func updateVisualEffects(delta: CGFloat) {
        deathFlashRemaining = max(0, deathFlashRemaining - delta)
        deathShakeRemaining = max(0, deathShakeRemaining - delta)
        roundShakeRemaining = max(0, roundShakeRemaining - delta)
        percentileMarkRemaining = max(0, percentileMarkRemaining - CGFloat(delta))
        if percentileMarkRemaining == 0 {
            percentileMark = nil
        }
        perfectFlashRemaining = max(0, perfectFlashRemaining - delta)
        themeFlashRemaining = max(0, themeFlashRemaining - delta)
        patternWarningRemaining = max(0, patternWarningRemaining - delta)
        // The tiles answering a hit, and the rings Perfects throw off, live for
        // the moment they were made for and are gone.
        for index in catchFlashes.indices {
            catchFlashes[index].age += delta
        }
        catchFlashes.removeAll { $0.age >= GameRules.hitPopSeconds }
        for index in rings.indices {
            rings[index].age += delta
        }
        rings.removeAll { $0.age >= GameRules.perfectRingSeconds }
        // The lanes a Perfect washed, and the screen's nudge, are gone in the
        // moment they were made for.
        for index in laneFlashes.indices {
            laneFlashes[index].age += delta
        }
        laneFlashes.removeAll { $0.age >= GameRules.laneFlashSeconds }
        perfectNudgeRemaining = max(0, perfectNudgeRemaining - delta)
        shieldFlashRemaining = max(0, shieldFlashRemaining - delta)
        let glowTarget: CGFloat = phase == .running ? min(1, CGFloat(multiplier - 1) / 2) : 0
        comboGlow += (glowTarget - comboGlow) * min(1, delta * 6)

        for index in floatingLabels.indices {
            floatingLabels[index].age += delta
            floatingLabels[index].y -= 52 * delta
        }
        floatingLabels.removeAll { $0.age >= $0.lifetime }

        for index in ballTrail.indices {
            ballTrail[index].age += delta
        }
        ballTrail.removeAll { $0.age >= 0.20 }

        for index in particles.indices {
            particles[index].age += delta
            particles[index].x += particles[index].velocityX * delta
            particles[index].y += particles[index].velocityY * delta
            particles[index].velocityY += 210 * delta
        }
        particles.removeAll { $0.age >= $0.lifetime }

        for index in fragments.indices {
            fragments[index].age += delta
            fragments[index].x += fragments[index].velocityX * delta
            fragments[index].y += fragments[index].velocityY * delta
            fragments[index].velocityY += 1500 * delta
            fragments[index].angle += fragments[index].spin * delta
        }
        fragments.removeAll { $0.age >= $0.lifetime }
    }

    private func updateBallTrail(from previousX: CGFloat, to currentX: CGFloat) {
        let distance = currentX - previousX
        guard abs(distance) >= 2 else { return }

        let count = min(max(1, Int(abs(distance) / 6)), 16)
        for step in 1...count {
            let fraction = CGFloat(step) / CGFloat(count)
            ballTrail.append(BallTrailPoint(x: previousX + distance * fraction, age: 0))
        }
        if ballTrail.count > 36 {
            ballTrail.removeFirst(ballTrail.count - 36)
        }
    }

    /// The trail glows by drawing a wide ring under a bright dot. Setting a
    /// blurred shadow per point costs a layer per point per frame, which is the
    /// kind of thing that drops frames at 120 Hz — and a colour per point is
    /// another allocation per point, so the alpha is set instead.
    private func drawBallTrail(y: CGFloat, radius: CGFloat, in context: CGContext) {
        guard !ballTrail.isEmpty else { return }
        context.saveGState()
        context.setFillColor(UIColor(red: 0.72, green: 0.35, blue: 1, alpha: 1).cgColor)
        for point in ballTrail {
            let progress = min(1, point.age / 0.20)
            let dotRadius = radius * (0.34 - 0.12 * progress)
            let halo = dotRadius * 2.2
            let alpha = 0.16 * (1 - progress)
            context.setAlpha(alpha * 0.45)
            context.fillEllipse(in: CGRect(x: point.x - halo, y: y - halo, width: halo * 2, height: halo * 2))
        }
        context.setFillColor(UIColor(red: 0.86, green: 0.62, blue: 1, alpha: 1).cgColor)
        for point in ballTrail {
            let progress = min(1, point.age / 0.20)
            let dotRadius = radius * (0.34 - 0.12 * progress)
            let alpha = 0.16 * (1 - progress)
            context.setAlpha(min(1, alpha * 1.6))
            context.fillEllipse(in: CGRect(
                x: point.x - dotRadius,
                y: y - dotRadius,
                width: dotRadius * 2,
                height: dotRadius * 2
            ))
        }
        context.restoreGState()
    }

    /// How the edge frame should look right now: the look's own accent at rest,
    /// the combo's heat when it climbs, red as a run dies, and a flare on every
    /// Perfect and every new look.
    private func beamStyle(at now: TimeInterval) -> EdgeBeam.Style {
        let flash = min(1, perfectFlashRemaining / 0.22)
        let pop = min(1, themeFlashRemaining / 0.35)
        let dying = min(1, deathFlashRemaining / 0.30)
        let combo = min(1, max(0, comboGlow))
        switch phase {
        case .ready:
            return EdgeBeam.Style(
                accent: theme.accent,
                multiplier: 1,
                intensity: 0.18,
                beatsPerMinute: audio.beatsPerMinute
            )
        case .running:
            return EdgeBeam.Style(
                accent: theme.accent,
                multiplier: multiplier,
                intensity: min(1, 0.20 + 0.46 * combo + 0.55 * flash + 0.45 * pop),
                beatsPerMinute: audio.beatsPerMinute
            )
        case .gameOver:
            return EdgeBeam.Style(
                accent: dying > 0 ? UIColor(hex: 0xFF3355) : theme.accent,
                multiplier: 1,
                intensity: min(1, 0.16 + 0.90 * dying),
                beatsPerMinute: audio.beatsPerMinute
            )
        }
    }

    /// Callouts are cartoon stickers: the game face, filled in colour over a thick
    /// dark outline and a hard drop shadow, tilted a little.
    private func drawFloatingLabels(in context: CGContext) {
        guard !floatingLabels.isEmpty else { return }
        UIGraphicsPushContext(context)
        for label in floatingLabels {
            let progress = label.age / label.lifetime
            let pop = progress < 0.18 ? 0.7 + 0.3 * (progress / 0.18) * 1.15 : 1.0
            let alpha = progress < 0.6 ? 1 : max(0, 1 - (progress - 0.6) / 0.4)
            let font = GameFonts.uiFont(size: label.size * pop)
            let ink = UIColor(red: 0.09, green: 0.02, blue: 0.19, alpha: alpha)
            let outline: [NSAttributedString.Key: Any] = [
                .font: font,
                .kern: 1.5,
                .foregroundColor: ink,
                .strokeColor: ink,
                .strokeWidth: 26
            ]
            let glow = NSShadow()
            glow.shadowColor = label.color.withAlphaComponent(0.85 * alpha)
            glow.shadowBlurRadius = 6
            glow.shadowOffset = .zero
            let fill: [NSAttributedString.Key: Any] = [
                .font: font,
                .kern: 1.5,
                .foregroundColor: label.color.withAlphaComponent(alpha),
                .shadow: glow
            ]
            let text = label.text as NSString
            // Measuring the string is the expensive half of drawing a callout;
            // its pop only needs a handful of distinct sizes.
            let measureKey = "\(label.text)|\(Int((label.size * pop).rounded()))"
            let textSize: CGSize
            if let measured = labelSizes[measureKey] {
                textSize = measured
            } else {
                textSize = text.size(withAttributes: fill)
                if labelSizes.count > 200 { labelSizes.removeAll(keepingCapacity: true) }
                labelSizes[measureKey] = textSize
            }
            let origin = CGPoint(x: -textSize.width / 2, y: -textSize.height / 2)
            let depth = max(3, label.size * 0.13)

            context.saveGState()
            context.translateBy(x: label.x, y: label.y)
            context.rotate(by: label.tilt)
            text.draw(at: CGPoint(x: origin.x, y: origin.y + depth), withAttributes: outline)
            text.draw(at: origin, withAttributes: outline)
            text.draw(at: origin, withAttributes: fill)
            context.restoreGState()
        }
        UIGraphicsPopContext()
    }

    private func ballRadius(in size: CGSize) -> CGFloat {
        GameRules.ballRadius(fieldWidth: size.width)
    }

    private static func randomSeed() -> UInt64 {
        var generator = SystemRandomNumberGenerator()
        return UInt64.random(in: .min ... .max, using: &generator)
    }

    private func draw(tile: FallingTile, laneWidth: CGFloat, tileHeight: CGFloat, fieldWidth: CGFloat, in context: CGContext) {
        let rect = rect(for: tile, laneWidth: laneWidth, tileHeight: tileHeight, fieldWidth: fieldWidth)
        drawTileBody(tile, in: rect, context: context)
        // The marks a placed tile carries go over the art: the gold of the
        // course's last tile and the bright middle that teaches a centre hit.
        guard let place = tile.place else { return }
        if place.isGold {
            context.saveGState()
            context.setStrokeColor(Self.courseGold.cgColor)
            context.setLineWidth(4)
            let radius = min(18, rect.width * 0.20)
            context.addPath(CGPath(roundedRect: rect.insetBy(dx: 2, dy: 2), cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.strokePath()
            context.restoreGState()
        }
        if place.hasCentreStripe {
            let stripe = CGRect(
                x: rect.midX - rect.width * 0.09,
                y: rect.minY + rect.height * 0.12,
                width: rect.width * 0.18,
                height: rect.height * 0.76
            )
            // The stripe is bright while it teaches the centre, and a hint from
            // then on: once the lesson has been said, it fades to a share of it.
            context.saveGState()
            context.setFillColor(UIColor.white.withAlphaComponent(
                hasLearnedCentre ? GameRules.taughtStripeAlpha : GameRules.lessonStripeAlpha
            ).cgColor)
            let radius = min(6, stripe.width / 2)
            context.addPath(CGPath(roundedRect: stripe, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
            context.restoreGState()
            // The lesson tile says what it is teaching, on the tile, until it is
            // caught: a loaded course says it once more and then never again.
            if !hasLearnedCentre, let lines = Self.hitCentreLines {
                UIGraphicsPushContext(context)
                let lineHeight = lines.lineHeight
                for (index, line) in lines.lines.enumerated() {
                    let size = line.size()
                    line.draw(at: CGPoint(
                        x: rect.midX - size.width / 2,
                        y: rect.midY - lineHeight * CGFloat(index) + (lineHeight - size.height) / 2
                    ))
                }
                UIGraphicsPopContext()
            }
        }
    }

    /// "HIT THE" over "CENTRE" as it is drawn on a lesson tile, with its font,
    /// made once: a lesson tile crosses the field in seconds, and measuring its
    /// caption on every frame would be work for nothing.
    private static let hitCentreLines: (lines: [NSAttributedString], lineHeight: CGFloat)? = {
        let font = GameFonts.uiFont(size: 15)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let lineHeight = ("HIT THE" as NSString)
            .size(withAttributes: [.font: font]).height
        let lines = ["HIT THE", "CENTRE"].map { text in
            NSAttributedString(string: text, attributes: [
                .font: font,
                .kern: 1.2,
                .foregroundColor: UIColor.white,
                .paragraphStyle: paragraph,
            ])
        }
        return (lines, lineHeight * 1.1)
    }()


    /// A pad is a solid slab the ball lands on and breaks: a bright top
    /// face, a darker front edge under it giving it thickness, and a centre
    /// mark where a Perfect lands. Drawn with flat fills only — no shadow
    /// blur, no per-frame gradient — because a blurred shadow and a fresh
    /// gradient per pad per frame is what made the field lag.
    private func drawTileBody(_ tile: FallingTile, in rect: CGRect, context: CGContext) {
        let look = GameThemes.theme(at: tile.theme)
        let colours = look?.tileColors ?? []
        let paint = colours.indices.contains(tile.element.rawValue)
            ? colours[tile.element.rawValue]
            : tile.element.color
        let deep = look?.laneLine ?? UIColor(red: 0.10, green: 0.07, blue: 0.20, alpha: 1)
        // The pad lights up on the beat it lands on, so the pulse is the music's.
        let beat = phase == .running ? bounce : 0.5
        let light = 0.45 + 0.55 * (1 - beat)
        let radius = min(12, rect.height * 0.30)
        // The front edge: the slab's thickness, below the top face.
        let edgeHeight = max(7, rect.height * 0.34)
        let topRect = CGRect(
            x: rect.minX, y: rect.minY,
            width: rect.width, height: rect.height - edgeHeight * 0.55
        )
        let edgeRect = CGRect(
            x: rect.minX, y: topRect.maxY - radius * 0.4,
            width: rect.width, height: rect.maxY - topRect.maxY + radius * 0.4
        )

        context.saveGState()
        // Cheap glow: one wider translucent slab under the pad, no blur.
        context.setFillColor(paint.withAlphaComponent(0.20 + 0.18 * light).cgColor)
        context.addPath(CGPath(
            roundedRect: rect.insetBy(dx: -5, dy: -4),
            cornerWidth: radius + 5, cornerHeight: radius + 5, transform: nil
        ))
        context.fillPath()
        // Front edge first, darker, so the top face sits on it.
        context.setFillColor(deep.cgColor)
        context.addPath(CGPath(
            roundedRect: edgeRect, cornerWidth: radius, cornerHeight: radius, transform: nil
        ))
        context.fillPath()
        context.setFillColor(paint.withAlphaComponent(0.55).cgColor)
        context.addPath(CGPath(
            roundedRect: edgeRect, cornerWidth: radius, cornerHeight: radius, transform: nil
        ))
        context.fillPath()
        // Top face.
        context.setFillColor(paint.withAlphaComponent(0.96).cgColor)
        context.addPath(CGPath(
            roundedRect: topRect, cornerWidth: radius, cornerHeight: radius, transform: nil
        ))
        context.fillPath()
        // A lighter sheen across the top half of the face.
        context.setFillColor(UIColor.white.withAlphaComponent(0.10 + 0.14 * light).cgColor)
        context.addPath(CGPath(
            roundedRect: CGRect(
                x: topRect.minX, y: topRect.minY,
                width: topRect.width, height: topRect.height * 0.52
            ),
            cornerWidth: radius, cornerHeight: radius, transform: nil
        ))
        context.fillPath()
        // Top edge catches the light.
        context.setStrokeColor(UIColor.white.withAlphaComponent(0.40 + 0.45 * light).cgColor)
        context.setLineWidth(2.5)
        context.beginPath()
        context.move(to: CGPoint(x: topRect.minX + radius, y: topRect.minY + 2))
        context.addLine(to: CGPoint(x: topRect.maxX - radius, y: topRect.minY + 2))
        context.strokePath()
        // Centre mark: where a Perfect lands.
        let markWidth = max(12, rect.width * 0.22)
        let markHeight = max(5, topRect.height * 0.44)
        context.setFillColor(UIColor.white.withAlphaComponent(0.18 + 0.44 * light).cgColor)
        context.fillEllipse(in: CGRect(
            x: rect.midX - markWidth / 2,
            y: topRect.midY - markHeight / 2,
            width: markWidth,
            height: markHeight
        ))
        // Crisp outline last.
        context.setStrokeColor(paint.withAlphaComponent(0.65 + 0.35 * light).cgColor)
        context.setLineWidth(2)
        context.addPath(CGPath(
            roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil
        ))
        context.strokePath()
        context.restoreGState()
    }

    /// The gold of the course's last tile: the tone the start screen's trophy
    /// and the score wear, so the finish reads as a reward.
    private static let courseGold = UIColor(red: 1, green: 0.82, blue: 0.20, alpha: 1)

    /// The tile that was struck, cracking from the impact point and
    /// breaking apart: first the slab is still there, split by dark crack
    /// lines running out of where the ball hit it and flashing white, then
    /// it is gone and only its flying fragments (drawFragments) remain.
    /// A Perfect cracks it harder and wider than a Good.
    private func drawCatchFlashes(in context: CGContext) {
        guard !catchFlashes.isEmpty else { return }
        for flash in catchFlashes {
            let progress = min(1, flash.age / GameRules.hitPopSeconds)
            let alpha = max(0, 1 - progress)
            guard alpha > 0.01 else { continue }
            let rect = flash.rect
            let radius = min(12, rect.height * 0.30)
            context.saveGState()
            // The slab, in its own colour, fading as it comes apart and
            // sinking a little under the blow.
            let sunk = rect.offsetBy(dx: 0, dy: progress * 7)
            context.setFillColor(flash.color.withAlphaComponent(0.95 * alpha).cgColor)
            context.addPath(CGPath(
                roundedRect: sunk, cornerWidth: radius, cornerHeight: radius, transform: nil
            ))
            context.fillPath()
            // White impact flash, strongest in the first frames.
            let flashAlpha = max(0, 1 - flash.age / GameRules.hitFlashSeconds) * 0.85
            if flashAlpha > 0.01 {
                context.setFillColor(UIColor.white.withAlphaComponent(flashAlpha).cgColor)
                context.addPath(CGPath(
                    roundedRect: sunk, cornerWidth: radius, cornerHeight: radius, transform: nil
                ))
                context.fillPath()
            }
            // Crack lines radiating from the impact point, growing across
            // the slab as it breaks. Fixed spokes (no randomness in draw,
            // so the cracks never flicker between frames).
            let spokes: [CGFloat] = flash.quality == .perfect
                ? [-2.9, -2.2, -1.5, -0.8, -0.25, 0.35, 0.95, 1.6, 2.3, 2.95]
                : [-2.6, -1.7, -0.9, -0.2, 0.6, 1.4, 2.2, 3.0]
            let reach = (0.25 + 0.75 * progress) * rect.width * 0.62
            context.setStrokeColor(UIColor(red: 0.08, green: 0.03, blue: 0.16, alpha: 0.9 * alpha).cgColor)
            context.setLineWidth(flash.quality == .perfect ? 2.6 : 2.0)
            context.setLineCap(.round)
            for (index, angle) in spokes.enumerated() {
                let length = reach * (index.isMultiple(of: 2) ? 1 : 0.62)
                let midX = flash.impact.x + cos(angle) * length * 0.55
                let midY = flash.impact.y + sin(angle) * length * 0.30
                context.beginPath()
                context.move(to: flash.impact)
                context.addLine(to: CGPoint(x: midX, y: midY))
                context.addLine(to: CGPoint(
                    x: flash.impact.x + cos(angle + 0.22) * length,
                    y: flash.impact.y + sin(angle + 0.22) * length * 0.42
                ))
                context.strokePath()
            }
            context.restoreGState()
        }
    }

    /// The solid chunks of shattered pads, tumbling and falling. Flat
    /// fills, no blur: a dozen small rects is cheap at any frame rate.
    private func drawFragments(in context: CGContext) {
        guard !fragments.isEmpty else { return }
        context.saveGState()
        for fragment in fragments {
            let progress = fragment.age / fragment.lifetime
            let alpha = max(0, 1 - progress * progress)
            guard alpha > 0.01 else { continue }
            context.saveGState()
            context.translateBy(x: fragment.x, y: fragment.y)
            context.rotate(by: fragment.angle)
            context.setFillColor(fragment.color.withAlphaComponent(alpha).cgColor)
            context.fill(CGRect(
                x: -fragment.width / 2, y: -fragment.height / 2,
                width: fragment.width, height: fragment.height
            ))
            context.setFillColor(UIColor.white.withAlphaComponent(0.35 * alpha).cgColor)
            context.fill(CGRect(
                x: -fragment.width / 2, y: -fragment.height / 2,
                width: fragment.width, height: fragment.height * 0.4
            ))
            context.restoreGState()
        }
        context.restoreGState()
    }

    /// A lane a Perfect landed in, washing in the look's own accent and fading
    /// away: the wash falls off either side of the lane, so it reads as light on
    /// the field rather than as a band drawn across it.
    private func drawLaneFlashes(laneWidth: CGFloat, fieldHeight: CGFloat, in context: CGContext) {
        guard !laneFlashes.isEmpty else { return }
        for flash in laneFlashes {
            let progress = min(1, flash.age / GameRules.laneFlashSeconds)
            let alpha = GameRules.laneFlashAlpha * (1 - progress)
            guard alpha > 0.01 else { continue }
            let laneX = CGFloat(flash.lane) * laneWidth
            let colors = [
                flash.color.withAlphaComponent(0).cgColor,
                flash.color.withAlphaComponent(alpha).cgColor,
                flash.color.withAlphaComponent(0).cgColor,
            ] as CFArray
            guard let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0, 0.5, 1]
            ) else { continue }
            context.saveGState()
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: laneX, y: 0),
                end: CGPoint(x: laneX + laneWidth, y: 0),
                options: []
            )
            context.restoreGState()
        }
    }

    /// The ring a Perfect throws off: it grows out of the catch point over
    /// 300 ms and fades as it goes.
    private func drawPerfectRings(in context: CGContext) {
        guard !reduceMotion, !rings.isEmpty, playSize.width > 0 else { return }
        for ring in rings {
            let progress = min(1, ring.age / GameRules.perfectRingSeconds)
            let units = GameRules.perfectRingStartUnits
                + (GameRules.perfectRingEndUnits - GameRules.perfectRingStartUnits) * progress
            let ringRadius = units / 100 * playSize.width
            let alpha = (1 - progress) * 0.85
            guard alpha > 0.01 else { continue }
            context.saveGState()
            context.setStrokeColor(UIColor(red: 1, green: 0.78, blue: 0.24, alpha: alpha).cgColor)
            context.setLineWidth(3)
            context.strokeEllipse(in: CGRect(
                x: ring.x - ringRadius,
                y: ring.y - ringRadius,
                width: ringRadius * 2,
                height: ringRadius * 2
            ))
            context.restoreGState()
        }
    }

    /// A cyan ring around the orb while its save is armed, breathing gently so
    /// it reads as a shield and not as another glow.
    private func drawShield(x: CGFloat, y: CGFloat, radius: CGFloat, now: TimeInterval, in context: CGContext) {
        let breathe = 1 + 0.05 * sin(now * 3.4)
        let ringRadius = radius * 1.55 * breathe
        let ring = CGRect(x: x - ringRadius, y: y - ringRadius, width: ringRadius * 2, height: ringRadius * 2)

        context.saveGState()
        context.setStrokeColor(UIColor(red: 0.62, green: 1, blue: 1, alpha: 0.92).cgColor)
        context.setLineWidth(3)
        context.strokeEllipse(in: ring)
        context.setLineWidth(1)
        context.setStrokeColor(UIColor(red: 1, green: 1, blue: 1, alpha: 0.55).cgColor)
        context.strokeEllipse(in: ring.insetBy(dx: 2.4, dy: 2.4))
        context.restoreGState()
    }

    /// The screen's scale, handed over by the canvas: the main screen is
    /// ambiguous on a device with two displays, so it is never asked for.
    var displayScale: CGFloat = 3

    /// The orb, drawn once at the current size and then only ever blitted: its
    /// two gradients and its glow would otherwise be rebuilt every frame.
    private func orbImage(radius: CGFloat) -> UIImage {
        if let orbSprite, abs(orbSpriteRadius - radius) < 0.5 { return orbSprite }
        let halo = radius * 0.9
        let side = (radius + halo) * 2
        let format = UIGraphicsImageRendererFormat()
        format.scale = displayScale
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { rendererContext in
            let context = rendererContext.cgContext
            let center = CGPoint(x: side / 2, y: side / 2)
            let bounds = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            context.saveGState()
            context.setShadow(offset: .zero, blur: 24, color: UIColor.systemPurple.withAlphaComponent(0.95).cgColor)
            context.setFillColor(UIColor(red: 0.57, green: 0.16, blue: 0.91, alpha: 1).cgColor)
            context.fillEllipse(in: bounds)
            context.setShadow(offset: .zero, blur: 0, color: nil)

            let colors = [
                UIColor(red: 1, green: 0.88, blue: 1, alpha: 1).cgColor,
                UIColor(red: 0.79, green: 0.42, blue: 1, alpha: 1).cgColor,
                UIColor(red: 0.29, green: 0.035, blue: 0.54, alpha: 1).cgColor
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.44, 1]) {
                context.saveGState()
                context.addEllipse(in: bounds)
                context.clip()
                context.drawRadialGradient(
                    gradient,
                    startCenter: CGPoint(x: center.x - radius * 0.24, y: center.y - radius * 0.28),
                    startRadius: 0,
                    endCenter: center,
                    endRadius: radius * 1.2,
                    options: [.drawsAfterEndLocation]
                )
                context.restoreGState()
            }

            context.setStrokeColor(UIColor(red: 1, green: 0.82, blue: 1, alpha: 0.95).cgColor)
            context.setLineWidth(1.7)
            context.strokeEllipse(in: bounds.insetBy(dx: 0.8, dy: 0.8))
            context.restoreGState()
        }
        orbSprite = image
        orbSpriteRadius = radius
        return image
    }

    private func drawBall(x: CGFloat, y: CGFloat, radius: CGFloat, squash: CGFloat = 1, in context: CGContext) {
        let image = orbImage(radius: radius)
        let side = image.size.width
        // The ball stretches as it rises and squashes as it lands, so the beat is
        // seen even with the sound off.
        let height = side * squash
        // Only a little wider as it squashes: full volume compensation
        // (side / squash) is what flattened the ball into an ellipse.
        let width = side * (1 + (1 - squash) * 0.5)
        UIGraphicsPushContext(context)
        image.draw(in: CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height))
        UIGraphicsPopContext()
    }

    /// The sparks fade by alpha, not by another colour for every spark: a burst
    /// is thirty of them and they all move at once.
    private func drawParticles(in context: CGContext) {
        guard !particles.isEmpty else { return }
        context.saveGState()
        for particle in particles {
            let progress = particle.age / particle.lifetime
            let fade = max(0, 1 - progress)
            let core = max(0.8, 2.6 * fade)
            let halo = core * 2.6
            context.setFillColor(particle.color.cgColor)
            context.setAlpha(fade * 0.20)
            context.fillEllipse(in: CGRect(
                x: particle.x - halo,
                y: particle.y - halo,
                width: halo * 2,
                height: halo * 2
            ))
            context.setAlpha(fade)
            context.fillEllipse(in: CGRect(
                x: particle.x - core,
                y: particle.y - core,
                width: core * 2,
                height: core * 2
            ))
        }
        context.restoreGState()
    }
}

enum GamePhase: Equatable {
    case ready
    case running
    case gameOver
}
