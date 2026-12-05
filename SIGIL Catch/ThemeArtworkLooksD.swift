import UIKit

// Looks drawn in code, the way the first twelve are in ThemeArtwork.swift. See
// ThemeArtworkLooksA.swift for the shared pattern.

extension DrawnTheme {
    // MARK: Honeycomb (honeycomb)

    /// Honeycomb cells: three waves at sixty degrees to each other meet in
    /// hexagonal peaks, each a raised honey cell with a dark gap between.
    static func honeycombMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 24, relief: 1.1, ambient: 0.46, diffuse: 0.6,
            specular: 0.6, shininess: 36,
            shadowAlpha: 0.44, shadowRadius: 6, shadowY: 8
        )
        let material: TileShader.Material = { x, y, _, _, depth in
            let k: Float = 2 * .pi / 40
            let wave1 = cos(x * k)
            let wave2 = cos((x * 0.5 + y * 0.866) * k)
            let wave3 = cos((x * 0.5 - y * 0.866) * k)
            let comb = (wave1 + wave2 + wave3) / 3
            let cell = smoothstep(-0.2, 0.7, comb)
            let dome = pow(smoothstep(0, 80, depth), 0.6)
            let height = cell * 20 + dome * 8
            let tone = 0.82 + 0.18 * cell
            let red = mix(rgb.r * 0.5, rgb.r * tone, cell)
            let green = mix(rgb.g * 0.5, rgb.g * tone, cell)
            let blue = mix(rgb.b * 0.5, rgb.b * tone, cell)
            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawHoneycomb(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0xE8A03A)),
            (0.6, UIColor(hex: 0xA8610E)),
            (1, UIColor(hex: 0x4A2406))
        ])
        // A honeycomb of outlines across the whole backdrop.
        let radius: CGFloat = 34
        let rowHeight = radius * 1.5
        let width = radius * CGFloat(3).squareRoot()
        var row = 0
        var y: CGFloat = -radius
        while y < size.height + radius {
            var x: CGFloat = -width
            if row.isMultiple(of: 2) == false { x += width / 2 }
            while x < size.width + width {
                context.addPath(honeycombHexagon(center: CGPoint(x: x, y: y), radius: radius))
                context.setStrokeColor(UIColor(hex: 0xFFE7A0).withAlphaComponent(0.16).cgColor)
                context.setLineWidth(2)
                context.strokePath()
                x += width
            }
            y += rowHeight
            row += 1
        }
        // Honey pooling near the bottom edge.
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.5, y: size.height * 1.02),
            radius: size.height * 0.5,
            inner: UIColor(hex: 0xFFD35A).withAlphaComponent(0.42),
            outer: UIColor(hex: 0xFFD35A).withAlphaComponent(0)
        )
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x2A1204), strength: 0.5)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    private static func honeycombHexagon(center: CGPoint, radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for corner in 0..<6 {
            let angle = CGFloat(corner) * .pi / 3 + .pi / 6
            let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            if corner == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }

    // MARK: Boardwalk (boardwalk)

    /// Weathered planks running across the tile, each a shade apart from the
    /// next, the grain running along them and a dark seam between.
    static func boardwalkMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 22, relief: 1.0, ambient: 0.52, diffuse: 0.6,
            specular: 0.2, shininess: 15,
            shadowAlpha: 0.48, shadowRadius: 7, shadowY: 9
        )
        let material: TileShader.Material = { x, y, u, v, depth in
            let dome = pow(smoothstep(0, 130, depth), 0.6)
            let plank: Float = 30
            let row = (y / plank).rounded(.down)
            let fy = y - row * plank
            let seam = 1 - smoothstep(0.8, 2, min(fy, plank - fy))
            let tone = 0.9 + 0.2 * DrawnTheme.batchHash(Int(row), 3)
            let grain = noise.fbm(u * 3, v * 60, octaves: 2)
            let height = dome * 20 - seam * 3 + grain * 1.0
            let red = rgb.r * tone * (0.9 + 0.1 * grain) * (1 - seam * 0.5)
            let green = rgb.g * tone * (0.9 + 0.1 * grain) * (1 - seam * 0.5)
            let blue = rgb.b * tone * (0.9 + 0.1 * grain) * (1 - seam * 0.5)
            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawBoardwalk(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        // The sky at dusk, over a sea that reaches up to the pier.
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x6A3A8A)),
            (0.42, UIColor(hex: 0xFF9A6B)),
            (0.58, UIColor(hex: 0xFFC79A)),
            (0.62, UIColor(hex: 0x1E5A8A)),
            (1, UIColor(hex: 0x0A2A46))
        ])
        // The sun, half set behind the water.
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.5, y: size.height * 0.58),
            radius: size.width * 0.6,
            inner: UIColor(hex: 0xFFE7A8).withAlphaComponent(0.55),
            outer: UIColor(hex: 0xFFE7A8).withAlphaComponent(0)
        )
        context.setFillColor(UIColor(hex: 0xFFF1C4).cgColor)
        context.fillEllipse(in: CGRect(
            x: size.width * 0.5 - 60,
            y: size.height * 0.58 - 60,
            width: 120,
            height: 120
        ))
        // Ripples of light on the water.
        for index in 0..<14 {
            let y = size.height * (0.66 + 0.024 * CGFloat(index))
            let ripple = CGMutablePath()
            ripple.move(to: CGPoint(x: size.width * 0.2, y: y))
            ripple.addLine(to: CGPoint(x: size.width * 0.8, y: y))
            context.addPath(ripple)
            context.setStrokeColor(UIColor(hex: 0xFFE7A8).withAlphaComponent(0.10 + 0.01 * CGFloat(index)).cgColor)
            context.setLineWidth(CGFloat.random(in: 2...4, using: &rng))
            context.strokePath()
        }
        // Pier posts standing out of the water along the bottom.
        var x: CGFloat = 0
        while x < size.width {
            context.setFillColor(UIColor(hex: 0x1A1220).withAlphaComponent(0.9).cgColor)
            context.fill(CGRect(x: x, y: size.height * 0.9, width: 14, height: size.height * 0.1))
            x += 80
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x0A0410), strength: 0.5)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    // MARK: Stained glass (stained)

    /// Leaded glass: each pane lit from behind in its own shade of the element
    /// colour, and the lead between the panes standing a little proud.
    static func stainedMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 22, relief: 0.6, ambient: 0.6, diffuse: 0.5,
            specular: 0.9, shininess: 30,
            shadowAlpha: 0.40, shadowRadius: 7, shadowY: 8
        )
        let material: TileShader.Material = { x, y, _, _, _ in
            let cell: Float = 70
            let cx = (x / cell).rounded(.down)
            let cy = (y / cell).rounded(.down)
            let fx = x - cx * cell
            let fy = y - cy * cell
            let lead = 1 - smoothstep(2, 5, min(min(fx, cell - fx), min(fy, cell - fy)))
            let pane = DrawnTheme.batchHash(Int(cx), Int(cy))
            let glow = 0.55 + 0.6 * pane
            let red = rgb.r * glow * (1 - lead) + 0.06 * lead
            let green = rgb.g * glow * (1 - lead) + 0.06 * lead
            let blue = rgb.b * glow * (1 - lead) + 0.06 * lead
            return TileShader.Sample(
                height: lead * 2.5,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawStained(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x1A1030)),
            (1, UIColor(hex: 0x07040F))
        ])
        // A cathedral window: panes of colour in a grid, lead between them.
        let paneColours = [
            UIColor(hex: 0xC2185B), UIColor(hex: 0x1565C0), UIColor(hex: 0xF9A825),
            UIColor(hex: 0x2E7D32), UIColor(hex: 0x6A1B9A), UIColor(hex: 0xEF6C00)
        ]
        let pane: CGFloat = 90
        var row = 0
        var y: CGFloat = 0
        while y < size.height {
            var column = 0
            var x: CGFloat = 0
            while x < size.width {
                let colour = paneColours[(row * 3 + column) % paneColours.count]
                context.setFillColor(colour.withAlphaComponent(0.42).cgColor)
                context.fill(CGRect(x: x + 3, y: y + 3, width: pane - 6, height: pane - 6))
                x += pane
                column += 1
            }
            y += pane
            row += 1
        }
        // Light coming through the window in beams.
        for index in 0..<5 {
            let x = size.width * (0.1 + 0.2 * CGFloat(index))
            let beam = CGMutablePath()
            beam.move(to: CGPoint(x: x, y: 0))
            beam.addLine(to: CGPoint(x: x + 60, y: 0))
            beam.addLine(to: CGPoint(x: x + 220, y: size.height))
            beam.addLine(to: CGPoint(x: x + 120, y: size.height))
            beam.closeSubpath()
            context.addPath(beam)
            context.setFillColor(UIColor(hex: 0xFFF4D0).withAlphaComponent(0.05).cgColor)
            context.fillPath()
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x03010A), strength: 0.66)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    // MARK: Sky islands (skyisle)

    /// Soft clouds, puffed and brightened where the light falls on them, each
    /// one a layer of blurred bumps rather than a painted shape.
    static func skyIslandMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 70, relief: 0.7, ambient: 0.7, diffuse: 0.4,
            specular: 0.0, shininess: 10,
            shadowAlpha: 0.34, shadowRadius: 9, shadowY: 10
        )
        let material: TileShader.Material = { _, _, u, v, depth in
            let puff = smoothstep(0.05, 0.45, noise.fbm(u * 2.5, v * 3.5, octaves: 3))
            let dome = pow(smoothstep(0, 100, depth), 0.6)
            let height = puff * 28 + dome * 6
            let lift = puff * 0.2
            let red = min(1, rgb.r * 0.8 + 0.2 * puff + lift)
            let green = min(1, rgb.g * 0.8 + 0.2 * puff + lift)
            let blue = min(1, rgb.b * 0.8 + 0.2 * puff + lift)
            return TileShader.Sample(
                height: height,
                red: red, green: green, blue: blue,
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawSkyIsland(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x3E9BEA)),
            (0.6, UIColor(hex: 0x9ED8FF)),
            (1, UIColor(hex: 0xE4F6FF))
        ])
        // Clouds drifting across the sky.
        for _ in 0..<14 {
            let x = CGFloat.random(in: -40...size.width, using: &rng)
            let y = size.height * CGFloat.random(in: 0.05...0.9, using: &rng)
            let puffs = Int.random(in: 3...5, using: &rng)
            for _ in 0..<puffs {
                let radius = CGFloat.random(in: 30...70, using: &rng)
                context.setFillColor(UIColor.white.withAlphaComponent(0.55).cgColor)
                context.fillEllipse(in: CGRect(
                    x: x + CGFloat.random(in: -40...80, using: &rng) - radius,
                    y: y + CGFloat.random(in: -20...20, using: &rng) - radius * 0.6,
                    width: radius * 2,
                    height: radius * 1.2
                ))
            }
        }
        // Floating islands, grass on top and rock beneath.
        for index in 0..<3 {
            let centre = CGPoint(
                x: size.width * (0.25 + 0.25 * CGFloat(index)),
                y: size.height * CGFloat.random(in: 0.38...0.7, using: &rng)
            )
            let width = CGFloat.random(in: 120...180, using: &rng)
            let rock = CGMutablePath()
            rock.move(to: CGPoint(x: centre.x - width / 2, y: centre.y))
            rock.addLine(to: CGPoint(x: centre.x + width / 2, y: centre.y))
            rock.addLine(to: CGPoint(x: centre.x, y: centre.y + width * 0.7))
            rock.closeSubpath()
            context.addPath(rock)
            context.setFillColor(UIColor(hex: 0x6B4A2E).withAlphaComponent(0.9).cgColor)
            context.fillPath()
            context.setFillColor(UIColor(hex: 0x7BD36A).cgColor)
            context.fillEllipse(in: CGRect(x: centre.x - width / 2, y: centre.y - 12, width: width, height: 24))
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x2A6CA8), strength: 0.3)
        ArtDraw.grain(context, size: size, alpha: 0.03)
    }

    // MARK: Bubblegum (bubblegum)

    /// Glossy gum with a dimple at each point of a grid, the dimples catching
    /// light along their rims like a wrapped sweet.
    static func bubblegumMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 52, relief: 0.9, ambient: 0.5, diffuse: 0.56,
            specular: 0.9, shininess: 60,
            shadowAlpha: 0.42, shadowRadius: 8, shadowY: 9
        )
        let material: TileShader.Material = { x, y, _, _, depth in
            let dome = pow(smoothstep(0, 80, depth), 0.6)
            let fx = x - (x / 22).rounded(.down) * 22 - 11
            let fy = y - (y / 22).rounded(.down) * 22 - 11
            let d = sqrt(fx * fx + fy * fy)
            let dimple = 1 - smoothstep(0, 10, d)
            let height = dome * 28 - dimple * 4
            let rim = dimple * (1 - dimple) * 4
            let tone = 0.92 + 0.08 * dimple
            let red = min(1, rgb.r * tone + rim * 0.12)
            let green = min(1, rgb.g * tone + rim * 0.12)
            let blue = min(1, rgb.b * tone + rim * 0.12)
            return TileShader.Sample(
                height: height,
                red: red, green: green, blue: blue,
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawBubblegum(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0xFFB6E1)),
            (1, UIColor(hex: 0xB9A6FF))
        ])
        // Polka dots, in rows that alternate.
        let spacing: CGFloat = 54
        var row = 0
        var y: CGFloat = 0
        while y < size.height + spacing {
            var x: CGFloat = row.isMultiple(of: 2) ? 0 : spacing / 2
            while x < size.width + spacing {
                context.setFillColor(UIColor.white.withAlphaComponent(0.22).cgColor)
                context.fillEllipse(in: CGRect(x: x - 9, y: y - 9, width: 18, height: 18))
                x += spacing
            }
            y += spacing
            row += 1
        }
        // A glossy highlight arching across the top.
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.3, y: size.height * 0.15),
            radius: size.height * 0.45,
            inner: UIColor.white.withAlphaComponent(0.35),
            outer: UIColor.white.withAlphaComponent(0)
        )
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x3A1A5A), strength: 0.4)
        ArtDraw.grain(context, size: size, alpha: 0.04)
    }
}
