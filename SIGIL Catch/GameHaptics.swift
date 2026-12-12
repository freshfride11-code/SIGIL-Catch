import CoreHaptics
import UIKit

/// Every buzz the game asks for.
enum HapticEvent: Equatable, CaseIterable {
    /// A tile caught off centre: the light tap of the hit itself.
    case hitLight
    /// A dead-centre hit: the same tap, firmer and brighter.
    case hitPerfect
    /// The extra tap a chained Perfect earns at 6, 12 and 20 in a row.
    case chainTap
    /// Every fifth Perfect in a row: the chain's biggest hit.
    case perfectChain
    /// The orb hits a tile.
    case tileCatch
    /// A dead-centre hit.
    case perfect
    /// The combo multiplier or the pace steps up.
    case levelUp
    /// A new tile and background look kicks in.
    case themeChange
    /// A missed tile ends the run.
    case gameOver
    /// A pad was missed in the no-fail course: a soft, low thud.
    case miss
    /// The screen is shaking (round change / shield break): a rumble that
    /// matches what the eye sees, so a shake is never silent in the hand.
    case shake
    /// Haptics were just switched on: a sample buzz so the player knows they work.
    case switchedOn
    /// A light tap for opening or closing an in-game menu.
    case menuTap
}

@MainActor
protocol HapticPlaying: AnyObject {
    /// Wake the haptic hardware so the first buzz of a run is instant.
    func prepare()
    func play(_ event: HapticEvent)
}

/// Game haptics on Core Haptics, the engine Apple provides for games: crisp,
/// strong taps that cut through the music and don't depend on the UIKit
/// feedback generators (the light, 75% impact the game used before was the
/// faintest tap iOS has, easy to miss while dragging a finger with music on).
/// Falls back to the UIKit generators on hardware without Core Haptics.
@MainActor
final class GameHaptics: HapticPlaying {
    private let supportsCoreHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private var engine: CHHapticEngine?
    private var engineRunning = false
    private var players: [HapticEvent: CHHapticPatternPlayer] = [:]

    private let fallbackTap = UIImpactFeedbackGenerator(style: .medium)
    private let fallbackHeavy = UIImpactFeedbackGenerator(style: .heavy)
    private let fallbackRigid = UIImpactFeedbackGenerator(style: .rigid)

    init() {
        if supportsCoreHaptics {
            makeEngine()
        }
    }

    func prepare() {
        // Prepare the UIKit generators too, always: they are the guaranteed
        // floor under every hit (see play), and an unprepared generator's
        // first buzz arrives late.
        fallbackTap.prepare()
        fallbackHeavy.prepare()
        fallbackRigid.prepare()
        if supportsCoreHaptics {
            startEngineIfNeeded()
            // Build the hit players now, not on the first catch, so the
            // first tile of a run buzzes the instant it breaks.
            _ = player(for: .hitLight)
            _ = player(for: .hitPerfect)
            _ = player(for: .miss)
        }
    }

    func play(_ event: HapticEvent) {
        // Every hit also fires a plain UIKit impact. Core Haptics alone
        // proved too easy to lose — an engine stopped by an interruption,
        // a player that would not restart — and a tile breaking with no
        // buzz at all is the one thing this must never do. The impact is
        // the floor; the Core Haptics pattern is the character on top.
        playFallback(event)
        guard supportsCoreHaptics else { return }
        startEngineIfNeeded()
        guard engineRunning, let player = player(for: event) else { return }
        do {
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            // The engine can be stopped under us (app backgrounded, audio
            // interruption): restart once and retry, else use UIKit.
            engineRunning = false
            startEngineIfNeeded()
            if engineRunning {
                _ = try? self.player(for: event)?.start(atTime: CHHapticTimeImmediate)
            }
        }
    }

    // MARK: Engine

