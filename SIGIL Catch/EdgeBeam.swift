import UIKit

/// The living light frame around the play field.
///
/// It is drawn in two passes: a soft bloom that glows inwards from the edges
/// (under the tiles, so falling pieces stay crisp) and a bright rim with two
/// lights travelling around it (over everything). The colour is taken from the
/// look that is on screen and heats up with the combo, and the pulse is timed to
/// the music, so the frame belongs to whatever it is surrounding.
struct EdgeBeam {
    struct Style {
        /// The current look's accent: the frame's own colour.
        var accent: UIColor = .white
        /// Combo multiplier, 1...3. Heats the frame towards gold.
        var multiplier: Int = 1
        /// 0 = off, 1 = flaring. Includes the Perfect and theme-change flashes.
        var intensity: CGFloat = 0
        var beatsPerMinute: Double = 120
        var cornerRadius: CGFloat = 30
    }

    /// A rounded rectangle's outline sampled into a polyline, so a light can be
    /// placed at any distance along it.
    private struct Perimeter {
        let points: [CGPoint]
        let lengths: [CGFloat]
        let total: CGFloat

        func point(atDistance distance: CGFloat) -> CGPoint {
            guard total > 0, points.count > 1 else { return points.first ?? .zero }
            var travelled = distance.truncatingRemainder(dividingBy: total)
            if travelled < 0 { travelled += total }
            var low = 0
            var high = lengths.count - 1
            while low < high - 1 {
                let mid = (low + high) / 2
                if lengths[mid] <= travelled {
                    low = mid
                } else {
                    high = mid
                }
            }
            let segment = lengths[high] - lengths[low]
            let fraction = segment > 0 ? (travelled - lengths[low]) / segment : 0
            let start = points[low % points.count]
            let end = points[high % points.count]
            return CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
        }
    }

    private var cachedWidth: CGFloat = -1
    private var cachedHeight: CGFloat = -1
    private var cachedCorner: CGFloat = -1
    private var cachedPerimeter: Perimeter?
    /// The bloom's gradient, kept between frames: building one every frame is an
    /// allocation the run cannot afford, so it is only rebuilt when the colour
    /// changes or the glow moves a step.
    private var cachedGradient: CGGradient?
    private var cachedGradientTint: UIColor?
    private var cachedGradientStep = -1

    // MARK: Drawing

    /// The glow that reaches in from the edges. Drawn under the field's pieces.
    /// It fades out well before the middle of the field, so it reads as light
    /// spilling in rather than the edge of a panel.
    mutating func drawBloom(in context: CGContext, size: CGSize, now: TimeInterval, style: Style) {
        guard style.intensity > 0.01, size.width > 4, size.height > 4 else { return }
        let tint = Self.tint(for: style)
        let strength = Self.strength(style: style, now: now)
        let band = min(46, min(size.width, size.height) * 0.11)
        let step = Int((min(1, max(0, strength)) * 24).rounded())
        if cachedGradient == nil || cachedGradientStep != step || cachedGradientTint != tint {
            cachedGradient = Self.makeBloom(tint: tint, strength: CGFloat(step) / 24)
            cachedGradientTint = tint
            cachedGradientStep = step
        }
        guard let fade = cachedGradient else { return }

        context.saveGState()
        context.clip(to: CGRect(origin: .zero, size: size))
        context.drawLinearGradient(
            fade,
            start: .zero,
            end: CGPoint(x: 0, y: band),
            options: []
        )
        context.drawLinearGradient(
            fade,
            start: CGPoint(x: 0, y: size.height),
            end: CGPoint(x: 0, y: size.height - band),
            options: []
        )
        context.drawLinearGradient(
            fade,
            start: .zero,
            end: CGPoint(x: band, y: 0),
            options: []
        )
        context.drawLinearGradient(
            fade,
            start: CGPoint(x: size.width, y: 0),
            end: CGPoint(x: size.width - band, y: 0),
            options: []
        )
        context.restoreGState()
    }

