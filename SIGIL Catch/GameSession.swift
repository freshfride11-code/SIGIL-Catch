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
}

private struct FallingTile {
    let id: UInt64
    let lane: Int
    let element: SigilElement
    var top: CGFloat
}

private struct CatchParticle {
    var x: CGFloat
    var y: CGFloat
    var velocityX: CGFloat
    var velocityY: CGFloat
    var age: CGFloat
    let lifetime: CGFloat
    let element: SigilElement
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

    private static let bestKey = "sigil-catch-best"
    private static let soundKey = "sigil-catch-sound-enabled"
    private static let hapticsKey = "sigil-catch-haptics-enabled"

    private let tonePlayer = TonePlayer()
    private let hapticFeedback = HapticFeedback()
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
    private var ballX: CGFloat = 0
    private var targetBallX: CGFloat = 0
    private var ballTrail: [BallTrailPoint] = []
    private var deathFlashRemaining: CGFloat = 0
    private var deathShakeRemaining: CGFloat = 0

    init() {
        let defaults = UserDefaults.standard
        bestScore = defaults.integer(forKey: Self.bestKey)
        soundEnabled = defaults.object(forKey: Self.soundKey) as? Bool ?? true
        hapticsEnabled = defaults.object(forKey: Self.hapticsKey) as? Bool ?? true
    }

    func toggleSound() {
        soundEnabled.toggle()
        UserDefaults.standard.set(soundEnabled, forKey: Self.soundKey)
    }

    func toggleHaptics() {
        hapticsEnabled.toggle()
        UserDefaults.standard.set(hapticsEnabled, forKey: Self.hapticsKey)
        if hapticsEnabled {
            hapticFeedback.prepare()
        }
    }

    func beginTouch(x: CGFloat, size: CGSize, now: TimeInterval, seed: UInt64? = nil) {
        guard phase != .running, GameRules.canRestart(now: now, deathTime: lastDeathTime) else { return }
        guard size.width > 0, size.height > 0 else { return }

        playSize = size
        score = 0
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
        distanceToNextSpawn = height * GameRules.spawnGapMultiplier(forScore: 0)
        lastFrameTime = now
        hapticFeedback.prepare()
        phase = .running
    }

    func moveTouch(x: CGFloat, size: CGSize) {
        guard phase == .running else { return }
        playSize = size
        let radius = ballRadius(in: size)
        targetBallX = min(max(x, radius), size.width - radius)
    }

    func endTouch(now: TimeInterval) {
        guard phase == .running else { return }
        finish(with: .fingerLifted, at: now)
    }

    func update(at now: TimeInterval, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        playSize = size

        let dt = lastFrameTime.map { GameRules.frameDelta(previousTime: $0, currentTime: now) } ?? 0
        lastFrameTime = now
        updateVisualEffects(delta: CGFloat(dt))

        guard phase == .running else { return }

        let delta = CGFloat(dt)
        let previousBallX = ballX
        ballX = GameRules.easedPosition(current: ballX, target: targetBallX, delta: delta)
        updateBallTrail(from: previousBallX, to: ballX)

        let laneWidth = size.width / CGFloat(GameRules.laneCount)
        let tileHeight = GameRules.tileHeight(laneWidth: laneWidth, screenHeight: size.height)
        let ballY = size.height * 0.78
        let radius = ballRadius(in: size)
        let speed = GameRules.fallSpeed(forScore: score)
        let travel = speed * delta

        for index in tiles.indices {
            tiles[index].top += travel
        }

        distanceToNextSpawn -= travel
        while distanceToNextSpawn <= 0 {
            let pairOffset = spawnTile(top: -tileHeight, in: size)
            distanceToNextSpawn += tileHeight * GameRules.spawnGapMultiplier(forScore: score) + pairOffset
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
            if GameRules.circleIntersectsRectangle(
                center: CGPoint(x: ballX, y: ballY),
                radius: catchRadius,
                rectangle: tileRect
            ) {
                caughtIDs.insert(tile.id)
                catchTile(tile, at: CGPoint(x: tileRect.midX, y: min(max(ballY, tileRect.minY), tileRect.maxY)), now: now)
            } else if GameRules.hasMissedTile(tileTop: tile.top, ballY: ballY, ballRadius: radius) {
                finish(with: .missedTile, at: now)
                break
            }
        }
        if !caughtIDs.isEmpty {
            tiles.removeAll { caughtIDs.contains($0.id) }
        }
    }

    func draw(in context: CGContext, size: CGSize, now: TimeInterval) {
        guard size.width > 0, size.height > 0 else { return }
        let laneWidth = size.width / CGFloat(GameRules.laneCount)
        let tileHeight = GameRules.tileHeight(laneWidth: laneWidth, screenHeight: size.height)

        context.saveGState()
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
            context.setStrokeColor(UIColor(red: 0.35, green: 0.19, blue: 0.52, alpha: 0.25).cgColor)
            context.strokePath()
        }

        for tile in tiles {
            draw(tile: tile, laneWidth: laneWidth, tileHeight: tileHeight, in: context)
        }

