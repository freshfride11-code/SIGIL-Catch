import CoreGraphics
import Foundation

/// Why a run ended. Missing a tile is the only way to lose: lifting the finger
/// off the ball does not end the run.
enum GameEndCause {
    case missedTile
}

enum GameEndReason: String, Equatable {
    case missed = "MISSED"
}

enum GameRules {
    static let laneCount = 4
    static let restartDelay: TimeInterval = 0.45
    static let maximumFrameDelta: TimeInterval = 0.033
    static let ballFollowResponse: CGFloat = 0.024

    static func easedPosition(current: CGFloat, target: CGFloat, delta: CGFloat) -> CGFloat {
        guard delta > 0 else { return current }
        let safeResponse = max(ballFollowResponse, 0.001)
        let progress = 1 - exp(-Double(delta / safeResponse))
        return current + (target - current) * CGFloat(progress)
    }

    static func fallSpeed(forScore score: Int) -> CGFloat {
        min(900 + CGFloat(max(0, score)) * 22, 2_300)
    }

    static func spawnGapMultiplier(forScore score: Int) -> CGFloat {
        max(1.5, 2.0 - CGFloat(max(0, score)) * 0.01)
    }

    static func shouldSpawnDoubleTile<R: RandomNumberGenerator>(forScore score: Int, using generator: inout R) -> Bool {
        guard score >= 10 else { return false }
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

    static func catchFrequency(forScore score: Int) -> Double {
        let pentatonic: [Double] = [523.25, 587.33, 659.25, 783.99, 880.00]
        let positiveScore = max(score - 1, 0)
        let note = positiveScore % pentatonic.count
        let octave = min(positiveScore / pentatonic.count, 3)
        return pentatonic[note] * pow(2, Double(octave))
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
