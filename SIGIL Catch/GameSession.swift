import AVFoundation
import SwiftUI
import UIKit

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
    /// Points per second it floats up.
    var rise: CGFloat = 52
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
    @Published private(set) var soundEnabled: Bool
    @Published private(set) var hapticsEnabled: Bool
    @Published private(set) var musicEnabled: Bool
    @Published private(set) var multiplier = 1
    @Published private(set) var perfectStreak = 0
    /// True once this run beats the best score it started with.
    @Published private(set) var isNewBest = false
    /// Index into `GameThemes.all`: the tile texture and background on screen.
    /// Always the newest look the player has unlocked with lifetime Perfects;
    /// it stays put between runs and only moves when a new look is earned.
    @Published private(set) var themeIndex = 0
    /// Perfect catches over every run, saved. Unlocks the looks.
    @Published private(set) var lifetimePerfects: Int
    /// Looks unlocked during this run (usually 0, sometimes 1).
    @Published private(set) var looksUnlockedThisRun = 0
    /// The best score when this run started.
    private var bestAtRunStart = 0
    /// Tiles caught this run. Difficulty and the catch tune follow this, not the
    /// score, so Perfect bonuses do not speed the tiles up.
    private(set) var tilesCaught = 0
    private(set) var perfectCatches = 0
    /// "SPEED UP" cues shown this run, one as each faster stage starts ramping in.
    private(set) var speedUpCues = 0

    /// Best score in 60-per-tile points. The old key held single points.
    private static let bestKey = "sigil-catch-best-v2"
    private static let legacyBestKey = "sigil-catch-best"
    private static let soundKey = "sigil-catch-sound-enabled"
    private static let hapticsKey = "sigil-catch-haptics-enabled"
    private static let musicKey = "sigil-catch-music-enabled"
    private static let lifetimePerfectsKey = "sigil-catch-lifetime-perfects"

    private let audio = GameAudio()
    private var combo = ComboTracker()
    private var floatingLabels: [FloatingLabel] = []
    private var comboGlow: CGFloat = 0
    private var perfectFlashRemaining: CGFloat = 0
    private var lastElementSoundTime: TimeInterval?
    private var lastPerfectChimeTime: TimeInterval?
    private var lastCatchToneTime: TimeInterval?
    private let haptics: HapticPlaying
    private let themeArt = ThemeArt()
    private var themeFlashRemaining: CGFloat = 0
    private var tiles: [FallingTile] = []
    private var particles: [CatchParticle] = []
    private var random = SeedableRandomNumberGenerator(seed: 1)
    private(set) var currentRunSeed: UInt64?
    private var nextTileID: UInt64 = 0
    private var previousLane: Int?
    private var distanceToNextSpawn: CGFloat = 0
    private var lastFrameTime: TimeInterval?
    private var lastDeathTime: TimeInterval?
    private var playSize = CGSize.zero
    private(set) var ballX: CGFloat = 0
    private var targetBallX: CGFloat = 0
    private var ballTrail: [BallTrailPoint] = []
    private var deathFlashRemaining: CGFloat = 0
    private var deathShakeRemaining: CGFloat = 0

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, haptics: HapticPlaying? = nil) {
        self.defaults = defaults
        self.haptics = haptics ?? GameHaptics()
        if defaults.object(forKey: Self.bestKey) == nil {
            let migrated = GameRules.migratedBestScore(legacyBest: defaults.integer(forKey: Self.legacyBestKey))
            defaults.set(migrated, forKey: Self.bestKey)
        }
        bestScore = defaults.integer(forKey: Self.bestKey)
        soundEnabled = defaults.object(forKey: Self.soundKey) as? Bool ?? true
        hapticsEnabled = defaults.object(forKey: Self.hapticsKey) as? Bool ?? true
        musicEnabled = defaults.object(forKey: Self.musicKey) as? Bool ?? true
        lifetimePerfects = max(0, defaults.integer(forKey: Self.lifetimePerfectsKey))
        themeIndex = GameThemes.unlockedIndex(forPerfects: lifetimePerfects)
    }

    /// The next look still to earn and the Perfects it needs, for the HUD.
    var nextUnlock: (theme: GameTheme, remaining: Int)? {
        GameThemes.nextUnlock(afterPerfects: lifetimePerfects).map { (GameThemes.all[$0.index], $0.remaining) }
    }

    /// The speaker button mutes everything, music included.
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

    var theme: GameTheme { GameThemes.all[themeIndex] }

    /// A touch on the play field.
    /// - On the start screen it starts a run.
    /// - While running it takes back control of the orb (no restart).
    /// - On the game-over screen it only returns to the start screen, once the
    ///   short restart delay has passed; the next hold there starts the run.
    func beginTouch(x: CGFloat, size: CGSize, now: TimeInterval, seed: UInt64? = nil) {
        guard phase != .running, GameRules.canRestart(now: now, deathTime: lastDeathTime) else { return }
        if phase == .gameOver {
            returnToStart(now: now)
            return
        }
        guard size.width > 0, size.height > 0 else { return }

        playSize = size
        score = 0
        tilesCaught = 0
        perfectCatches = 0
        speedUpCues = 0
        bestAtRunStart = bestScore
        isNewBest = false
        looksUnlockedThisRun = 0
        themeFlashRemaining = 0
        preloadThemeArt()
        lastElementSoundTime = nil
        lastPerfectChimeTime = nil
        lastCatchToneTime = nil
        combo.reset()
        multiplier = 1
        perfectStreak = 0
        comboGlow = 0
        floatingLabels.removeAll(keepingCapacity: true)
        endReason = nil
        tiles.removeAll(keepingCapacity: true)
        particles.removeAll(keepingCapacity: true)
        ballTrail.removeAll(keepingCapacity: true)
        nextTileID = 0
        previousLane = nil
        let runSeed = seed ?? Self.randomSeed()
        currentRunSeed = runSeed
        random = SeedableRandomNumberGenerator(seed: runSeed)

        let radius = ballRadius(in: size)
        ballX = min(max(x, radius), size.width - radius)
        targetBallX = ballX
        let height = GameRules.tileHeight(laneWidth: size.width / CGFloat(GameRules.laneCount), screenHeight: size.height)
        spawnTile(top: -height, in: size)
        distanceToNextSpawn = height * GameRules.spawnGapMultiplier(forTilesCaught: 0)
        lastFrameTime = now
        if hapticsEnabled {
            haptics.prepare()
        }
        phase = .running
        if musicAllowed {
            audio.startMusic(mix: currentMusicMix)
        }
    }

    func moveTouch(x: CGFloat, size: CGSize) {
        guard phase == .running else { return }
        playSize = size
        let radius = ballRadius(in: size)
        targetBallX = min(max(x, radius), size.width - radius)
    }

    /// Called when the finger leaves the screen. Lifting no longer ends the run:
    /// the ball finishes gliding to where the finger last was and stays there,
    /// tiles keep falling, and the run ends only when a tile is missed.
    /// Touching the screen again takes control of the ball from that spot.
    func endTouch(now: TimeInterval) {}

    func update(at now: TimeInterval, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        playSize = size

        let dt = lastFrameTime.map { GameRules.frameDelta(previousTime: $0, currentTime: now) } ?? 0
        lastFrameTime = now
        updateVisualEffects(delta: CGFloat(dt))
        audio.update(delta: dt)

        guard phase == .running else { return }

        let delta = CGFloat(dt)
        let previousBallX = ballX
        ballX = GameRules.easedPosition(current: ballX, target: targetBallX, delta: delta)
        updateBallTrail(from: previousBallX, to: ballX)

        let laneWidth = size.width / CGFloat(GameRules.laneCount)
        let tileHeight = GameRules.tileHeight(laneWidth: laneWidth, screenHeight: size.height)
        let ballY = GameRules.ballY(fieldHeight: size.height)
        let radius = ballRadius(in: size)
        let speed = GameRules.fallSpeed(forTilesCaught: tilesCaught)
        let travel = speed * delta

        for index in tiles.indices {
            tiles[index].top += travel
        }

        distanceToNextSpawn -= travel
        while distanceToNextSpawn <= 0 {
            let pairOffset = spawnTile(top: -tileHeight, in: size)
            distanceToNextSpawn += tileHeight * GameRules.spawnGapMultiplier(forTilesCaught: tilesCaught) + pairOffset
        }

        let catchRadius = radius * 1.08
        var caughtIDs = Set<UInt64>()
        for tile in tiles {
            let tileRect = CGRect(
                x: CGFloat(tile.lane) * laneWidth + 4,
                y: tile.top,
                width: max(1, laneWidth - 8),
                height: tileHeight
            )
            if GameRules.horizontalSweepIntersectsRectangle(
                fromX: previousBallX,
                toX: ballX,
                centerY: ballY,
                radius: catchRadius,
                rectangle: tileRect
            ) {
                caughtIDs.insert(tile.id)
                let quality = GameRules.catchQuality(ballX: ballX, tileMidX: tileRect.midX, tileWidth: tileRect.width)
                catchTile(tile, quality: quality, at: CGPoint(x: tileRect.midX, y: min(max(ballY, tileRect.minY), tileRect.maxY)), now: now)
            } else if GameRules.hasMissedTile(tileTop: tile.top, ballY: ballY, ballRadius: radius) {
                finish(with: .missedTile, at: now)
                break
            }
        }
        if !caughtIDs.isEmpty {
            tiles.removeAll { caughtIDs.contains($0.id) }
        }
        if phase == .running {
            audio.setMusicMix(currentMusicMix)
        }
    }

    /// Centre x of the lowest tile still falling (nil when there is none).
    /// Lets tests steer the orb like a player would.
    func lowestTileCenterX(size: CGSize) -> CGFloat? {
        let laneWidth = size.width / CGFloat(GameRules.laneCount)
        return tiles.max { $0.top < $1.top }.map { CGFloat($0.lane) * laneWidth + laneWidth / 2 }
    }

    func draw(in context: CGContext, size: CGSize, now: TimeInterval) {
        guard size.width > 0, size.height > 0 else { return }
        let laneWidth = size.width / CGFloat(GameRules.laneCount)
        let tileHeight = GameRules.tileHeight(laneWidth: laneWidth, screenHeight: size.height)

        context.saveGState()
        drawComboGlow(size: size, now: now, in: context)
        if deathShakeRemaining > 0 {
            let strength = deathShakeRemaining / 0.34
            context.translateBy(x: sin(now * 95) * 7 * strength, y: 0)
        }

        context.setLineWidth(0.7)
        for lane in 1..<GameRules.laneCount {
            let x = CGFloat(lane) * laneWidth
            context.beginPath()
            context.move(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x, y: size.height))
            context.setStrokeColor(theme.laneLine.cgColor)
            context.strokePath()
        }

        for tile in tiles {
            draw(tile: tile, laneWidth: laneWidth, tileHeight: tileHeight, in: context)
        }

        let radius = ballRadius(in: size)
        let ballY = GameRules.ballY(fieldHeight: size.height)
        drawBallTrail(y: ballY, radius: radius, in: context)
        drawParticles(in: context)

        drawBall(x: phase == .ready ? size.width / 2 : ballX, y: ballY, radius: radius, in: context)
        drawFloatingLabels(in: context)

        if themeFlashRemaining > 0 {
            let alpha = 0.35 * (themeFlashRemaining / 0.35)
            context.setFillColor(UIColor.white.withAlphaComponent(alpha).cgColor)
            context.fill(CGRect(origin: .zero, size: size))
        }

        if deathFlashRemaining > 0 {
            let alpha = 0.20 * (deathFlashRemaining / 0.30)
            context.setFillColor(UIColor(red: 0.92, green: 0.06, blue: 0.15, alpha: alpha).cgColor)
            context.fill(CGRect(origin: .zero, size: size))
        }

        context.restoreGState()
    }

    @discardableResult
    private func spawnTile(top: CGFloat, in size: CGSize) -> CGFloat {
        let firstLane = GameRules.nextLane(previousLane: previousLane, using: &random)
        let firstElement = SigilElement.allCases.randomElement(using: &random) ?? .fire
        tiles.append(FallingTile(id: nextTileID, lane: firstLane, element: firstElement, theme: themeIndex, top: top))
        nextTileID &+= 1
        previousLane = firstLane

        guard GameRules.shouldSpawnDoubleTile(forTilesCaught: tilesCaught, using: &random) else { return 0 }
        let laneWidth = size.width / CGFloat(GameRules.laneCount)
        let tileHeight = GameRules.tileHeight(laneWidth: laneWidth, screenHeight: size.height)
        let pairOffset = tileHeight * 0.85
        let secondLane = GameRules.differentLane(from: firstLane, using: &random)
        let secondElement = SigilElement.allCases.randomElement(using: &random) ?? .fire
        tiles.append(FallingTile(id: nextTileID, lane: secondLane, element: secondElement, theme: themeIndex, top: top - pairOffset))
        nextTileID &+= 1
        previousLane = secondLane
        return pairOffset
    }

    private func catchTile(_ tile: FallingTile, quality: CatchQuality, at point: CGPoint, now: TimeInterval) {
        let award = combo.register(quality)
        tilesCaught += 1
        score += award.points
        scorePulse &+= 1
        multiplier = award.multiplier
        perfectStreak = combo.perfectStreak
        if quality == .perfect {
            perfectCatches += 1
            lifetimePerfects += 1
            defaults.set(lifetimePerfects, forKey: Self.lifetimePerfectsKey)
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

        let themeChanged = unlockNextLookIfEarned()
        let tileColors = GameThemes.all[tile.theme].tileColors
        let sparkColor = tileColors.indices.contains(tile.element.rawValue) ? tileColors[tile.element.rawValue] : tile.element.color
        let burst = quality == .perfect ? 30 : 18
        for _ in 0..<burst {
            let angle = CGFloat.random(in: 0...(2 * .pi), using: &random)
            let velocity = CGFloat.random(in: 42...(quality == .perfect ? 260 : 190), using: &random)
            particles.append(CatchParticle(
                x: point.x,
                y: point.y,
                velocityX: cos(angle) * velocity,
                velocityY: sin(angle) * velocity,
                age: 0,
                lifetime: CGFloat.random(in: 0.28...0.60, using: &random),
                color: sparkColor
            ))
        }

        if quality == .perfect {
            perfectFlashRemaining = 0.22
            let text = award.multiplier > 1 ? "PERFECT! x\(award.multiplier)" : "PERFECT!"
            floatingLabels.append(FloatingLabel(
                text: text,
                x: point.x,
                y: point.y - 46,
                age: 0,
                lifetime: 0.7,
                color: award.multiplier > 1 ? UIColor(red: 1, green: 0.89, blue: 0.22, alpha: 1) : UIColor(red: 1, green: 0.36, blue: 0.75, alpha: 1),
                size: award.multiplierIncreased ? 30 : 25,
                tilt: perfectCatches.isMultiple(of: 2) ? -0.09 : 0.09
            ))
            if floatingLabels.count > 6 {
                floatingLabels.removeFirst(floatingLabels.count - 6)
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
            if GameRules.shouldPlay(now: now, lastPlayed: lastElementSoundTime, minimumGap: GameRules.minimumElementSoundGap) {
                audio.play(tile.element.catchEffect, volume: 0.25, vary: true)
                lastElementSoundTime = now
            }
            // The rising tune is the Perfect reward: each Perfect plays the next note.
            if quality == .perfect,
               GameRules.shouldPlay(now: now, lastPlayed: lastCatchToneTime, minimumGap: GameRules.minimumCatchToneGap) {
                audio.playTone(frequency: GameRules.catchFrequency(forCatch: perfectCatches, transposedBy: audio.catchToneSemitones), volume: 0.55)
                lastCatchToneTime = now
            }
            if award.multiplierIncreased || speedingUp || themeChanged {
                audio.play(.comboUp, volume: 0.5)
            } else if quality == .perfect,
                      GameRules.shouldPlay(now: now, lastPlayed: lastPerfectChimeTime, minimumGap: GameRules.minimumPerfectChimeGap) {
                audio.play(.perfect, volume: 0.22)
                lastPerfectChimeTime = now
            }
        }
        if hapticsEnabled {
            haptics.play(GameRules.catchHaptic(
                quality: quality,
                levelUp: award.multiplierIncreased || speedingUp,
                themeChanged: themeChanged
            ))
        }
    }

    /// Switches to a newly earned look the moment the lifetime Perfects reach its
    /// threshold: a big "NEW LOOK UNLOCKED!" callout with the look's name, a
    /// flash and confetti in the new tile colours. Returns true when it unlocked.
    private func unlockNextLookIfEarned() -> Bool {
        let next = GameThemes.unlockedIndex(forPerfects: lifetimePerfects)
        guard next > themeIndex else { return false }
        themeIndex = next
        looksUnlockedThisRun += 1
        themeFlashRemaining = 0.5
        preloadThemeArt()

        let theme = GameThemes.all[next]
        floatingLabels.append(FloatingLabel(
            text: "NEW LOOK UNLOCKED!",
            x: playSize.width / 2,
            y: playSize.height * 0.30,
            age: 0,
            lifetime: 2.6,
            color: UIColor(red: 1, green: 0.89, blue: 0.22, alpha: 1),
            size: 30,
            tilt: -0.06,
            rise: 14
        ))
        floatingLabels.append(FloatingLabel(
            text: theme.name,
            x: playSize.width / 2,
            y: playSize.height * 0.30 + 50,
            age: 0,
            lifetime: 2.6,
            color: theme.accent,
            size: 42,
            tilt: 0.05,
            rise: 14
        ))
        if floatingLabels.count > 6 {
            floatingLabels.removeFirst(floatingLabels.count - 6)
        }
        // Confetti in the new look's tile colours, raining from the callout.
        for index in 0..<70 {
            let angle = CGFloat.random(in: (-.pi * 0.95)...(-.pi * 0.05), using: &random)
            let velocity = CGFloat.random(in: 120...340, using: &random)
            particles.append(CatchParticle(
                x: playSize.width / 2 + CGFloat.random(in: -90...90, using: &random),
                y: playSize.height * 0.30 + 25,
                velocityX: cos(angle) * velocity,
                velocityY: sin(angle) * velocity,
                age: 0,
                lifetime: CGFloat.random(in: 0.9...1.6, using: &random),
                color: theme.tileColors[index % theme.tileColors.count]
            ))
        }
        return true
    }

    /// Decode the current look's tiles and the next one to unlock.
    private func preloadThemeArt() {
        themeArt.preload(theme: themeIndex)
        if let next = GameThemes.nextUnlock(afterPerfects: lifetimePerfects) {
            themeArt.preload(theme: next.index)
        }
    }

    /// Leaves the game-over screen for the idle "Hold to start" screen: the old
    /// run's tiles, effects and score are cleared and the orb goes back to centre.
    /// The saved best score is kept.
    private func returnToStart(now: TimeInterval) {
        score = 0
        endReason = nil
        isNewBest = false
        multiplier = 1
        perfectStreak = 0
        combo.reset()
        tiles.removeAll(keepingCapacity: true)
        particles.removeAll(keepingCapacity: true)
        ballTrail.removeAll(keepingCapacity: true)
        floatingLabels.removeAll(keepingCapacity: true)
        deathFlashRemaining = 0
        deathShakeRemaining = 0
        perfectFlashRemaining = 0
        themeFlashRemaining = 0
        if playSize.width > 0 {
            ballX = playSize.width / 2
            targetBallX = ballX
        }
        lastFrameTime = now
        phase = .ready
    }

    private func finish(with cause: GameEndCause, at now: TimeInterval) {
        guard phase == .running else { return }
        endReason = GameRules.endReason(for: cause)
        lastDeathTime = now
        lastFrameTime = now
        deathFlashRemaining = 0.30
        deathShakeRemaining = 0.34
        phase = .gameOver
        multiplier = 1
        perfectStreak = 0
        combo.reset()

        audio.stopMusic(dramatic: true)
        if soundEnabled {
            audio.play(.gameOver, volume: 0.9)
        }
        if hapticsEnabled {
            haptics.play(.gameOver)
        }
    }

    private func updateVisualEffects(delta: CGFloat) {
        deathFlashRemaining = max(0, deathFlashRemaining - delta)
        deathShakeRemaining = max(0, deathShakeRemaining - delta)
        perfectFlashRemaining = max(0, perfectFlashRemaining - delta)
        themeFlashRemaining = max(0, themeFlashRemaining - delta)
        let glowTarget: CGFloat = phase == .running ? min(1, CGFloat(multiplier - 1) / 2) : 0
        comboGlow += (glowTarget - comboGlow) * min(1, delta * 6)

        for index in floatingLabels.indices {
            floatingLabels[index].age += delta
            floatingLabels[index].y -= floatingLabels[index].rise * delta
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

    private func drawBallTrail(y: CGFloat, radius: CGFloat, in context: CGContext) {
        for point in ballTrail {
            let progress = min(1, point.age / 0.20)
            let dotRadius = radius * (0.30 - 0.10 * progress)
            let rect = CGRect(x: point.x - dotRadius, y: y - dotRadius, width: dotRadius * 2, height: dotRadius * 2)
            let alpha = 0.16 * (1 - progress)
            context.setShadow(offset: .zero, blur: 7, color: UIColor.systemPurple.withAlphaComponent(alpha).cgColor)
            context.setFillColor(UIColor(red: 0.72, green: 0.35, blue: 1, alpha: alpha).cgColor)
            context.fillEllipse(in: rect)
        }
        context.setShadow(offset: .zero, blur: 0, color: nil)
    }

    /// A neon glow around the screen edge: steady while a multiplier is active,
    /// pulsing with the beat, and a quick flash on every Perfect catch.
    private func drawComboGlow(size: CGSize, now: TimeInterval, in context: CGContext) {
        let flash = perfectFlashRemaining / 0.22
        let beat = 0.5 + 0.5 * cos(now * 2 * .pi * audio.beatsPerMinute / 60)
        let strength = comboGlow * (0.55 + 0.45 * CGFloat(beat)) + flash * 0.6
        guard strength > 0.01 else { return }

        let color = multiplier >= 3
            ? UIColor(red: 1, green: 0.78, blue: 0.32, alpha: 1)
            : UIColor(red: 0.74, green: 0.38, blue: 1, alpha: 1)
        context.saveGState()
        let thickness: CGFloat = 26
        for (index, alpha) in [0.30, 0.16, 0.07].enumerated() {
            let inset = CGFloat(index) * thickness / 3
            context.setStrokeColor(color.withAlphaComponent(CGFloat(alpha) * min(1, strength)).cgColor)
            context.setLineWidth(thickness / 3)
            context.stroke(CGRect(origin: .zero, size: size).insetBy(dx: inset + thickness / 6, dy: inset + thickness / 6))
        }
        context.restoreGState()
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
            // Long callouts shrink to fit the field.
            let fullWidth = (label.text as NSString).size(withAttributes: [.font: GameFonts.uiFont(size: label.size), .kern: 1.5]).width
            let fit = playSize.width > 0 ? min(1, (playSize.width - 36) / max(1, fullWidth)) : 1
            let font = GameFonts.uiFont(size: label.size * pop * fit)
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
            glow.shadowBlurRadius = 14
            glow.shadowOffset = .zero
            let fill: [NSAttributedString.Key: Any] = [
                .font: font,
                .kern: 1.5,
                .foregroundColor: label.color.withAlphaComponent(alpha),
                .shadow: glow
            ]
            let text = label.text as NSString
            let textSize = text.size(withAttributes: fill)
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

    private func draw(tile: FallingTile, laneWidth: CGFloat, tileHeight: CGFloat, in context: CGContext) {
        let rect = CGRect(
            x: CGFloat(tile.lane) * laneWidth + 4,
            y: tile.top,
            width: max(1, laneWidth - 8),
            height: tileHeight
        )
        if let image = themeArt.tile(theme: tile.theme, element: tile.element.rawValue) {
            let padding = GameThemes.tileArtPadding
            let artRect = rect.insetBy(dx: -rect.width * padding.width, dy: -rect.height * padding.height)
            UIGraphicsPushContext(context)
            image.draw(in: artRect)
            UIGraphicsPopContext()
            return
        }

        let radius = min(16, rect.width * 0.20)
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        let element = tile.element
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        context.saveGState()
        context.addPath(path)
        context.setShadow(offset: .zero, blur: 18, color: element.darkerColor.withAlphaComponent(0.88).cgColor)
        context.setFillColor(element.darkerColor.cgColor)
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)

        context.addPath(path)
        context.clip()
        if let gradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [element.color.cgColor, element.darkerColor.cgColor] as CFArray,
            locations: [0, 1]
        ) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: rect.midX, y: rect.minY),
                end: CGPoint(x: rect.midX, y: rect.maxY),
                options: []
            )
        }
        context.restoreGState()
    }

    private func drawBall(x: CGFloat, y: CGFloat, radius: CGFloat, in context: CGContext) {
        let center = CGPoint(x: x, y: y)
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

    private func drawParticles(in context: CGContext) {
        for particle in particles {
            let progress = particle.age / particle.lifetime
            let radius = max(0.8, 3.1 * (1 - progress))
            let rect = CGRect(x: particle.x - radius, y: particle.y - radius, width: radius * 2, height: radius * 2)
            let alpha = max(0, 1 - progress)
            context.setShadow(offset: .zero, blur: 8, color: particle.color.withAlphaComponent(alpha).cgColor)
            context.setFillColor(particle.color.withAlphaComponent(alpha).cgColor)
            context.fillEllipse(in: rect)
        }
        context.setShadow(offset: .zero, blur: 0, color: nil)
    }
}

enum GamePhase: Equatable {
    case ready
    case running
    case gameOver
}
