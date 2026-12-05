import UIKit

// Looks drawn in code, the way the first twelve are in ThemeArtwork.swift: each
// tile is a height field lit by TileShader, and each backdrop is painted with
// ArtDraw at the same size. Listed in GameThemes.all, unlocking at their milestone.

extension DrawnTheme {
    /// A stable value from 0 to 1 for a grid cell, so a cell always gets the same jitter.
    static func batchHash(_ a: Int, _ b: Int) -> Float {
        var h = (UInt64(bitPattern: Int64(a)) &* 73_856_093) ^ (UInt64(bitPattern: Int64(b)) &* 19_349_663)
        h ^= h >> 13
        h = h &* 0x5bd1e995
        h ^= h >> 15
        return Float(h & 0xFFFF) / 65535
    }

    // MARK: Crackle glaze (glaze)

    /// A glossy glaze crazed with fine cracks, like the lacquered blocks of a
    /// puzzle board: the cracks are the zero lines of a smooth noise field, sunk
    /// into the glaze with a light lip on each side.
    static func glazeMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 44, relief: 1.1, ambient: 0.44, diffuse: 0.58,
            specular: 1.0, shininess: 90,
            shadowAlpha: 0.46, shadowRadius: 8, shadowY: 9
        )
        let material: TileShader.Material = { _, _, u, v, depth in
            let dome = pow(smoothstep(0, 60, depth), 0.6)
            let field = noise.fbm(u * 4.2, v * 4.2, octaves: 3)
            let distance = abs(field)
            let crack = 1 - smoothstep(0, 0.035, distance)
            let lip = smoothstep(0.035, 0.07, distance) * (1 - smoothstep(0.07, 0.11, distance))
            let fine = noise.fbm(u * 18, v * 18, octaves: 1) * 0.5
            let height = dome * 16 + fine * 1.2 - crack * 4.5 + lip * 1.5
            let gloss = 1 - smoothstep(0, 18, depth) * 0.25
            let tone = (0.92 + 0.08 * fine) * gloss
            let red = mix(rgb.r * tone, rgb.r * tone * 0.45, crack) + lip * 0.10
            let green = mix(rgb.g * tone, rgb.g * tone * 0.45, crack) + lip * 0.10
            let blue = mix(rgb.b * tone, rgb.b * tone * 0.45, crack) + lip * 0.10
            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawGlaze(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x2F9283)),
            (0.55, UIColor(hex: 0x146A62)),
            (1, UIColor(hex: 0x073F3C))
        ])
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.5, y: size.height * 0.30),
            radius: size.height * 0.5,
            inner: UIColor(hex: 0xB8FFF0).withAlphaComponent(0.22),
            outer: UIColor(hex: 0xB8FFF0).withAlphaComponent(0)
        )
        // Fine cracks across the backdrop, as if the glaze runs under the whole board.
        for _ in 0..<26 {
            var point = CGPoint(
                x: CGFloat.random(in: 0...size.width, using: &rng),
                y: CGFloat.random(in: 0...size.height, using: &rng)
            )
            let path = CGMutablePath()
            path.move(to: point)
            for _ in 0..<5 {
                point = CGPoint(
                    x: point.x + CGFloat.random(in: -90...90, using: &rng),
                    y: point.y + CGFloat.random(in: -90...90, using: &rng)
                )
                path.addLine(to: point)
            }
            context.addPath(path)
            context.setStrokeColor(UIColor(hex: 0xD6FFF4).withAlphaComponent(CGFloat.random(in: 0.05...0.12, using: &rng)).cgColor)
            context.setLineWidth(CGFloat.random(in: 1...2.5, using: &rng))
            context.strokePath()
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x021C1A), strength: 0.6)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    // MARK: Marble hall (marble)

    /// Polished marble: a dome of stone with soft grain and a dark vein
    /// running through it, catching light along its polished face.
    static func marbleMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 30, relief: 0.6, ambient: 0.52, diffuse: 0.6,
            specular: 0.8, shininess: 60,
            shadowAlpha: 0.40, shadowRadius: 7, shadowY: 8
        )
        let material: TileShader.Material = { _, _, u, v, depth in
            let dome = pow(smoothstep(0, 90, depth), 0.6)
            let warp = noise.fbm(u * 2, v * 2, octaves: 3)
            let vein = 1 - smoothstep(0, 0.035, abs(sin((u * 2.4 + v * 1.3 + warp * 1.6) * .pi)))
            let grain = noise.fbm(u * 10, v * 10, octaves: 2)
            let height = dome * 20 + grain * 1.2 - vein * 1.6
            let tone = 0.94 + 0.06 * warp
            var red = mix(rgb.r * tone, rgb.r * tone * 0.62, vein)
            var green = mix(rgb.g * tone, rgb.g * tone * 0.62, vein)
            var blue = mix(rgb.b * tone, rgb.b * tone * 0.62, vein)
            let polish = 1 - smoothstep(0, 22, depth)
            red = mix(red, 1, polish * 0.15)
            green = mix(green, 1, polish * 0.15)
            blue = mix(blue, 1, polish * 0.15)
            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawMarble(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0xC9C4BC)),
            (0.7, UIColor(hex: 0x8F8A84)),
            (1, UIColor(hex: 0x4E4B48))
        ])
        // Pale columns standing either side of the field.
        for side in [0.10, 0.90] as [CGFloat] {
            let x = size.width * side
            ArtDraw.linear(context, from: CGPoint(x: x - 90, y: 0), to: CGPoint(x: x + 90, y: 0), stops: [
                (0, UIColor.white.withAlphaComponent(0)),
                (0.5, UIColor.white.withAlphaComponent(0.16)),
                (1, UIColor.white.withAlphaComponent(0))
            ])
        }
        // Veins wandering down the stone.
        for _ in 0..<9 {
            var point = CGPoint(
                x: CGFloat.random(in: 0...size.width, using: &rng),
                y: CGFloat.random(in: 0...size.height, using: &rng)
            )
            let path = CGMutablePath()
            path.move(to: point)
            for _ in 0..<7 {
                point = CGPoint(
                    x: point.x + CGFloat.random(in: -70...70, using: &rng),
                    y: point.y + CGFloat.random(in: -110...110, using: &rng)
                )
                path.addLine(to: point)
            }
            context.addPath(path)
            context.setStrokeColor(UIColor(hex: 0x3A3733).withAlphaComponent(CGFloat.random(in: 0.10...0.22, using: &rng)).cgColor)
            context.setLineWidth(CGFloat.random(in: 1.2...4, using: &rng))
            context.strokePath()
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x1E1C1A), strength: 0.5)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    // MARK: Jade temple (jade)

    /// Carved jade: a bevelled slab with a recessed disc and a raised ring at
    /// its centre, the way a temple piece is worked.
    static func jadeMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 40, relief: 1.2, ambient: 0.46, diffuse: 0.6,
            specular: 0.7, shininess: 40,
            shadowAlpha: 0.44, shadowRadius: 8, shadowY: 9
        )
        let material: TileShader.Material = { x, y, _, _, depth in
            let bevel = smoothstep(0, 18, depth)
            let dx = x - 135
            let dy = y - 180
            let r = sqrt(dx * dx + dy * dy)
            let disc = 1 - smoothstep(66, 72, r)
            let ring = exp(-pow((r - 92) / 5, 2))
            let grain = noise.fbm(x / 270, y / 360, octaves: 2)
            let height = bevel * 16 - disc * 4 + ring * 3 + grain * 1.0
            let glow = mix(0.52, 1.08, bevel)
            var red = rgb.r * glow + grain * 0.02
            var green = rgb.g * glow + grain * 0.02
            var blue = rgb.b * glow + grain * 0.02
            red = mix(red, red * 0.8, disc)
            green = mix(green, green * 0.8, disc)
            blue = mix(blue, blue * 0.8, disc)
            red += ring * 0.10
            green += ring * 0.10
            blue += ring * 0.10
            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawJade(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x123A2E)),
            (0.6, UIColor(hex: 0x0A2219)),
            (1, UIColor(hex: 0x030F0B))
        ])
        // Carved arcs, concentric around the top of the temple.
        let centre = CGPoint(x: size.width / 2, y: -20)
        for index in 0..<9 {
            let radius = size.width * (0.22 + 0.10 * CGFloat(index))
            context.addPath(circlePath(center: centre, radius: radius))
            context.setStrokeColor(UIColor(hex: 0x8FFFC4).withAlphaComponent(0.07).cgColor)
            context.setLineWidth(3)
            context.strokePath()
        }
        // Warm lanterns at the lower corners.
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.08, y: size.height * 0.92),
            radius: size.height * 0.36,
            inner: UIColor(hex: 0xFFB86B).withAlphaComponent(0.30),
            outer: UIColor(hex: 0xFFB86B).withAlphaComponent(0)
        )
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.92, y: size.height * 0.92),
            radius: size.height * 0.36,
            inner: UIColor(hex: 0xFFB86B).withAlphaComponent(0.30),
            outer: UIColor(hex: 0xFFB86B).withAlphaComponent(0)
        )
        for _ in 0..<40 {
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            let y = CGFloat.random(in: 0...size.height, using: &rng)
            context.setFillColor(UIColor(hex: 0xB8FFD8).withAlphaComponent(CGFloat.random(in: 0.04...0.12, using: &rng)).cgColor)
            context.fillEllipse(in: CGRect(x: x, y: y, width: 3, height: 3))
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x010806), strength: 0.66)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    // MARK: Sakura (sakura)

    /// A five-petal blossom filling the tile: each petal a soft dome, the
    /// grooves between them dark, and a gold stamen at the heart.
    static func sakuraMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 60, relief: 0.8, ambient: 0.6, diffuse: 0.46,
            specular: 0.3, shininess: 24,
            shadowAlpha: 0.36, shadowRadius: 7, shadowY: 8
        )
        let material: TileShader.Material = { x, y, _, _, depth in
            let dx = x - 135
            let dy = y - 180
            let r = sqrt(dx * dx + dy * dy)
            let angle = atan2(dy, dx)
            let limit = 124 * (0.80 + 0.20 * cos(5 * angle))
            let petal = 1 - smoothstep(limit - 3, limit + 3, r)
            let dome = petal * sqrt(max(0, 1 - pow(r / limit, 2)))
            let stamen = 1 - smoothstep(9, 13, r)
            let grain = noise.fbm(x / 60, y / 60, octaves: 2)
            let edge = 1 - smoothstep(0, 14, depth)
            let height = dome * 34 + grain * 1.0 - stamen * 4
            var red = mix(rgb.r * 0.70, min(1, rgb.r * 1.14 + 0.06), dome)
            var green = mix(rgb.g * 0.66, min(1, rgb.g * 1.14 + 0.05), dome)
            var blue = mix(rgb.b * 0.70, min(1, rgb.b * 1.14 + 0.07), dome)
            red = mix(red, 0.98, stamen)
            green = mix(green, 0.80, stamen)
            blue = mix(blue, 0.30, stamen)
            red = mix(red, red * 0.7, edge)
            green = mix(green, green * 0.7, edge)
            blue = mix(blue, blue * 0.7, edge)
            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawSakura(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0xFFE9F1)),
            (0.6, UIColor(hex: 0xFBC9DA)),
            (1, UIColor(hex: 0xF29BB8))
        ])
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.8, y: size.height * 0.1),
            radius: size.height * 0.5,
            inner: UIColor.white.withAlphaComponent(0.5),
            outer: UIColor.white.withAlphaComponent(0)
        )
        // Branches reaching in from both upper corners.
        for side in [CGFloat(-1), 1] {
            let base = CGPoint(x: side < 0 ? -10 : size.width + 10, y: size.height * 0.08)
            let branch = CGMutablePath()
            branch.move(to: base)
            branch.addQuadCurve(
                to: CGPoint(x: size.width * (side < 0 ? 0.34 : 0.66), y: size.height * 0.2),
                control: CGPoint(x: size.width * (side < 0 ? 0.12 : 0.88), y: size.height * 0.02)
            )
            context.addPath(branch)
            context.setStrokeColor(UIColor(hex: 0x6B3A44).withAlphaComponent(0.55).cgColor)
            context.setLineWidth(9)
            context.strokePath()
        }
        // Blossoms, scattered and drifting down.
        for _ in 0..<60 {
            let centre = CGPoint(
                x: CGFloat.random(in: 0...size.width, using: &rng),
                y: CGFloat.random(in: 0...size.height, using: &rng)
            )
            let radius = CGFloat.random(in: 6...16, using: &rng)
            let tint = CGFloat.random(in: 0...1, using: &rng) > 0.5 ? UIColor(hex: 0xFFFFFF) : UIColor(hex: 0xFF9DBE)
            context.setFillColor(tint.withAlphaComponent(CGFloat.random(in: 0.35...0.75, using: &rng)).cgColor)
            for petal in 0..<5 {
                let angle = CGFloat(petal) * 2 * .pi / 5
                let petalCentre = CGPoint(
                    x: centre.x + cos(angle) * radius * 0.6,
                    y: centre.y + sin(angle) * radius * 0.6
                )
                context.fillEllipse(in: CGRect(
                    x: petalCentre.x - radius * 0.5,
                    y: petalCentre.y - radius * 0.5,
                    width: radius,
                    height: radius
                ))
            }
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x7A2A44), strength: 0.34)
        ArtDraw.grain(context, size: size, alpha: 0.04)
    }

    // MARK: Carnival (carnival)

    /// Striped canvas, the stripes running across a tile on a slant, a little
    /// dimpled where the stitching is.
    static func carnivalMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 34, relief: 0.9, ambient: 0.5, diffuse: 0.6,
            specular: 0.6, shininess: 34,
            shadowAlpha: 0.46, shadowRadius: 7, shadowY: 9
        )
        let material: TileShader.Material = { x, y, u, v, depth in
            let dome = pow(smoothstep(0, 70, depth), 0.6)
            let coordinate = (x + y * 0.5) / 26
            let fraction = coordinate - coordinate.rounded(.down)
            let stripe = smoothstep(0.46, 0.5, fraction) - smoothstep(0.96, 1.0, fraction)
            let weave = noise.fbm(u * 14, v * 14, octaves: 2) * 0.6
            let height = dome * 24 + stripe * 1.4 + weave
            let shade = 0.9 + 0.1 * dome
            let red = mix(rgb.r * shade, 0.98, stripe * 0.82)
            let green = mix(rgb.g * shade, 0.96, stripe * 0.82)
            let blue = mix(rgb.b * shade, 0.92, stripe * 0.82)
            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawCarnival(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x3A1A6E)),
            (1, UIColor(hex: 0x12093A))
        ])
        // A big-top sunburst, wedges alternating from a point above the field.
        let centre = CGPoint(x: size.width / 2, y: -40)
        let reach = size.height * 2
        for index in 0..<16 {
            let start = CGFloat(index) * .pi / 8
            let end = start + .pi / 8
            let wedge = CGMutablePath()
            wedge.move(to: centre)
            wedge.addLine(to: CGPoint(x: centre.x + cos(start) * reach, y: centre.y + sin(start) * reach))
            wedge.addLine(to: CGPoint(x: centre.x + cos(end) * reach, y: centre.y + sin(end) * reach))
            wedge.closeSubpath()
            context.addPath(wedge)
            let even = index.isMultiple(of: 2)
            context.setFillColor(
                (even ? UIColor(hex: 0xFF5E6C).withAlphaComponent(0.30) : UIColor(hex: 0xFFF1D6).withAlphaComponent(0.10)).cgColor
            )
            context.fillPath()
        }
        // Bunting along the top.
        context.setStrokeColor(UIColor(hex: 0xFFF1D6).withAlphaComponent(0.5).cgColor)
        context.setLineWidth(2)
        context.move(to: CGPoint(x: 0, y: 30))
        context.addLine(to: CGPoint(x: size.width, y: 30))
        context.strokePath()
        let flags = [UIColor(hex: 0xFFD23F), UIColor(hex: 0x5EE0B8), UIColor(hex: 0xFF8FA3)]
        var flag = 0
        for x in stride(from: CGFloat(-10), through: size.width + 10, by: 46) {
            let top = CGPoint(x: x, y: 30)
            let bottom = CGPoint(x: x + 24, y: 30)
            let tip = CGPoint(x: x + 12, y: 84)
            let triangle = CGMutablePath()
            triangle.move(to: top)
            triangle.addLine(to: bottom)
            triangle.addLine(to: tip)
            triangle.closeSubpath()
            context.addPath(triangle)
            context.setFillColor(flags[flag % flags.count].withAlphaComponent(0.85).cgColor)
            context.fillPath()
            flag += 1
        }
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width / 2, y: size.height * 0.2),
            radius: size.height * 0.4,
            inner: UIColor(hex: 0xFFE9A8).withAlphaComponent(0.20),
            outer: UIColor(hex: 0xFFE9A8).withAlphaComponent(0)
        )
        for _ in 0..<20 {
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            let y = CGFloat.random(in: size.height * 0.2...size.height, using: &rng)
            ArtDraw.glowDot(
                context,
                center: CGPoint(x: x, y: y),
                radius: CGFloat.random(in: 10...22, using: &rng),
                color: UIColor(hex: 0xFFE14D).withAlphaComponent(0.35)
            )
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x07031A), strength: 0.6)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }
}
