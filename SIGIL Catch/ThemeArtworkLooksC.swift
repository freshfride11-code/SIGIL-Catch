import UIKit

// Looks drawn in code, the way the first twelve are in ThemeArtwork.swift. See
// ThemeArtworkLooksA.swift for the shared pattern.

extension DrawnTheme {
    // MARK: Foundry (foundry)

    /// Riveted steel plates: a brushed face, seams between the plates, and a
    /// rivet at every corner of the plate grid.
    static func foundryMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 16, relief: 1.1, ambient: 0.44, diffuse: 0.6,
            specular: 0.8, shininess: 40,
            shadowAlpha: 0.5, shadowRadius: 6, shadowY: 8
        )
        let material: TileShader.Material = { x, y, u, v, depth in
            let dome = pow(smoothstep(0, 40, depth), 0.7)
            let seam = 1 - smoothstep(0.8, 2.2, min(abs(x - 135), abs(y - 180)))
            var rivet: Float = 0
            for rx in [Float(18), 135, 252] {
                for ry in [Float(18), 180, 342] {
                    let d = sqrt((x - rx) * (x - rx) + (y - ry) * (y - ry))
                    rivet = max(rivet, 1 - smoothstep(3, 6, d))
                }
            }
            let brush = noise.fbm(u * 1.5, v * 40, octaves: 2)
            let height = dome * 12 + rivet * 3 - seam * 2 + brush * 0.8
            let tone = 0.86 + 0.14 * brush
            let red = mix(rgb.r * tone, rgb.r * tone * 0.5, seam) + rivet * 0.1
            let green = mix(rgb.g * tone, rgb.g * tone * 0.5, seam) + rivet * 0.1
            let blue = mix(rgb.b * tone, rgb.b * tone * 0.5, seam) + rivet * 0.1
            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawFoundry(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x3A4048)),
            (0.6, UIColor(hex: 0x1F2329)),
            (1, UIColor(hex: 0x0E1014))
        ])
        // Gears turning in the dark, the teeth drawn as a ring of short bars.
        for index in 0..<6 {
            let centre = CGPoint(
                x: size.width * CGFloat.random(in: 0.1...0.9, using: &rng),
                y: size.height * CGFloat.random(in: 0.1...0.8, using: &rng)
            )
            let radius = CGFloat.random(in: 50...110, using: &rng)
            let teeth = 12
            for tooth in 0..<teeth {
                let angle = CGFloat(tooth) * 2 * .pi / CGFloat(teeth) + CGFloat(index)
                let bar = CGMutablePath()
                bar.move(to: CGPoint(x: centre.x + cos(angle) * radius, y: centre.y + sin(angle) * radius))
                bar.addLine(to: CGPoint(x: centre.x + cos(angle) * (radius + 16), y: centre.y + sin(angle) * (radius + 16)))
                context.addPath(bar)
            }
            context.addPath(circlePath(center: centre, radius: radius))
            context.setStrokeColor(UIColor(hex: 0x9AA4B0).withAlphaComponent(0.10).cgColor)
            context.setLineWidth(6)
            context.strokePath()
        }
        // The furnace glow, rising from the bottom edge.
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.5, y: size.height * 1.02),
            radius: size.height * 0.55,
            inner: UIColor(hex: 0xFF7A2A).withAlphaComponent(0.55),
            outer: UIColor(hex: 0xFF7A2A).withAlphaComponent(0)
        )
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x050608), strength: 0.6)
        ArtDraw.grain(context, size: size, alpha: 0.06)
    }

    // MARK: Sundae (sundae)

    /// A sugar-pearled candy shell: a glossy dome dotted with sugar pearls on a
    /// grid, each one a little raised bead.
    static func sundaeMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 52, relief: 0.9, ambient: 0.5, diffuse: 0.56,
            specular: 0.9, shininess: 60,
            shadowAlpha: 0.42, shadowRadius: 8, shadowY: 9
        )
        let material: TileShader.Material = { x, y, _, _, depth in
            let dome = pow(smoothstep(0, 70, depth), 0.6)
            let cellX = x - (x / 24).rounded(.down) * 24 - 12
            let cellY = y - (y / 24).rounded(.down) * 24 - 12
            let d = sqrt(cellX * cellX + cellY * cellY)
            let pearl = sqrt(max(0, 1 - pow(d / 9, 2)))
            let height = dome * 22 + pearl * 3.5
            let tone = 0.9 + 0.1 * pearl
            let red = min(1, rgb.r * tone + pearl * 0.08)
            let green = min(1, rgb.g * tone + pearl * 0.08)
            let blue = min(1, rgb.b * tone + pearl * 0.08)
            return TileShader.Sample(
                height: height,
                red: red, green: green, blue: blue,
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawSundae(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0xFFF1E3)),
            (0.6, UIColor(hex: 0xF6C9B5)),
            (1, UIColor(hex: 0xE8A894))
        ])
        // Chocolate sauce running down from the top edge.
        for _ in 0..<12 {
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            let width = CGFloat.random(in: 26...60, using: &rng)
            let length = size.height * CGFloat.random(in: 0.12...0.42, using: &rng)
            let drip = CGPath(
                roundedRect: CGRect(x: x, y: -20, width: width, height: length),
                cornerWidth: width / 2,
                cornerHeight: width / 2,
                transform: nil
            )
            context.addPath(drip)
            context.setFillColor(UIColor(hex: 0x4A2116).withAlphaComponent(0.9).cgColor)
            context.fillPath()
            context.setFillColor(UIColor(hex: 0x9A5A44).withAlphaComponent(0.6).cgColor)
            context.fillEllipse(in: CGRect(x: x + width * 0.2, y: -20 + length * 0.7, width: width * 0.25, height: width * 0.25))
        }
        // Cherries on a few of the drips.
        for _ in 0..<5 {
            let centre = CGPoint(
                x: CGFloat.random(in: 40...(size.width - 40), using: &rng),
                y: size.height * CGFloat.random(in: 0.7...0.92, using: &rng)
            )
            ArtDraw.glowDot(context, center: centre, radius: 40, color: UIColor(hex: 0xFF4D6D).withAlphaComponent(0.25))
            context.setFillColor(UIColor(hex: 0xD72E4E).cgColor)
            context.fillEllipse(in: CGRect(x: centre.x - 14, y: centre.y - 14, width: 28, height: 28))
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x6A2A24), strength: 0.36)
        ArtDraw.grain(context, size: size, alpha: 0.04)
    }

    // MARK: Neon diner (diner)

    /// A checkerboard inlay of white and the element's colour, each square
    /// edged and set into a polished, chrome-bright face.
    static func dinerMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 30, relief: 0.9, ambient: 0.5, diffuse: 0.56,
            specular: 1.0, shininess: 70,
            shadowAlpha: 0.46, shadowRadius: 7, shadowY: 9
        )
        let material: TileShader.Material = { x, y, _, _, depth in
            let column = (x / 30).rounded(.down)
            let row = (y / 30).rounded(.down)
            let coloured: Float = (Int(column) + Int(row)) % 2 == 0 ? 1 : 0
            let fx = x - column * 30
            let fy = y - row * 30
            let edge = 1 - smoothstep(0.8, 2.4, min(min(fx, 30 - fx), min(fy, 30 - fy)))
            let dome = pow(smoothstep(0, 80, depth), 0.6)
            let height = dome * 22 - edge * 2
            let red = mix(0.96, rgb.r, coloured) * (1 - edge * 0.4)
            let green = mix(0.96, rgb.g, coloured) * (1 - edge * 0.4)
            let blue = mix(0.96, rgb.b, coloured) * (1 - edge * 0.4)
            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawDiner(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x3A0C1E)),
            (0.6, UIColor(hex: 0x1A0712)),
            (1, UIColor(hex: 0x0A0306))
        ])
        // Checkerboard floor in the lower part of the field.
        let floorTop = size.height * 0.62
        let square: CGFloat = 60
        var row = 0
        var y = floorTop
        while y < size.height {
            var column = 0
            var x: CGFloat = 0
            while x < size.width {
                let white = (row + column).isMultiple(of: 2)
                context.setFillColor(
                    (white ? UIColor.white.withAlphaComponent(0.85) : UIColor.black).cgColor
                )
                context.fill(CGRect(x: x, y: y, width: square, height: square))
                x += square
                column += 1
            }
            y += square
            row += 1
        }
        // Neon tubes above, pink and cyan, with a glow each.
        for (index, colour) in [UIColor(hex: 0xFF4FA0), UIColor(hex: 0x2EE0FF)].enumerated() {
            let y = size.height * (0.12 + 0.08 * CGFloat(index))
            let tube = CGMutablePath()
            tube.move(to: CGPoint(x: size.width * 0.2, y: y))
            tube.addQuadCurve(
                to: CGPoint(x: size.width * 0.8, y: y),
                control: CGPoint(x: size.width * 0.5, y: y + 40)
            )
            context.addPath(tube)
            context.setStrokeColor(colour.withAlphaComponent(0.8).cgColor)
            context.setLineWidth(6)
            context.strokePath()
            ArtDraw.glowDot(
                context,
                center: CGPoint(x: size.width * 0.5, y: y + 20),
                radius: size.width * 0.6,
                color: colour.withAlphaComponent(0.25)
            )
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x060106), strength: 0.6)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    // MARK: Velvet stage (velvet)

    /// Velvet folded in soft drapes: the pile catches light on the crests of
    /// each fold and goes dark in the valleys between them.
    static func velvetMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 36, relief: 0.9, ambient: 0.6, diffuse: 0.5,
            specular: 0.25, shininess: 12,
            shadowAlpha: 0.44, shadowRadius: 8, shadowY: 9
        )
        let material: TileShader.Material = { _, _, u, v, depth in
            let dome = pow(smoothstep(0, 90, depth), 0.6)
            let warp = noise.fbm(u * 2, v * 2, octaves: 2) * 1.4
            let fold = sin((u * 9 + warp) * .pi)
            let pile = noise.fbm(u * 24, v * 24, octaves: 1) * 0.6
            let height = dome * 20 + fold * 2.4 + pile
            let crest = fold * 0.5 + 0.5
            let tone = 0.62 + 0.38 * crest
            let red = rgb.r * tone * (0.94 + 0.06 * pile)
            let green = rgb.g * tone * (0.94 + 0.06 * pile)
            let blue = rgb.b * tone * (0.94 + 0.06 * pile)
            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawVelvet(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x5C0E1C)),
            (1, UIColor(hex: 0x1E0309))
        ])
        // Curtain drapes: a dozen soft folds, alternately lit and in shadow.
        let drapes = 12
        for index in 0..<drapes {
            let x = size.width * CGFloat(index) / CGFloat(drapes - 1)
            let fold = CGMutablePath()
            fold.move(to: CGPoint(x: x - 30, y: 0))
            fold.addCurve(
                to: CGPoint(x: x - 20, y: size.height),
                control1: CGPoint(x: x + 24, y: size.height * 0.3),
                control2: CGPoint(x: x - 46, y: size.height * 0.7)
            )
            context.addPath(fold)
            context.setStrokeColor(
                (index.isMultiple(of: 2) ? UIColor(hex: 0x000000) : UIColor(hex: 0xC8364A))
                    .withAlphaComponent(0.20).cgColor
            )
            context.setLineWidth(size.width / CGFloat(drapes) * 0.9)
            context.strokePath()
        }
        // A gold valance across the top.
        ArtDraw.vertical(context, rect: CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.1), stops: [
            (0, UIColor(hex: 0xFFE08A)),
            (1, UIColor(hex: 0xB8862B))
        ])
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.5, y: size.height * 0.55),
            radius: size.height * 0.5,
            inner: UIColor(hex: 0xFFD08A).withAlphaComponent(0.18),
            outer: UIColor(hex: 0xFFD08A).withAlphaComponent(0)
        )
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x12010A), strength: 0.66)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    // MARK: Patina (copper)

    /// Hammered copper: a field of dents, each a soft dish, with verdigris
    /// settling into the low places.
    static func copperMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 28, relief: 1.2, ambient: 0.46, diffuse: 0.6,
            specular: 0.6, shininess: 35,
            shadowAlpha: 0.46, shadowRadius: 7, shadowY: 8
        )
        let material: TileShader.Material = { x, y, u, v, depth in
            let dome = pow(smoothstep(0, 100, depth), 0.6)
            let cx = (x / 46).rounded(.down)
            let cy = (y / 46).rounded(.down)
            var dent: Float = 0
            for dx in -1...1 {
                for dy in -1...1 {
                    let gx = cx + Float(dx)
                    let gy = cy + Float(dy)
                    let px = gx * 46 + DrawnTheme.batchHash(Int(gx), Int(gy)) * 46
                    let py = gy * 46 + DrawnTheme.batchHash(Int(gy) + 91, Int(gx)) * 46
                    let d = sqrt((x - px) * (x - px) + (y - py) * (y - py))
                    dent = max(dent, 1 - smoothstep(6, 15, d))
                }
            }
            let patina = smoothstep(0.12, 0.34, noise.fbm(u * 3, v * 3, octaves: 3))
            let height = dome * 18 - dent * 6 + noise.fbm(u * 8, v * 8, octaves: 1) * 0.8
            let shine = 0.9 + 0.1 * (1 - dent)
            let red = mix(rgb.r * shine, 0.22, patina * 0.7)
            let green = mix(rgb.g * shine, 0.62, patina * 0.7)
            let blue = mix(rgb.b * shine, 0.55, patina * 0.7)
            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawCopper(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x2E7F78)),
            (0.7, UIColor(hex: 0x14514D)),
            (1, UIColor(hex: 0x0A2A28))
        ])
        // Verdigris streaks running down the metal.
        for _ in 0..<18 {
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            ArtDraw.linear(context, from: CGPoint(x: x, y: 0), to: CGPoint(x: x, y: size.height), stops: [
                (0, UIColor(hex: 0x8FFFE0).withAlphaComponent(0)),
                (0.5, UIColor(hex: 0x8FFFE0).withAlphaComponent(0.10)),
                (1, UIColor(hex: 0x8FFFE0).withAlphaComponent(0))
            ])
        }
        // Copper glints scattered through the green.
        for _ in 0..<26 {
            ArtDraw.glowDot(
                context,
                center: CGPoint(
                    x: CGFloat.random(in: 0...size.width, using: &rng),
                    y: CGFloat.random(in: 0...size.height, using: &rng)
                ),
                radius: CGFloat.random(in: 18...46, using: &rng),
                color: UIColor(hex: 0xE8A070).withAlphaComponent(0.16)
            )
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x021211), strength: 0.6)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }
}
