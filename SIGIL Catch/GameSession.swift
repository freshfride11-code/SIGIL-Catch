import AVFoundation
import SwiftUI
import UIKit

private enum SigilElement: Int {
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
        nextTileID = 0
        previousLane = nil
        let runSeed = seed ?? Self.randomSeed()
        currentRunSeed = runSeed
        random = SeedableRandomNumberGenerator(seed: runSeed)

        let radius = ballRadius(in: size)
        ballX = min(max(x, radius), size.width - radius)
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
        ballX = min(max(x, radius), size.width - radius)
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

        drawParticles(in: context)

        let radius = ballRadius(in: size)
        let ballY = size.height * 0.78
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
        tiles.append(FallingTile(id: nextTileID, lane: firstLane, top: top))
        nextTileID &+= 1
        previousLane = firstLane

        guard GameRules.shouldSpawnDoubleTile(forScore: score, using: &random) else { return 0 }
        let laneWidth = size.width / CGFloat(GameRules.laneCount)
        let tileHeight = GameRules.tileHeight(laneWidth: laneWidth, screenHeight: size.height)
        let pairOffset = tileHeight * 0.85
        let secondLane = GameRules.differentLane(from: firstLane, using: &random)
        tiles.append(FallingTile(id: nextTileID, lane: secondLane, top: top - pairOffset))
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
                element: SigilElement(rawValue: tile.lane) ?? .fire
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

        for index in particles.indices {
            particles[index].age += delta
            particles[index].x += particles[index].velocityX * delta
            particles[index].y += particles[index].velocityY * delta
            particles[index].velocityY += 210 * delta
        }
        particles.removeAll { $0.age >= $0.lifetime }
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
        let element = SigilElement(rawValue: tile.lane) ?? .fire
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

        let symbolSize = min(rect.height * 0.50, rect.width * 0.58)
        drawSymbol(tile.lane, center: CGPoint(x: rect.midX, y: rect.midY), size: symbolSize, in: context, color: element.color)
    }

    private func drawSymbol(_ lane: Int, center: CGPoint, size: CGFloat, in context: CGContext, color: UIColor) {
        let left = center.x - size / 2
        let top = center.y - size / 2
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: left + size * x, y: top + size * y)
        }

        let path = CGMutablePath()
        switch lane {
        case 0:
            path.move(to: point(0.52, 0.04))
            path.addCurve(to: point(0.72, 0.48), control1: point(0.49, 0.22), control2: point(0.86, 0.30))
            path.addCurve(to: point(0.51, 0.96), control1: point(0.95, 0.78), control2: point(0.74, 0.96))
            path.addCurve(to: point(0.26, 0.67), control1: point(0.26, 0.99), control2: point(0.11, 0.86))
            path.addCurve(to: point(0.52, 0.04), control1: point(0.21, 0.37), control2: point(0.46, 0.24))
            path.closeSubpath()
        case 1:
            path.move(to: point(0.50, 0.04))
            path.addCurve(to: point(0.18, 0.62), control1: point(0.34, 0.31), control2: point(0.18, 0.43))
            path.addCurve(to: point(0.50, 0.96), control1: point(0.18, 0.84), control2: point(0.33, 0.96))
            path.addCurve(to: point(0.82, 0.62), control1: point(0.67, 0.96), control2: point(0.82, 0.84))
            path.addCurve(to: point(0.50, 0.04), control1: point(0.82, 0.43), control2: point(0.66, 0.31))
            path.closeSubpath()
        case 2:
            path.move(to: point(0.17, 0.83))
            path.addCurve(to: point(0.81, 0.15), control1: point(0.20, 0.34), control2: point(0.54, 0.13))
            path.addCurve(to: point(0.28, 0.88), control1: point(0.84, 0.70), control2: point(0.57, 0.91))
            path.closeSubpath()
        default:
            path.move(to: point(0.59, 0.02))
            path.addLine(to: point(0.27, 0.54))
            path.addLine(to: point(0.48, 0.54))
            path.addLine(to: point(0.38, 0.98))
            path.addLine(to: point(0.76, 0.39))
            path.addLine(to: point(0.55, 0.39))
            path.closeSubpath()
        }

        context.saveGState()
        context.addPath(path)
        context.setShadow(offset: .zero, blur: 8, color: color.withAlphaComponent(0.78).cgColor)
        context.setFillColor(UIColor.white.withAlphaComponent(0.93).cgColor)
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)

        if lane == 2 {
            context.beginPath()
            context.move(to: point(0.28, 0.80))
            context.addLine(to: point(0.69, 0.28))
            context.setStrokeColor(UIColor.white.withAlphaComponent(0.90).cgColor)
            context.setLineWidth(max(1.1, size * 0.055))
            context.setLineCap(.round)
            context.strokePath()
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
