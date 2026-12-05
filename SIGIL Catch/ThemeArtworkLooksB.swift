import UIKit

// Looks drawn in code, the way the first twelve are in ThemeArtwork.swift. See
// ThemeArtworkLooksA.swift for the shared pattern.

extension DrawnTheme {
    // MARK: Pixel arcade (pixel)

    /// Blocks of pixels, each a bevelled stud with a lit top-left edge.
    static func pixelMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 6, relief: 1.6, ambient: 0.50, diffuse: 0.55,
            specular: 0.10, shininess: 10,
            shadowAlpha: 0.50, shadowRadius: 4, shadowY: 6
        )
        let material: TileShader.Material = { x, y, _, _, _ in
            let block: Float = 18
            let cellX = (x / block).rounded(.down)
            let cellY = (y / block).rounded(.down)
            let fx = x - cellX * block
            let fy = y - cellY * block
            let inset = min(min(fx, block - fx), min(fy, block - fy))
            let stud = smoothstep(0, 4, inset)
            let tone = 1 + (DrawnTheme.batchHash(Int(cellX), Int(cellY)) - 0.5) * 0.16
            let lit = (1 - smoothstep(0, 1.5, min(fx, fy))) * 0.25
            let red = rgb.r * tone * mix(0.55, 1, stud) + lit
            let green = rgb.g * tone * mix(0.55, 1, stud) + lit
            let blue = rgb.b * tone * mix(0.55, 1, stud) + lit
            return TileShader.Sample(
                height: stud * 5,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawPixel(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x1B1F4B)),
            (0.6, UIColor(hex: 0x0E1233)),
            (1, UIColor(hex: 0x070A1C))
        ])
        // Stars, each a single square of pixels.
        for _ in 0..<70 {
            let x = (CGFloat.random(in: 0...size.width, using: &rng) / 8).rounded(.down) * 8
            let y = (CGFloat.random(in: 0...size.height, using: &rng) / 8).rounded(.down) * 8
            context.setFillColor(UIColor(hex: 0xFFF6C8).withAlphaComponent(CGFloat.random(in: 0.3...0.9, using: &rng)).cgColor)
            context.fill(CGRect(x: x, y: y, width: 8, height: 8))
        }
        // A blocky skyline at the bottom, built from the same pixels.
        var x: CGFloat = 0
        while x < size.width {
            let columnHeight = (size.height * CGFloat.random(in: 0.10...0.22, using: &rng) / 8).rounded(.up) * 8
            context.setFillColor(UIColor(hex: 0x2A2F6E).cgColor)
            context.fill(CGRect(x: x, y: size.height - columnHeight, width: 40, height: columnHeight))
            x += 40
        }
        // Scanlines, as on an old screen.
        var line: CGFloat = 0
        while line < size.height {
            context.setFillColor(UIColor.black.withAlphaComponent(0.12).cgColor)
            context.fill(CGRect(x: 0, y: line, width: size.width, height: 3))
            line += 6
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x03040E), strength: 0.6)
    }

    // MARK: Bamboo grove (bamboo)

    /// A bamboo stalk: round across its width, with a ring at each joint.
    static func bambooMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 50, relief: 1.4, ambient: 0.5, diffuse: 0.6,
            specular: 0.5, shininess: 30,
            shadowAlpha: 0.44, shadowRadius: 8, shadowY: 9
        )
        let material: TileShader.Material = { x, y, _, _, _ in
            let across = (x / 270) * 2 - 1
            let round = sqrt(max(0, 1 - across * across))
            let segment: Float = 120
            let along = y - (y / segment).rounded(.down) * segment
            let joint = 1 - smoothstep(0, 6, along)
            let fibre = noise.fbm(x / 40, y / 240, octaves: 2)
            let height = round * 30 + joint * 3 + fibre * 0.8
            let shade = 0.42 + 0.58 * round
            let glint = pow(max(0, 1 - abs(across + 0.35) * 5), 2) * 0.18
            let darkJoint = 1 - joint * 0.45
            let red = rgb.r * shade * darkJoint + glint
            let green = rgb.g * shade * darkJoint + glint
            let blue = rgb.b * shade * darkJoint + glint
            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawBamboo(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0xD9F2D0)),
            (0.45, UIColor(hex: 0x8CC29A)),
            (1, UIColor(hex: 0x21402E))
        ])
        // Stalks standing through the mist, each with its joints.
        for index in 0..<9 {
            let x = size.width * (CGFloat(index) / 8) + CGFloat.random(in: -30...30, using: &rng)
            let width = CGFloat.random(in: 40...70, using: &rng)
            context.setFillColor(UIColor(hex: 0x3E7A4A).withAlphaComponent(0.42).cgColor)
            context.fill(CGRect(x: x, y: 0, width: width, height: size.height))
            var joint: CGFloat = CGFloat.random(in: 0...120, using: &rng)
            while joint < size.height {
                context.setFillColor(UIColor(hex: 0x1C3A26).withAlphaComponent(0.35).cgColor)
                context.fill(CGRect(x: x, y: joint, width: width, height: 6))
                joint += 220 + CGFloat.random(in: -30...30, using: &rng)
            }
        }
        // Mist rolling in low down.
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.5, y: size.height * 0.85),
            radius: size.height * 0.45,
            inner: UIColor(hex: 0xEAFFF0).withAlphaComponent(0.34),
            outer: UIColor(hex: 0xEAFFF0).withAlphaComponent(0)
        )
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x0B1F12), strength: 0.5)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    // MARK: Mosaic (mosaic)

    /// Tesserae set in grout: each small stone a little dome, its colour a
    /// shade apart from the next, the grout dark between them.
    static func mosaicMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 26, relief: 1.5, ambient: 0.46, diffuse: 0.6,
            specular: 0.2, shininess: 16,
            shadowAlpha: 0.46, shadowRadius: 6, shadowY: 8
        )
        let material: TileShader.Material = { x, y, _, _, depth in
            let tessera: Float = 16
            let cellX = (x / tessera).rounded(.down)
            let cellY = (y / tessera).rounded(.down)
            let fx = (x - cellX * tessera) / tessera - 0.5
            let fy = (y - cellY * tessera) / tessera - 0.5
            let jx = (DrawnTheme.batchHash(Int(cellX), Int(cellY)) - 0.5) * 0.3
            let jy = (DrawnTheme.batchHash(Int(cellY), Int(cellX) + 7) - 0.5) * 0.3
            let d = sqrt((fx - jx) * (fx - jx) + (fy - jy) * (fy - jy))
            let stone = 1 - smoothstep(0.30, 0.46, d)
            let dome = pow(smoothstep(0, 60, depth), 0.6)
            let tint = 0.9 + 0.2 * DrawnTheme.batchHash(Int(cellX) * 3, Int(cellY) * 5)
            let height = stone * 9 + dome * 10 + noise.fbm(x / 80, y / 80, octaves: 1) * 0.6
            let red = mix(rgb.r * 0.35, rgb.r * tint, stone)
            let green = mix(rgb.g * 0.35, rgb.g * tint, stone)
            let blue = mix(rgb.b * 0.35, rgb.b * tint, stone)
            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawMosaic(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0xC2683A)),
            (1, UIColor(hex: 0x6A2A14))
        ])
        // A diamond lattice set in blue-green stone.
        let spacing: CGFloat = 64
        for row in 0...Int(size.height / spacing) {
            for column in 0...Int(size.width / spacing) {
                let cx = CGFloat(column) * spacing + (row.isMultiple(of: 2) ? 0 : spacing / 2)
                let cy = CGFloat(row) * spacing
                let r: CGFloat = 16
                let diamond = CGMutablePath()
                diamond.move(to: CGPoint(x: cx, y: cy - r))
                diamond.addLine(to: CGPoint(x: cx + r, y: cy))
                diamond.addLine(to: CGPoint(x: cx, y: cy + r))
                diamond.addLine(to: CGPoint(x: cx - r, y: cy))
                diamond.closeSubpath()
                context.addPath(diamond)
                context.setFillColor(UIColor(hex: 0x2E7C8C).withAlphaComponent(0.45).cgColor)
                context.fillPath()
            }
        }
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.5, y: size.height * 0.4),
            radius: size.height * 0.5,
            inner: UIColor(hex: 0xFFC48A).withAlphaComponent(0.20),
            outer: UIColor(hex: 0xFFC48A).withAlphaComponent(0)
        )
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x2A0E04), strength: 0.5)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    // MARK: Amber (amber)

    /// Warm resin, lit through from the middle, with two insects trapped
    /// inside it as dark inclusions.
    static func amberMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 48, relief: 1.1, ambient: 0.42, diffuse: 0.62,
            specular: 1.0, shininess: 80,
            shadowAlpha: 0.42, shadowRadius: 8, shadowY: 9
        )
        let material: TileShader.Material = { x, y, u, v, depth in
            let lens = pow(smoothstep(0, 120, depth), 0.5)
            let dx = (x - 135) / 135
            let dy = (y - 180) / 180
            let core = max(0, 1 - sqrt(dx * dx + dy * dy))
            let first = 1 - smoothstep(9, 11, sqrt((x - 90) * (x - 90) + (y - 140) * (y - 140)))
            let second = 1 - smoothstep(6, 8, sqrt((x - 180) * (x - 180) + (y - 230) * (y - 230)))
            let inclusion = max(first, second)
            let height = lens * 34 + noise.fbm(u * 3, v * 3, octaves: 2) * 1.2
            let red = min(1, rgb.r * 1.1 + 0.05)
            let green = rgb.g * (0.6 + 0.4 * core)
            let blue = rgb.b * 0.35
            return TileShader.Sample(
                height: height,
                red: mix(min(1, red * (0.8 + 0.4 * core)), 0.12, inclusion * 0.9),
                green: mix(green, 0.08, inclusion * 0.9),
                blue: mix(blue, 0.05, inclusion * 0.9),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawAmber(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0xF0A53A)),
            (0.6, UIColor(hex: 0xB86A18)),
            (1, UIColor(hex: 0x4A2608))
        ])
        // Sunlight coming down through the resin.
        let sun = CGPoint(x: size.width * 0.5, y: -40)
        for index in 0..<10 {
            let start = CGFloat(index) * .pi / 5 + CGFloat.random(in: -0.05...0.05, using: &rng)
            let ray = CGMutablePath()
            ray.move(to: sun)
            ray.addLine(to: CGPoint(x: sun.x + cos(start) * size.height * 2, y: sun.y + sin(start) * size.height * 2))
            ray.addLine(to: CGPoint(x: sun.x + cos(start + 0.09) * size.height * 2, y: sun.y + sin(start + 0.09) * size.height * 2))
            ray.closeSubpath()
            context.addPath(ray)
            context.setFillColor(UIColor(hex: 0xFFE7A0).withAlphaComponent(0.07).cgColor)
            context.fillPath()
        }
        // Dappled light blobs of warmth across the amber.
        for _ in 0..<14 {
            ArtDraw.glowDot(
                context,
                center: CGPoint(
                    x: CGFloat.random(in: 0...size.width, using: &rng),
                    y: CGFloat.random(in: 0...size.height, using: &rng)
                ),
                radius: CGFloat.random(in: 40...110, using: &rng),
                color: UIColor(hex: 0xFFF0B8).withAlphaComponent(0.18)
            )
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x2A1404), strength: 0.55)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    // MARK: Lantern night (lantern)

    /// A paper lantern: rounded in its width, ribbed, and lit from inside so
    /// the middle glows and the edges fall off.
    static func lanternMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 70, relief: 1.0, ambient: 0.52, diffuse: 0.52,
            specular: 0.25, shininess: 20,
            shadowAlpha: 0.38, shadowRadius: 8, shadowY: 9
        )
        let material: TileShader.Material = { x, y, _, _, _ in
            let across = (x - 135) / 135
            let bulge = sqrt(max(0, 1 - across * across))
            let ribs = cos((x - 135) / 22)
            let glow = 1 - smoothstep(0, 150, sqrt((x - 135) * (x - 135) + (y - 180) * (y - 180) * 0.6))
            let height = bulge * 30 + ribs * 1.6
            let red = mix(rgb.r * 0.6, min(1, rgb.r * 1.15), glow)
            let green = mix(rgb.g * 0.6, min(1, rgb.g * 1.15), glow)
            let blue = mix(rgb.b * 0.6, min(1, rgb.b * 1.15), glow)
            let rim = 1 - smoothstep(0, 20, bulge * 40)
            return TileShader.Sample(
                height: height,
                red: min(1, red * (1 - rim * 0.3)),
                green: min(1, green * (1 - rim * 0.3)),
                blue: min(1, blue * (1 - rim * 0.3)),
                alpha: 1
            )
        }
        return (surface, material)
    }

    static func drawLantern(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x2A0B2E)),
            (0.55, UIColor(hex: 0x7A2C3A)),
            (0.85, UIColor(hex: 0xE58A4A)),
            (1, UIColor(hex: 0xF0C070))
        ])
        // Strings of lanterns hanging across the sky.
        for _ in 0..<7 {
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            let y = size.height * CGFloat.random(in: 0.18...0.62, using: &rng)
            ArtDraw.glowDot(
                context,
                center: CGPoint(x: x, y: y),
                radius: CGFloat.random(in: 60...110, using: &rng),
                color: UIColor(hex: 0xFFB35C).withAlphaComponent(0.35)
            )
            context.setFillColor(UIColor(hex: 0xFFC27A).withAlphaComponent(0.92).cgColor)
            context.fillEllipse(in: CGRect(x: x - 16, y: y - 22, width: 32, height: 44))
        }
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.5, y: size.height * 1.0),
            radius: size.height * 0.5,
            inner: UIColor(hex: 0xFFD79A).withAlphaComponent(0.35),
            outer: UIColor(hex: 0xFFD79A).withAlphaComponent(0)
        )
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x12040E), strength: 0.5)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }
}