        let radius = ballRadius(in: size)
        let ballY = size.height * 0.78
        drawBallTrail(y: ballY, radius: radius, in: context)
        drawParticles(in: context)

        drawBall(x: phase == .ready ? size.width / 2 : ballX, y: ballY, radius: radius, in: context)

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
        tiles.append(FallingTile(id: nextTileID, lane: firstLane, element: firstElement, top: top))
        nextTileID &+= 1
        previousLane = firstLane

        guard GameRules.shouldSpawnDoubleTile(forScore: score, using: &random) else { return 0 }
        let laneWidth = size.width / CGFloat(GameRules.laneCount)
        let tileHeight = GameRules.tileHeight(laneWidth: laneWidth, screenHeight: size.height)
        let pairOffset = tileHeight * 0.85
        let secondLane = GameRules.differentLane(from: firstLane, using: &random)
        let secondElement = SigilElement.allCases.randomElement(using: &random) ?? .fire
        tiles.append(FallingTile(id: nextTileID, lane: secondLane, element: secondElement, top: top - pairOffset))
        nextTileID &+= 1
        previousLane = secondLane
        return pairOffset
    }

    private func catchTile(_ tile: FallingTile, at point: CGPoint, now: TimeInterval) {
        score += 1
        scorePulse &+= 1
        if score > bestScore {
            bestScore = score
            UserDefaults.standard.set(bestScore, forKey: Self.bestKey)
        }

        for _ in 0..<18 {
            let angle = CGFloat.random(in: 0...(2 * .pi), using: &random)
            let velocity = CGFloat.random(in: 42...190, using: &random)
            particles.append(CatchParticle(
                x: point.x,
                y: point.y,
                velocityX: cos(angle) * velocity,
                velocityY: sin(angle) * velocity,
                age: 0,
                lifetime: CGFloat.random(in: 0.28...0.60, using: &random),
                element: tile.element
            ))
        }

        if soundEnabled {
            tonePlayer.play(frequency: GameRules.catchFrequency(forScore: score), duration: 0.095)
        }
        if hapticsEnabled {
            hapticFeedback.impactCatch()
        }
    }

    private func finish(with cause: GameEndCause, at now: TimeInterval) {
        guard phase == .running else { return }
        endReason = GameRules.endReason(for: cause)
        lastDeathTime = now
        lastFrameTime = now
        deathFlashRemaining = 0.30
        deathShakeRemaining = 0.34
        phase = .gameOver

        if soundEnabled {
            tonePlayer.play(frequency: 146.83, duration: 0.28)
        }
        if hapticsEnabled {
            hapticFeedback.impactGameOver()
        }
    }

    private func updateVisualEffects(delta: CGFloat) {
        deathFlashRemaining = max(0, deathFlashRemaining - delta)
        deathShakeRemaining = max(0, deathShakeRemaining - delta)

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

    private func ballRadius(in size: CGSize) -> CGFloat {
        min((size.width / CGFloat(GameRules.laneCount)) * 0.28, 34)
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
        if let highlight = CGGradient(
            colorsSpace: colorSpace,
            colors: [UIColor.white.withAlphaComponent(0.26).cgColor, UIColor.white.withAlphaComponent(0).cgColor] as CFArray,
            locations: [0, 1]
        ) {
            context.drawLinearGradient(
                highlight,
                start: CGPoint(x: rect.midX, y: rect.minY),
                end: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.25),
                options: []
            )
        }
        context.restoreGState()

        context.addPath(path)
        context.setStrokeColor(UIColor.white.withAlphaComponent(0.50).cgColor)
        context.setLineWidth(2)
        context.strokePath()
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
            context.setShadow(offset: .zero, blur: 8, color: particle.element.color.withAlphaComponent(alpha).cgColor)
            context.setFillColor(particle.element.color.withAlphaComponent(alpha).cgColor)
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

@MainActor
private final class HapticFeedback {
    private let catchImpact = UIImpactFeedbackGenerator(style: .light)
    private let endImpact = UIImpactFeedbackGenerator(style: .heavy)

    init() {
        prepare()
    }

    func prepare() {
        catchImpact.prepare()
        endImpact.prepare()
    }

    func impactCatch() {
        catchImpact.impactOccurred(intensity: 0.75)
        catchImpact.prepare()
    }

    func impactGameOver() {
        endImpact.impactOccurred(intensity: 1)
        endImpact.prepare()
    }
}

@MainActor
private final class TonePlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!

    init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
    }

    func play(frequency: Double, duration: Double) {
        let frames = AVAudioFrameCount(format.sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = frames

        let sampleRate = format.sampleRate
        for index in 0..<Int(frames) {
            let time = Double(index) / sampleRate
            let attack = min(1, time / 0.008)
            let release = min(1, (duration - time) / 0.035)
            let envelope = max(0, min(attack, release))
            samples[index] = Float(sin(2 * .pi * frequency * time) * envelope * 0.22)
        }

        do {
            if !engine.isRunning {
                try engine.start()
            }
            player.stop()
            player.scheduleBuffer(buffer, at: nil, options: [])
            player.play()
        } catch {
            // Audio is an optional layer; gameplay continues if the audio session is unavailable.
        }
    }
}