    private func makeEngine() {
        guard let engine = try? CHHapticEngine() else { return }
        // Haptics only: never touch the game's audio session or music.
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = false
        engine.stoppedHandler = { [weak self] _ in
            Task { @MainActor in self?.engineRunning = false }
        }
        engine.resetHandler = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.engineRunning = false
                self.players.removeAll()
                self.startEngineIfNeeded()
            }
        }
        self.engine = engine
    }

    private func startEngineIfNeeded() {
        guard !engineRunning else { return }
        if engine == nil {
            makeEngine()
        }
        guard let engine else { return }
        do {
            try engine.start()
            engineRunning = true
        } catch {
            engineRunning = false
        }
    }

    private func player(for event: HapticEvent) -> CHHapticPatternPlayer? {
        if let player = players[event] { return player }
        guard let engine, let pattern = try? Self.pattern(for: event) else { return nil }
        let player = try? engine.makePlayer(with: pattern)
        players[event] = player
        return player
    }

    // MARK: Patterns

    nonisolated private static func tap(_ intensity: Float, _ sharpness: Float, at time: TimeInterval = 0) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ],
            relativeTime: time
        )
    }

    nonisolated private static func rumble(_ intensity: Float, _ sharpness: Float, at time: TimeInterval, for duration: TimeInterval) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ],
            relativeTime: time,
            duration: duration
        )
    }

    nonisolated private static func fadeOut(from start: TimeInterval, over duration: TimeInterval) -> CHHapticParameterCurve {
        CHHapticParameterCurve(
            parameterID: .hapticIntensityControl,
            controlPoints: [
                CHHapticParameterCurve.ControlPoint(relativeTime: start, value: 1),
                CHHapticParameterCurve.ControlPoint(relativeTime: start + duration, value: 0),
            ],
            relativeTime: 0
        )
    }

    nonisolated static func pattern(for event: HapticEvent) throws -> CHHapticPattern {
        switch event {
        case .hitLight:
            // The hit itself: light (0.55) and soft-edged (0.6), so a fast run
            // of catches reads as taps rather than as a rattle.
            return try CHHapticPattern(events: [tap(0.55, 0.6)], parameters: [])
        case .hitPerfect:
            // A centre hit: the same tap, firmer and brighter.
            return try CHHapticPattern(events: [tap(0.85, 0.8)], parameters: [])
        case .chainTap:
            // The extra tap a chain earns, right behind the hit.
            return try CHHapticPattern(events: [tap(0.9, 0.95, at: 0.07)], parameters: [])
        case .perfectChain:
            // Five in a row: the chain's own hit with a swell behind it and a
            // brighter tap on the end, so the fifth is felt as more than a fifth
            // tap rather than as one more of the same.
            return try CHHapticPattern(
                events: [tap(1, 0.85), rumble(0.8, 0.5, at: 0.02, for: 0.18), tap(0.9, 1, at: 0.2)],
                parameterCurves: [fadeOut(from: 0.02, over: 0.18)]
            )
        case .tileCatch:
            // A solid "tock" on every hit.
            return try CHHapticPattern(events: [tap(0.85, 0.45)], parameters: [])
        case .perfect:
            // "Ta-tick": a hard hit with a bright echo.
            return try CHHapticPattern(events: [tap(1, 0.75), tap(0.6, 1, at: 0.06)], parameters: [])
        case .levelUp:
            // Three rising taps.
            return try CHHapticPattern(events: [tap(0.55, 0.4), tap(0.75, 0.6, at: 0.07), tap(1, 0.85, at: 0.14)], parameters: [])
        case .themeChange:
            // A thump that swells and fades as the new look washes in.
            return try CHHapticPattern(
                events: [tap(1, 0.5), rumble(0.7, 0.35, at: 0.02, for: 0.28), tap(0.8, 0.9, at: 0.3)],
                parameterCurves: [fadeOut(from: 0.02, over: 0.28)]
            )
        case .gameOver:
            // A heavy crunch with a rumble dying away.
            return try CHHapticPattern(
                events: [tap(1, 0.2), rumble(1, 0.1, at: 0.01, for: 0.5)],
                parameterCurves: [fadeOut(from: 0.01, over: 0.5)]
            )
        case .switchedOn:
            return try CHHapticPattern(events: [tap(0.9, 0.6), tap(0.7, 0.9, at: 0.09)], parameters: [])
        case .menuTap:
            return try CHHapticPattern(events: [tap(0.55, 0.78)], parameters: [])
        case .miss:
            // Low and soft: felt, but plainly not a hit.
            return try CHHapticPattern(
                events: [tap(0.7, 0.15), rumble(0.5, 0.1, at: 0.02, for: 0.14)],
                parameterCurves: [fadeOut(from: 0.02, over: 0.14)]
            )
        case .shake:
            return try CHHapticPattern(
                events: [tap(1, 0.3), rumble(0.9, 0.25, at: 0.02, for: 0.26)],
                parameterCurves: [fadeOut(from: 0.02, over: 0.26)]
            )
        }
    }

    // MARK: UIKit fallback

    private func playFallback(_ event: HapticEvent) {
        switch event {
        case .hitLight, .tileCatch, .menuTap:
            fallbackTap.impactOccurred(intensity: 1)
            fallbackTap.prepare()
        case .hitPerfect, .chainTap, .perfect, .levelUp, .switchedOn:
            fallbackRigid.impactOccurred(intensity: 1)
            fallbackRigid.prepare()
        case .themeChange, .gameOver, .perfectChain, .shake:
            fallbackHeavy.impactOccurred(intensity: 1)
            fallbackHeavy.prepare()
        case .miss:
            fallbackTap.impactOccurred(intensity: 0.7)
            fallbackTap.prepare()
        }
    }
}