    /// The lights running round the field. There is deliberately no rim line
    /// here: a stroked outline draws the field's bounds on screen, which reads
    /// as a border cutting the corners off the play area. Only light shows.
    mutating func drawFrame(in context: CGContext, size: CGSize, now: TimeInterval, style: Style) {
        guard style.intensity > 0.01, size.width > 8, size.height > 8 else { return }
        let tint = Self.tint(for: style)
        let strength = Self.strength(style: style, now: now)
        let corner = max(6, min(style.cornerRadius, min(size.width, size.height) / 2))

        let perimeter = self.perimeter(width: size.width, height: size.height, corner: corner)
        let head = tint.mixed(with: .white, amount: 0.65)
        context.saveGState()
        context.setFillColor(head.cgColor)
        for index in 0..<2 {
            let direction: CGFloat = index == 0 ? 1 : -1
            let speed: CGFloat = index == 0 ? 0.085 : 0.052
            let offset: CGFloat = index == 0 ? 0 : 0.5
            let position = (CGFloat(now) * speed * direction + offset) * perimeter.total
            let trail = 22
            for step in 0..<trail {
                let back = CGFloat(step) / CGFloat(trail)
                let distance = position - direction * back * perimeter.total * 0.06
                let point = perimeter.point(atDistance: distance)
                let fade = (1 - back) * (1 - back)
                let radius = (3.4 - 2.4 * back) * (0.55 + 0.45 * strength)
                // The alpha is set instead of a colour being made for every dot.
                context.setAlpha(fade * 0.90 * strength)
                context.fillEllipse(in: CGRect(
                    x: point.x - radius,
                    y: point.y - radius,
                    width: radius * 2,
                    height: radius * 2
                ))
            }
        }
        context.restoreGState()
    }

    /// The bloom's gradient for one colour and glow step, made only when the
    /// cached one no longer matches.
    private static func makeBloom(tint: UIColor, strength: CGFloat) -> CGGradient? {
        CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [
                tint.withAlphaComponent(0.30 * strength).cgColor,
                tint.withAlphaComponent(0.09 * strength).cgColor,
                tint.withAlphaComponent(0).cgColor
            ] as CFArray,
            locations: [0, 0.34, 1]
        )
    }

    // MARK: Style

    /// The look's accent, heated towards pink at x2 and gold at x3.
    private static func tint(for style: Style) -> UIColor {
        switch min(max(style.multiplier, 1), 3) {
        case 3:
            return UIColor(hex: 0xFFD34A)
        case 2:
            return style.accent.mixed(with: UIColor(hex: 0xFF7AD9), amount: 0.45)
        default:
            return style.accent
        }
    }

    /// Intensity with the beat folded in, so the frame breathes with the music.
    private static func strength(style: Style, now: TimeInterval) -> CGFloat {
        let beatsPerMinute = max(40, style.beatsPerMinute)
        let beat = CGFloat(0.5 + 0.5 * cos(now * 2 * .pi * beatsPerMinute / 60))
        return min(1, max(0, style.intensity * (0.74 + 0.26 * beat)))
    }

    // MARK: Perimeter

    private mutating func perimeter(width: CGFloat, height: CGFloat, corner: CGFloat) -> Perimeter {
        if let cachedPerimeter,
           abs(cachedWidth - width) < 0.5,
           abs(cachedHeight - height) < 0.5,
           abs(cachedCorner - corner) < 0.5 {
            return cachedPerimeter
        }
        let made = Self.makePerimeter(width: width, height: height, corner: corner)
        cachedWidth = width
        cachedHeight = height
        cachedCorner = corner
        cachedPerimeter = made
        return made
    }

    private static func makePerimeter(width: CGFloat, height: CGFloat, corner: CGFloat) -> Perimeter {
        let radius = min(max(corner, 0), min(width, height) / 2)
        var points: [CGPoint] = []
        points.reserveCapacity(96)
        let arcSteps = 12

        func addArc(center: CGPoint, from start: CGFloat, to end: CGFloat) {
            for step in 0...arcSteps {
                let progress = CGFloat(step) / CGFloat(arcSteps)
                let angle = start + (end - start) * progress
                points.append(CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius))
            }
        }

        // Clockwise from the top edge, in screen coordinates (y grows downwards).
        points.append(CGPoint(x: radius, y: 0))
        points.append(CGPoint(x: width - radius, y: 0))
        addArc(center: CGPoint(x: width - radius, y: radius), from: -.pi / 2, to: 0)
        points.append(CGPoint(x: width, y: height - radius))
        addArc(center: CGPoint(x: width - radius, y: height - radius), from: 0, to: .pi / 2)
        points.append(CGPoint(x: radius, y: height))
        addArc(center: CGPoint(x: radius, y: height - radius), from: .pi / 2, to: .pi)
        points.append(CGPoint(x: 0, y: radius))
        addArc(center: CGPoint(x: radius, y: radius), from: .pi, to: 3 * .pi / 2)

        var lengths: [CGFloat] = [0]
        var total: CGFloat = 0
        for index in 1..<points.count {
            total += hypot(points[index].x - points[index - 1].x, points[index].y - points[index - 1].y)
            lengths.append(total)
        }
        if let first = points.first, let last = points.last {
            total += hypot(first.x - last.x, first.y - last.y)
            lengths.append(total)
        }
        return Perimeter(points: points, lengths: lengths, total: total)
    }
}
