import UIKit

/// Looks whose tiles and backdrop are drawn in code rather than shipped as
/// textures in Assets.xcassets/Themes.
///
/// Every tile goes through `TileShader`: a height field is built for the
/// material, then lit from the top left, exactly as
/// tools/theme_art/make_theme_art.py does it. That is what makes a tile read as
/// a pearl or a slab of sandstone instead of a coloured rounded rectangle —
/// the shape comes from the surface's own bumps, so its highlights and shadows
/// fall where a real object's would. Tiles land in the art script's frame
/// (270 x 360 inside 36 px of shadow padding) and backdrops at 780 x 1688, so
/// generated and drawn looks draw identically on the field.
enum DrawnTheme: String, CaseIterable, Equatable {
    case deepSea
    case volcano
    case circuit
    case grove
    case desert
    case paper

    /// 3x of a 90 x 120 pt tile, plus the shadow padding (PAD in the art script).
    static let tileSize = CGSize(width: CGFloat(TileShader.width), height: CGFloat(TileShader.height))
    /// 2x of a phone screen, the size the generated backgrounds are saved at.
    static let backgroundSize = CGSize(width: 780, height: 1688)

    private var index: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }

    private var seed: UInt64 {
        3_100 &+ UInt64(index) &* 7_919
    }

    // MARK: Tile art

    func tileImage(color: UIColor, element: Int) -> UIImage {
        let rgb = color.rgbFloat
        let noise = NoiseSet(seed: seed &+ UInt64(max(0, element)) &* 1_033)
        let (surface, material) = material(rgb: rgb, noise: noise, element: element)
        return TileShader.render(surface: surface, material: material) ?? UIImage()
    }

    private func material(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet,
        element: Int
    ) -> (TileShader.Surface, TileShader.Material) {
        switch self {
        case .deepSea: return Self.pearlMaterial(rgb: rgb, noise: noise)
        case .volcano: return Self.emberMaterial(rgb: rgb, noise: noise, seed: seed &+ UInt64(element) &* 311)
        case .circuit: return Self.circuitMaterial(rgb: rgb, noise: noise, seed: seed &+ UInt64(element) &* 617)
        case .grove: return Self.toadstoolMaterial(rgb: rgb, noise: noise)
        case .desert: return Self.sandstoneMaterial(rgb: rgb, noise: noise)
        case .paper: return Self.paperMaterial(rgb: rgb, noise: noise)
        }
    }

    // MARK: Pearl (deep sea)

    /// A dome of nacre: the sheen turns as the surface curves, and a scatter of
    /// bubbles sits raised under the skin, each a ring with a hollow centre.
    private static func pearlMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let bubbles: [(x: Float, y: Float, radius: Float)] = [
            (0.30, 0.22, 26), (0.70, 0.34, 17), (0.44, 0.58, 31),
            (0.22, 0.76, 13), (0.78, 0.72, 21), (0.56, 0.16, 10)
        ]
        let surface = TileShader.Surface(
            corner: 70, relief: 0.85, ambient: 0.60, diffuse: 0.46,
            specular: 1.0, shininess: 110,
            shadowAlpha: 0.34, shadowRadius: 9, shadowY: 7
        )
        let material: TileShader.Material = { _, _, u, v, depth in
            let dome = pow(smoothstep(0, 165, depth), 0.52)
            let grain = noise.fbm(u, v, octaves: 2) * 2.4

            var bubbleHeight: Float = 0
            var bubbleLight: Float = 0
            for bubble in bubbles {
                let dx = (u - bubble.x) * 270
                let dy = (v - bubble.y) * 360
                let distance = sqrt(dx * dx + dy * dy)
                let ring = exp(-pow((distance - bubble.radius) / (bubble.radius * 0.34), 2))
                bubbleHeight += ring * bubble.radius * 0.85
                bubbleLight = max(bubbleLight, ring)
                if distance < bubble.radius * 0.62 {
                    let hollow = 1 - distance / (bubble.radius * 0.62)
                    bubbleHeight -= hollow * bubble.radius * 0.55
                }
            }

            let height = dome * 46 + grain * 3 + bubbleHeight

            // Iridescence: the sheen turns as the surface curves.
            let sheen = sin(u * 7.4 + v * 5.1) * 0.5 + 0.5
            let centre = pow(smoothstep(0, 210, depth), 0.9)
            var red = mix(rgb.r * 0.42, min(1, rgb.r * 1.22 + 0.16), centre)
            var green = mix(rgb.g * 0.44, min(1, rgb.g * 1.22 + 0.13), centre)
            var blue = mix(rgb.b * 0.60, min(1, rgb.b * 1.22 + 0.14), centre)

            red += sheen * 0.11 * centre
            green += (1 - sheen) * 0.07 * centre
            blue += sheen * 0.04 * centre

            // A milkier rim, where the nacre turns over.
            let rim = 1 - smoothstep(0, 26, depth)
            red = mix(red, min(1, red * 1.25 + 0.10), rim * 0.8)
            green = mix(green, min(1, green * 1.25 + 0.10), rim * 0.8)
            blue = mix(blue, min(1, blue * 1.25 + 0.10), rim * 0.8)

            red += bubbleLight * 0.22 + grain * 0.004
            green += bubbleLight * 0.22 + grain * 0.004
            blue += bubbleLight * 0.24 + grain * 0.005

            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    // MARK: Ember (volcano)

    /// Obsidian split by glowing veins: a rough crust, deep cracks that leak the
    /// element's colour, and a cooled lip along the top edge.
    private static func emberMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet,
        seed: UInt64
    ) -> (TileShader.Surface, TileShader.Material) {
        var rng = SeedableRandomNumberGenerator(seed: seed)
        var veins: [[(Float, Float)]] = []
        for _ in 0..<5 {
            var points: [(Float, Float)] = []
            var x = Float.random(in: 20...250, using: &rng)
            var y = Float.random(in: 40...350, using: &rng)
            points.append((x, y))
            for _ in 0..<4 {
                x = min(262, max(8, x + Float.random(in: -78...78, using: &rng)))
                y = min(352, max(8, y + Float.random(in: -92...92, using: &rng)))
                points.append((x, y))
            }
            veins.append(points)
        }

        let surface = TileShader.Surface(
            corner: 24, relief: 1.35, ambient: 0.40, diffuse: 0.66,
            specular: 0.34, shininess: 13,
            shadowAlpha: 0.52, shadowRadius: 7, shadowY: 9
        )
        let material: TileShader.Material = { x, y, u, v, depth in
            let dome = pow(smoothstep(0, 120, depth), 0.65)

            var crack: Float = 0
            for vein in veins {
                for step in 0..<(vein.count - 1) {
                    let a = vein[step]
                    let b = vein[step + 1]
                    let distance = segmentDistance(x, y, a.0, a.1, b.0, b.1)
                    crack = max(crack, exp(-pow(distance / 4.6, 2)))
                }
            }
            crack = min(1, crack)

            let crust = noise.fbm(u * 1.7, v * 1.7, octaves: 3)
            let fine = noise.fbm(u * 7, v * 7, octaves: 2)
            let height = dome * 20 + crust * 6 + fine * 1.6 - crack * 9
                + pow(smoothstep(0, 10, depth), 0.7) * 5

            let warm = 0.5 + 0.5 * crust
            var red = rgb.r * 0.20 + warm * 0.09
            var green = rgb.g * 0.20 + warm * 0.035
            var blue = rgb.b * 0.22 + warm * 0.02

            // The glow inside the cracks, hottest at their centre.
            let glow = crack * crack
            red += rgb.r * glow * 1.5 + 0.22 * glow
            green += rgb.g * glow * 1.1
            blue += rgb.b * glow * 0.8

            // Cooled crust along the top lip.
            let lip = (1 - smoothstep(0, 22, depth)) * 0.6
            red = mix(red, 0.06, lip)
            green = mix(green, 0.04, lip)
            blue = mix(blue, 0.05, lip)

            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    // MARK: Circuit (mainframe)

    /// A solder-masked board: flat and glossy, with raised traces that end in lit
    /// pads and a quiet grid of recessed vias under them.
    private static func circuitMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet,
        seed: UInt64
    ) -> (TileShader.Surface, TileShader.Material) {
        var rng = SeedableRandomNumberGenerator(seed: seed)
        let grid: Float = 34
        var traces: [[(Float, Float)]] = []
        for _ in 0..<4 {
            var points: [(Float, Float)] = []
            var x = Float.random(in: 0...8, using: &rng).rounded() * grid
            var y = Float.random(in: 0...10, using: &rng).rounded() * grid
            points.append((x, y))
            for step in 0..<3 {
                if step.isMultiple(of: 2) {
                    x = min(260, max(10, x + Float.random(in: -3...3, using: &rng).rounded() * grid))
                } else {
                    y = min(350, max(10, y + Float.random(in: -3...3, using: &rng).rounded() * grid))
                }
                points.append((x, y))
            }
            traces.append(points)
        }

        let surface = TileShader.Surface(
            corner: 20, relief: 1.0, ambient: 0.46, diffuse: 0.54,
            specular: 0.85, shininess: 52,
            shadowAlpha: 0.50, shadowRadius: 7, shadowY: 8
        )
        let material: TileShader.Material = { x, y, u, v, depth in
            let plate = pow(smoothstep(0, 46, depth), 0.75)

            var trace: Float = 0
            var pad: Float = 0
            for path in traces {
                for step in 0..<(path.count - 1) {
                    let a = path[step]
                    let b = path[step + 1]
                    let distance = segmentDistance(x, y, a.0, a.1, b.0, b.1)
                    trace = max(trace, 1 - smoothstep(1.6, 4.0, distance))
                }
                for point in path {
                    let dx = x - point.0
                    let dy = y - point.1
                    pad = max(pad, 1 - smoothstep(5.0, 9.5, sqrt(dx * dx + dy * dy)))
                }
            }

            // Solder points, recessed, in a quiet grid.
            var via: Float = 0
            for row in 0..<6 {
                for column in 0..<5 {
                    let dx = x - (26 + Float(column) * 54)
                    let dy = y - (34 + Float(row) * 58)
                    via = max(via, 1 - smoothstep(2.6, 4.6, sqrt(dx * dx + dy * dy)))
                }
            }

            let grain = noise.fbm(u * 5, v * 5, octaves: 2)
            let height = plate * 10 + grain * 1.2 + trace * 5 + pad * 3.2 - via * 3

            var red = rgb.r * 0.16 + grain * 0.012
            var green = rgb.g * 0.17 + grain * 0.012
            var blue = rgb.b * 0.22 + grain * 0.014

            // Traces glow in the element's colour; the pads a shade brighter.
            let lit = max(trace, pad)
            red += rgb.r * lit * 1.15 + 0.10 * pad
            green += rgb.g * lit * 1.15 + 0.10 * pad
            blue += rgb.b * lit * 1.15 + 0.10 * pad

            let rim = 1 - smoothstep(0, 16, depth)
            red = mix(red, 0.03, rim * 0.55)
            green = mix(green, 0.03, rim * 0.55)
            blue = mix(blue, 0.04, rim * 0.55)

            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    // MARK: Toadstool (enchanted grove)

    /// A mushroom cap: a deep dome with a soft nap of fuzz, and cream spots that
    /// sit proud of the surface with a shoulder where they rise out of it.
    private static func toadstoolMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let spots: [(x: Float, y: Float, radius: Float)] = [
            (0.30, 0.26, 30), (0.68, 0.38, 22), (0.44, 0.62, 26),
            (0.20, 0.74, 17), (0.76, 0.70, 24), (0.52, 0.14, 15)
        ]
        let surface = TileShader.Surface(
            corner: 62, relief: 0.95, ambient: 0.66, diffuse: 0.46,
            specular: 0.34, shininess: 26,
            shadowAlpha: 0.42, shadowRadius: 7, shadowY: 8
        )
        let material: TileShader.Material = { _, _, u, v, depth in
            let dome = pow(smoothstep(0, 178, depth), 0.45)
            let fuzz = noise.fbm(u * 6, v * 6, octaves: 2)
            let tooth = noise.fbm(u * 15, v * 15, octaves: 1) * 0.8

            var spot: Float = 0
            var shoulder: Float = 0
            for dot in spots {
                let dx = (u - dot.x) * 270
                let dy = (v - dot.y) * 360
                let distance = sqrt(dx * dx + dy * dy)
                let inside = 1 - smoothstep(dot.radius * 0.72, dot.radius, distance)
                spot = max(spot, inside)
                shoulder = max(shoulder, inside * smoothstep(dot.radius * 0.25, dot.radius * 0.80, distance))
            }

            let height = dome * 54 + fuzz * 2.6 + tooth * 0.9 + spot * 4.5

            // Cap colour, deepening towards the rim as a real one does.
            let centre = pow(dome, 0.6)
            var red = mix(rgb.r * 0.52, min(1, rgb.r * 1.18 + 0.10), centre)
            var green = mix(rgb.g * 0.52, min(1, rgb.g * 1.18 + 0.10), centre)
            var blue = mix(rgb.b * 0.52, min(1, rgb.b * 1.18 + 0.10), centre)
            red += fuzz * 0.012
            green += fuzz * 0.010
            blue += fuzz * 0.008

            // Cream spots, with a darker shoulder where they meet the cap.
            red = mix(red, 0.97, spot * 0.92)
            green = mix(green, 0.94, spot * 0.92)
            blue = mix(blue, 0.83, spot * 0.92)
            red = mix(red, red * 0.66, shoulder * 0.16)
            green = mix(green, green * 0.66, shoulder * 0.16)
            blue = mix(blue, blue * 0.66, shoulder * 0.16)

            let rim = 1 - smoothstep(0, 14, depth)
            red = mix(red, red * 0.55, rim)
            green = mix(green, green * 0.55, rim)
            blue = mix(blue, blue * 0.55, rim)

            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    // MARK: Sandstone (desert)

    /// Banded stone: strata that warp across the face, weathered grain, and worn
    /// patches where the block has chipped away.
    private static func sandstoneMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 20, relief: 1.05, ambient: 0.54, diffuse: 0.62,
            specular: 0.20, shininess: 15,
            shadowAlpha: 0.48, shadowRadius: 7, shadowY: 9
        )
        let material: TileShader.Material = { _, _, u, v, depth in
            let dome = pow(smoothstep(0, 130, depth), 0.6)
            let warp = noise.fbm(u * 1.4, v * 1.4, octaves: 3)
            let grain = noise.fbm(u * 9, v * 9, octaves: 2)

            let band = sin((v * 11 + warp * 0.9) * .pi)
            let coarse = sin((v * 3.2 + warp * 0.5) * .pi)
            let chipped = max(0, noise.fbm(u * 2.6, v * 2.6, octaves: 2) - 0.35) * 14

            let height = dome * 26 + band * 2.6 + coarse * 1.4 + grain * 1.5 - chipped * 0.55

            var red = rgb.r * (0.86 + 0.13 * band + 0.05 * coarse)
            var green = rgb.g * (0.84 + 0.12 * band + 0.05 * coarse)
            var blue = rgb.b * (0.80 + 0.11 * band + 0.04 * coarse)
            red += grain * 0.016
            green += grain * 0.014
            blue += grain * 0.012

            let rim = 1 - smoothstep(0, 20, depth)
            red = mix(red, red * 0.62, rim)
            green = mix(green, green * 0.62, rim)
            blue = mix(blue, blue * 0.62, rim)

            let wear = smoothstep(0, 14, chipped)
            red = mix(red, red * 0.80, wear)
            green = mix(green, green * 0.80, wear)
            blue = mix(blue, blue * 0.80, wear)

            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    // MARK: Paper craft

    /// A folded card: nearly flat, with the paper's tooth showing, a crease
    /// running across it and a page that lifts very slightly at one corner.
    private static func paperMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 12, relief: 0.55, ambient: 0.80, diffuse: 0.30,
            specular: 0.10, shininess: 9,
            shadowAlpha: 0.44, shadowRadius: 8, shadowY: 8
        )
        let material: TileShader.Material = { _, _, u, v, depth in
            let tooth = noise.fbm(u * 22, v * 22, octaves: 2)
            let fibre = noise.fbm(u * 5, v * 5, octaves: 2)
            let cloud = noise.fbm(u * 3, v * 3, octaves: 2)

            // The crease: a ridge along a shallow diagonal, with shade past it.
            let along = u * 0.82 + (1 - v) * 0.58
            let crease = exp(-pow((along - 0.52) / 0.035, 2))
            let creaseShade = exp(-pow((along - 0.575) / 0.02, 2))

            // A page that lifts very slightly towards one corner.
            let lift = pow(smoothstep(0, 1, (1 - u) * 0.5 + (1 - v) * 0.5), 3)

            let height = 2.0 + tooth * 1.1 + fibre * 0.5 + crease * 4.5 - creaseShade * 1.6 + lift * 4

            var red = min(1, rgb.r * 0.55 + 0.48) * (0.97 + 0.05 * cloud)
            var green = min(1, rgb.g * 0.55 + 0.44) * (0.97 + 0.05 * cloud)
            var blue = min(1, rgb.b * 0.55 + 0.36) * (0.97 + 0.05 * cloud)
            red += tooth * 0.014 + fibre * 0.006
            green += tooth * 0.013 + fibre * 0.006
            blue += tooth * 0.012 + fibre * 0.005

            red = mix(red, red * 0.90, creaseShade)
            green = mix(green, green * 0.90, creaseShade)
            blue = mix(blue, blue * 0.92, creaseShade)

            let rim = 1 - smoothstep(0, 9, depth)
            red = mix(red, red * 0.72, rim)
            green = mix(green, green * 0.72, rim)
            blue = mix(blue, blue * 0.74, rim)

            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    // MARK: Backdrop art

    /// The scene behind the field, at the generated backgrounds' size.
    func backgroundImage() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let noise = NoiseSet(seed: seed &+ 44_411)
        return UIGraphicsImageRenderer(size: Self.backgroundSize, format: format).image { rendererContext in
            var rng = SeedableRandomNumberGenerator(seed: seed &+ 977)
            let context = rendererContext.cgContext
            switch self {
            case .deepSea: Self.drawDeepSea(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .volcano: Self.drawVolcano(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .circuit: Self.drawMainframe(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .grove: Self.drawGrove(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .desert: Self.drawDesert(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .paper: Self.drawPaper(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            }
        }
    }

    private static func drawDeepSea(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x0B4568)),
            (0.30, UIColor(hex: 0x06304B)),
            (0.66, UIColor(hex: 0x031B2E)),
            (1, UIColor(hex: 0x01070F))
        ])
        ArtDraw.mottle(context, size: size, noise: noise, scale: 3.2, alpha: 0.10)
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.52, y: -size.height * 0.08),
            radius: size.height * 0.62,
            inner: UIColor(hex: 0xA8F4FF).withAlphaComponent(0.30),
            outer: UIColor(hex: 0xA8F4FF).withAlphaComponent(0)
        )
        // Caustics near the surface: bright, wobbling bands.
        for index in 0..<7 {
            let y = size.height * (0.02 + 0.045 * CGFloat(index))
            let amplitude = CGFloat.random(in: 10...26, using: &rng)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: y))
            var x: CGFloat = 0
            var up = true
            while x < size.width {
                x += size.width / 5
                path.addQuadCurve(
                    to: CGPoint(x: x, y: y + CGFloat.random(in: -6...6, using: &rng)),
                    control: CGPoint(x: x - size.width / 10, y: y + (up ? amplitude : -amplitude))
                )
                up.toggle()
            }
            context.addPath(path)
            context.setStrokeColor(
                UIColor(hex: 0xD8FDFF).withAlphaComponent(CGFloat.random(in: 0.06...0.14, using: &rng)).cgColor
            )
            context.setLineWidth(CGFloat.random(in: 2...5, using: &rng))
            context.strokePath()
        }
        // Sun shafts angling down through the water.
        for index in 0..<6 {
            let x = size.width * (0.02 + 0.18 * CGFloat(index)) + CGFloat.random(in: -26...26, using: &rng)
            let width = size.width * CGFloat.random(in: 0.06...0.13, using: &rng)
            let drift = size.width * CGFloat.random(in: 0.16...0.38, using: &rng)
            let shaft = CGMutablePath()
            shaft.move(to: CGPoint(x: x, y: -20))
            shaft.addLine(to: CGPoint(x: x + width, y: -20))
            shaft.addLine(to: CGPoint(x: x + width + drift, y: size.height * 0.88))
            shaft.addLine(to: CGPoint(x: x + drift * 0.72, y: size.height * 0.96))
            shaft.closeSubpath()
            context.addPath(shaft)
            context.setFillColor(
                UIColor(hex: 0xD2FBFF).withAlphaComponent(CGFloat.random(in: 0.04...0.085, using: &rng)).cgColor
            )
            context.fillPath()
        }
        // Bubbles: each a shell with a glint, not a dot.
        for _ in 0..<44 {
            let radius = CGFloat.random(in: 5...26, using: &rng)
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            let y = CGFloat.random(in: size.height * 0.12...size.height, using: &rng)
            ArtDraw.bubble(
                context,
                center: CGPoint(x: x, y: y),
                radius: radius,
                alpha: CGFloat.random(in: 0.24...0.60, using: &rng)
            )
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x01060F), strength: 0.66)
        ArtDraw.grain(context, size: size, alpha: 0.055)
    }

    private static func drawVolcano(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x12040C)),
            (0.34, UIColor(hex: 0x2E0A08)),
            (0.68, UIColor(hex: 0x63190A)),
            (0.86, UIColor(hex: 0x8C2A08)),
            (1, UIColor(hex: 0x1E0504))
        ])
        ArtDraw.mottle(context, size: size, noise: noise, scale: 4.5, alpha: 0.16)
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.5, y: size.height * 1.02),
            radius: size.height * 0.66,
            inner: UIColor(hex: 0xFF7A18).withAlphaComponent(0.62),
            outer: UIColor(hex: 0xFF7A18).withAlphaComponent(0)
        )
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.5, y: size.height * 0.97),
            radius: size.height * 0.24,
            inner: UIColor(hex: 0xFFE08A).withAlphaComponent(0.40),
            outer: UIColor(hex: 0xFFE08A).withAlphaComponent(0)
        )
        // Two ridges of black rock, the near one darker and with a lit lip.
        for layer in 0..<2 {
            let base = size.height * (layer == 0 ? 0.66 : 0.80)
            let rock = CGMutablePath()
            rock.move(to: CGPoint(x: -20, y: size.height + 20))
            rock.addLine(to: CGPoint(x: -20, y: base))
            var x: CGFloat = -20
            while x < size.width + 40 {
                x += CGFloat.random(in: 52...130, using: &rng)
                rock.addLine(to: CGPoint(x: x, y: base + CGFloat.random(in: -44...34, using: &rng)))
            }
            rock.addLine(to: CGPoint(x: size.width + 20, y: size.height + 20))
            rock.closeSubpath()
            context.addPath(rock)
            context.setFillColor(UIColor(hex: layer == 0 ? 0x1C070B : 0x080103).withAlphaComponent(0.95).cgColor)
            context.fillPath()
            context.addPath(rock)
            context.setStrokeColor(UIColor(hex: 0xFF8A2E).withAlphaComponent(layer == 0 ? 0.30 : 0.16).cgColor)
            context.setLineWidth(layer == 0 ? 3 : 2)
            context.strokePath()
        }
        // Embers rising out of the lava.
        for _ in 0..<95 {
            let radius = CGFloat.random(in: 1.2...4.6, using: &rng)
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            let y = CGFloat.random(in: size.height * 0.30...size.height, using: &rng)
            let color = [UIColor(hex: 0xFFB347), UIColor(hex: 0xFF6A14), UIColor(hex: 0xFFE08A)][
                Int.random(in: 0..<3, using: &rng)
            ]
            ArtDraw.glowDot(
                context,
                center: CGPoint(x: x, y: y),
                radius: radius * 4.5,
                color: color.withAlphaComponent(0.40)
            )
            context.setFillColor(color.withAlphaComponent(CGFloat.random(in: 0.55...0.95, using: &rng)).cgColor)
            context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x05010A), strength: 0.74)
        ArtDraw.grain(context, size: size, alpha: 0.06)
    }

    private static func drawMainframe(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x04060E)),
            (0.55, UIColor(hex: 0x080C1F)),
            (1, UIColor(hex: 0x0B1334))
        ])
        ArtDraw.mottle(context, size: size, noise: noise, scale: 6, alpha: 0.12)
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.06, y: size.height * 0.14),
            radius: size.height * 0.58,
            inner: UIColor(hex: 0xC23CFF).withAlphaComponent(0.24),
            outer: UIColor(hex: 0xC23CFF).withAlphaComponent(0)
        )
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.96, y: size.height * 0.76),
            radius: size.height * 0.54,
            inner: UIColor(hex: 0x33E8FF).withAlphaComponent(0.22),
            outer: UIColor(hex: 0x33E8FF).withAlphaComponent(0)
        )
        // The board's grid.
        context.setLineWidth(1.6)
        context.setStrokeColor(UIColor(hex: 0x3D5BFF).withAlphaComponent(0.11).cgColor)
        var gridX: CGFloat = 0
        while gridX < size.width {
            context.beginPath()
            context.move(to: CGPoint(x: gridX, y: 0))
            context.addLine(to: CGPoint(x: gridX, y: size.height))
            context.strokePath()
            gridX += 52
        }
        var gridY: CGFloat = 0
        while gridY < size.height {
            context.beginPath()
            context.move(to: CGPoint(x: 0, y: gridY))
            context.addLine(to: CGPoint(x: size.width, y: gridY))
            context.strokePath()
            gridY += 52
        }
        // Traces with lit pads.
        for _ in 0..<9 {
            var px = CGFloat.random(in: 0...12, using: &rng).rounded() * 52
            var py = CGFloat.random(in: 0...32, using: &rng).rounded() * 52
            let trace = CGMutablePath()
            trace.move(to: CGPoint(x: px, y: py))
            for step in 0..<4 {
                if step.isMultiple(of: 2) {
                    px = min(max(px + CGFloat.random(in: -5...5, using: &rng).rounded() * 52, 0), size.width)
                } else {
                    py = min(max(py + CGFloat.random(in: -5...5, using: &rng).rounded() * 52, 0), size.height)
                }
                trace.addLine(to: CGPoint(x: px, y: py))
            }
            context.addPath(trace)
            context.setLineJoin(.round)
            context.setStrokeColor(UIColor(hex: 0x33E8FF).withAlphaComponent(0.11).cgColor)
            context.setLineWidth(13)
            context.strokePath()
            context.addPath(trace)
            context.setStrokeColor(UIColor(hex: 0x4BF0FF).withAlphaComponent(0.44).cgColor)
            context.setLineWidth(3.4)
            context.strokePath()
            ArtDraw.glowDot(
                context,
                center: CGPoint(x: px, y: py),
                radius: 28,
                color: UIColor(hex: 0x9BF7FF).withAlphaComponent(0.60)
            )
            context.setFillColor(UIColor(hex: 0xDFFFFF).withAlphaComponent(0.88).cgColor)
            context.fillEllipse(in: CGRect(x: px - 4.5, y: py - 4.5, width: 9, height: 9))
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x02030A), strength: 0.64)
        ArtDraw.grain(context, size: size, alpha: 0.055)
    }

    private static func drawGrove(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x061A10)),
            (0.42, UIColor(hex: 0x0B2E1B)),
            (0.72, UIColor(hex: 0x082214)),
            (1, UIColor(hex: 0x020C07))
        ])
        ArtDraw.mottle(context, size: size, noise: noise, scale: 3.6, alpha: 0.14)
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.46, y: size.height * 0.40),
            radius: size.height * 0.52,
            inner: UIColor(hex: 0xBEFFB0).withAlphaComponent(0.22),
            outer: UIColor(hex: 0xBEFFB0).withAlphaComponent(0)
        )
        // Daybeams through the canopy.
        for index in 0..<5 {
            let x = size.width * (0.08 + 0.21 * CGFloat(index)) + CGFloat.random(in: -22...22, using: &rng)
            let width = size.width * CGFloat.random(in: 0.04...0.10, using: &rng)
            let drift = size.width * CGFloat.random(in: 0.12...0.28, using: &rng)
            let beam = CGMutablePath()
            beam.move(to: CGPoint(x: x, y: -20))
            beam.addLine(to: CGPoint(x: x + width, y: -20))
            beam.addLine(to: CGPoint(x: x + width + drift, y: size.height * 0.80))
            beam.addLine(to: CGPoint(x: x + drift * 0.8, y: size.height * 0.88))
            beam.closeSubpath()
            context.addPath(beam)
            context.setFillColor(
                UIColor(hex: 0xEBFFC8).withAlphaComponent(CGFloat.random(in: 0.05...0.10, using: &rng)).cgColor
            )
            context.fillPath()
        }
        // Distant trunks.
        for _ in 0..<5 {
            let x = CGFloat.random(in: -30...(size.width + 30), using: &rng)
            let width = CGFloat.random(in: 26...64, using: &rng)
            context.setFillColor(UIColor(hex: 0x05170D).withAlphaComponent(0.55).cgColor)
            context.fill(CGRect(x: x, y: size.height * 0.10, width: width, height: size.height))
        }
        // Fireflies: the brightest thing in the scene.
        for _ in 0..<40 {
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            let y = CGFloat.random(in: size.height * 0.12...size.height * 0.98, using: &rng)
            let radius = CGFloat.random(in: 1.4...3.4, using: &rng)
            ArtDraw.glowDot(
                context,
                center: CGPoint(x: x, y: y),
                radius: radius * 8,
                color: UIColor(hex: 0xDCFF8A).withAlphaComponent(0.50)
            )
            context.setFillColor(UIColor(hex: 0xF6FFC8).withAlphaComponent(CGFloat.random(in: 0.65...0.98, using: &rng)).cgColor)
            context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        // Foliage closing in at the base.
        for index in 0..<8 {
            let x = size.width * CGFloat(index) / 7
            let y = size.height * (index.isMultiple(of: 2) ? 1.02 : 0.95)
            let radius = size.width * CGFloat.random(in: 0.18...0.32, using: &rng)
            context.setFillColor(UIColor(hex: 0x02120A).withAlphaComponent(0.93).cgColor)
            context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x01070A), strength: 0.72)
        ArtDraw.grain(context, size: size, alpha: 0.055)
    }

    private static func drawDesert(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x160C33)),
            (0.26, UIColor(hex: 0x4A1D57)),
            (0.46, UIColor(hex: 0x9B3A62)),
            (0.58, UIColor(hex: 0xD9764F)),
            (0.66, UIColor(hex: 0xF2B063)),
            (0.72, UIColor(hex: 0xB4543F)),
            (0.84, UIColor(hex: 0x5C1E31)),
            (1, UIColor(hex: 0x1D0813))
        ])
        ArtDraw.mottle(context, size: size, noise: noise, scale: 5.5, alpha: 0.10)
        // Stars in the last of the night.
        for _ in 0..<150 {
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            let y = CGFloat.random(in: 0...size.height * 0.36, using: &rng)
            let radius = CGFloat.random(in: 0.7...2.2, using: &rng)
            context.setFillColor(UIColor.white.withAlphaComponent(CGFloat.random(in: 0.25...0.9, using: &rng)).cgColor)
            context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        // Long flat cloud bands across the sunset.
        for _ in 0..<5 {
            let y = CGFloat.random(in: size.height * 0.26...size.height * 0.54, using: &rng)
            let height = CGFloat.random(in: 9...26, using: &rng)
            let inset = CGFloat.random(in: -60...110, using: &rng)
            context.setFillColor(
                UIColor(hex: 0x3A1338).withAlphaComponent(CGFloat.random(in: 0.16...0.30, using: &rng)).cgColor
            )
            context.fill(CGRect(x: inset, y: y, width: size.width - inset * 0.4, height: height))
        }
        // The setting sun, low and huge.
        let sun = CGPoint(x: size.width * 0.5, y: size.height * 0.635)
        let sunRadius = size.width * 0.19
        ArtDraw.glowDot(context, center: sun, radius: sunRadius * 3.6, color: UIColor(hex: 0xFFD9A0).withAlphaComponent(0.48))
        context.setFillColor(UIColor(hex: 0xFFEFC8).withAlphaComponent(0.97).cgColor)
        context.fillEllipse(in: CGRect(
            x: sun.x - sunRadius,
            y: sun.y - sunRadius,
            width: sunRadius * 2,
            height: sunRadius * 2
        ))
        // Dunes, nearest and darkest last, each with a lit crest.
        drawDune(
            context, size: size, top: size.height * 0.69, amplitude: 66,
            color: UIColor(hex: 0x74304A), crest: UIColor(hex: 0xE08A66), alpha: 0.95
        )
        drawDune(
            context, size: size, top: size.height * 0.79, amplitude: 52,
            color: UIColor(hex: 0x43162C), crest: UIColor(hex: 0xA8593F), alpha: 0.96
        )
        drawDune(
            context, size: size, top: size.height * 0.89, amplitude: 38,
            color: UIColor(hex: 0x200A16), crest: UIColor(hex: 0x6B2E2C), alpha: 0.97
        )
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x120310), strength: 0.52)
        ArtDraw.grain(context, size: size, alpha: 0.055)
    }

    private static func drawDune(
        _ context: CGContext,
        size: CGSize,
        top: CGFloat,
        amplitude: CGFloat,
        color: UIColor,
        crest: UIColor,
        alpha: CGFloat
    ) {
        let dune = CGMutablePath()
        dune.move(to: CGPoint(x: -20, y: size.height + 20))
        dune.addLine(to: CGPoint(x: -20, y: top))
        dune.addCurve(
            to: CGPoint(x: size.width * 0.52, y: top + amplitude * 0.5),
            control1: CGPoint(x: size.width * 0.16, y: top - amplitude),
            control2: CGPoint(x: size.width * 0.36, y: top + amplitude)
        )
        dune.addCurve(
            to: CGPoint(x: size.width + 20, y: top + amplitude * 0.15),
            control1: CGPoint(x: size.width * 0.70, y: top - amplitude * 0.7),
            control2: CGPoint(x: size.width * 0.88, y: top + amplitude * 0.7)
        )
        dune.addLine(to: CGPoint(x: size.width + 20, y: size.height + 20))
        dune.closeSubpath()
        context.addPath(dune)
        context.setFillColor(color.withAlphaComponent(alpha).cgColor)
        context.fillPath()

        // The crest catches the last of the light.
        context.saveGState()
        context.addPath(dune)
        context.clip()
        let ridge = CGMutablePath()
        ridge.move(to: CGPoint(x: -20, y: top + 3))
        ridge.addCurve(
            to: CGPoint(x: size.width * 0.52, y: top + amplitude * 0.5 + 3),
            control1: CGPoint(x: size.width * 0.16, y: top - amplitude + 3),
            control2: CGPoint(x: size.width * 0.36, y: top + amplitude + 3)
        )
        ridge.addCurve(
            to: CGPoint(x: size.width + 20, y: top + amplitude * 0.15 + 3),
            control1: CGPoint(x: size.width * 0.70, y: top - amplitude * 0.7 + 3),
            control2: CGPoint(x: size.width * 0.88, y: top + amplitude * 0.7 + 3)
        )
        context.addPath(ridge)
        context.setStrokeColor(crest.withAlphaComponent(0.55).cgColor)
        context.setLineWidth(6)
        context.strokePath()
        context.restoreGState()
    }

    private static func drawPaper(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0xF2E0C6)),
            (0.45, UIColor(hex: 0xE4C8A8)),
            (1, UIColor(hex: 0xC29B7E))
        ])
        ArtDraw.mottle(context, size: size, noise: noise, scale: 2.6, alpha: 0.09)

        // Layers of cut paper, each with its own soft shadow.
        let shapes: [(CGPath, UIColor)] = [
            (circlePath(center: CGPoint(x: size.width * 0.78, y: size.height * 0.14), radius: size.width * 0.34),
             UIColor(hex: 0x63C9AE)),
            (trianglePath(
                CGPoint(x: size.width * 0.02, y: size.height * 0.82),
                CGPoint(x: size.width * 0.50, y: size.height * 0.55),
                CGPoint(x: size.width * 0.56, y: size.height * 0.96)
            ), UIColor(hex: 0xE07E96)),
            (rectPath(CGRect(
                x: size.width * 0.12, y: size.height * 0.30,
                width: size.width * 0.30, height: size.width * 0.30
            ), rotation: 0.30), UIColor(hex: 0x8FAED8)),
            (trianglePath(
                CGPoint(x: size.width * 0.62, y: size.height * 0.62),
                CGPoint(x: size.width * 0.98, y: size.height * 0.56),
                CGPoint(x: size.width * 0.86, y: size.height * 0.80)
            ), UIColor(hex: 0xE8C35C))
        ]
        for (path, color) in shapes {
            context.saveGState()
            context.setShadow(
                offset: CGSize(width: 4, height: 9),
                blur: 14,
                color: UIColor(hex: 0x6B4A32).withAlphaComponent(0.30).cgColor
            )
            context.addPath(path)
            context.setFillColor(color.withAlphaComponent(0.34).cgColor)
            context.fillPath()
            context.restoreGState()
        }

        // Creases running through the sheet.
        for _ in 0..<4 {
            let startX = CGFloat.random(in: -60...size.width * 0.4, using: &rng)
            let startY = CGFloat.random(in: 0...size.height, using: &rng)
            let endX = startX + size.width * 0.95
            let endY = startY + size.height * CGFloat.random(in: 0.30...0.55, using: &rng)
            context.beginPath()
            context.move(to: CGPoint(x: startX, y: startY))
            context.addLine(to: CGPoint(x: endX, y: endY))
            context.setStrokeColor(UIColor.white.withAlphaComponent(0.30).cgColor)
            context.setLineWidth(2.4)
            context.strokePath()
            context.beginPath()
            context.move(to: CGPoint(x: startX + 2, y: startY + 2))
            context.addLine(to: CGPoint(x: endX + 2, y: endY + 2))
            context.setStrokeColor(UIColor(hex: 0x8A6650).withAlphaComponent(0.18).cgColor)
            context.setLineWidth(1.6)
            context.strokePath()
        }
        // Paper tooth: a scatter of fibres rather than round dots.
        for _ in 0..<160 {
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            let y = CGFloat.random(in: 0...size.height, using: &rng)
            let length = CGFloat.random(in: 2...9, using: &rng)
            let angle = CGFloat.random(in: 0...(2 * .pi), using: &rng)
            context.beginPath()
            context.move(to: CGPoint(x: x, y: y))
            context.addLine(to: CGPoint(x: x + cos(angle) * length, y: y + sin(angle) * length))
            context.setStrokeColor(
                UIColor(hex: 0x8A6650).withAlphaComponent(CGFloat.random(in: 0.05...0.13, using: &rng)).cgColor
            )
            context.setLineWidth(1)
            context.strokePath()
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x5A3B28), strength: 0.34)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    private static func circlePath(center: CGPoint, radius: CGFloat) -> CGPath {
        CGPath(
            ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2),
            transform: nil
        )
    }

    private static func trianglePath(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGPath {
        let path = CGMutablePath()
        path.move(to: a)
        path.addLine(to: b)
        path.addLine(to: c)
        path.closeSubpath()
        return path
    }

    private static func rectPath(_ rect: CGRect, rotation: CGFloat) -> CGPath {
        var transform = CGAffineTransform(translationX: rect.midX, y: rect.midY)
        transform = transform.rotated(by: rotation)
        transform = transform.translatedBy(x: -rect.midX, y: -rect.midY)
        return CGPath(rect: rect, transform: &transform)
    }
}

// MARK: - Maths

private func mix(_ a: Float, _ b: Float, _ t: Float) -> Float {
    a + (b - a) * min(max(t, 0), 1)
}

private func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
    guard edge1 > edge0 else { return x < edge1 ? 0 : 1 }
    let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
    return t * t * (3 - 2 * t)
}

private func segmentDistance(_ px: Float, _ py: Float, _ ax: Float, _ ay: Float, _ bx: Float, _ by: Float) -> Float {
    let vx = bx - ax
    let vy = by - ay
    let wx = px - ax
    let wy = py - ay
    let lengthSquared = vx * vx + vy * vy
    let t = lengthSquared > 0 ? min(max((wx * vx + wy * vy) / lengthSquared, 0), 1) : 0
    let dx = wx - vx * t
    let dy = wy - vy * t
    return sqrt(dx * dx + dy * dy)
}

// MARK: - Noise

/// Tileable value noise, layered into fractal noise: the brownian grain the
/// generated textures get from numpy. Smooth interpolation over a lattice of
/// seeded values, several lattices deep.
private struct NoiseSet {
    private let layers: [NoiseLayer]

    init(seed: UInt64, cellCounts: [Int] = [3, 7, 15, 31, 63]) {
        layers = cellCounts.enumerated().map { index, cells in
            NoiseLayer(cells: cells, seed: seed &+ UInt64(index) &* 5_003)
        }
    }

    func fbm(_ u: Float, _ v: Float, octaves: Int = 3) -> Float {
        var total: Float = 0
        var amplitude: Float = 1
        var norm: Float = 0
        for index in 0..<min(max(1, octaves), layers.count) {
            total += layers[index].sample(u, v) * amplitude
            norm += amplitude
            amplitude *= 0.5
        }
        return norm > 0 ? total / norm : 0
    }
}

private struct NoiseLayer {
    private let cells: Int
    private let values: [Float]

    init(cells: Int, seed: UInt64) {
        self.cells = max(2, cells)
        var rng = SeedableRandomNumberGenerator(seed: seed)
        values = (0..<(self.cells * self.cells)).map { _ in Float.random(in: -1...1, using: &rng) }
    }

    func sample(_ u: Float, _ v: Float) -> Float {
        let scaledX = u * Float(cells)
        let scaledY = v * Float(cells)
        let floorX = scaledX.rounded(.down)
        let floorY = scaledY.rounded(.down)
        let x0 = Int(floorX)
        let y0 = Int(floorY)
        let fadeX = smoothstep(0, 1, scaledX - floorX)
        let fadeY = smoothstep(0, 1, scaledY - floorY)

        let top = mix(value(x0, y0), value(x0 + 1, y0), fadeX)
        let bottom = mix(value(x0, y0 + 1), value(x0 + 1, y0 + 1), fadeX)
        return mix(top, bottom, fadeY)
    }

    private func value(_ x: Int, _ y: Int) -> Float {
        let wrappedX = ((x % cells) + cells) % cells
        let wrappedY = ((y % cells) + cells) % cells
        return values[wrappedY * cells + wrappedX]
    }
}

// MARK: - Drawing helpers

/// Small drawing utilities shared by every drawn theme. Each is a plain Core
/// Graphics call: the art is rendered once and then only ever drawn as an image.
private enum ArtDraw {
    static func gradient(colors: [UIColor], locations: [CGFloat]) -> CGGradient? {
        CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors.map(\.cgColor) as CFArray,
            locations: locations
        )
    }

    static func vertical(_ context: CGContext, rect: CGRect, stops: [(CGFloat, UIColor)]) {
        linear(
            context,
            from: CGPoint(x: rect.midX, y: rect.minY),
            to: CGPoint(x: rect.midX, y: rect.maxY),
            stops: stops
        )
    }

    static func linear(_ context: CGContext, from start: CGPoint, to end: CGPoint, stops: [(CGFloat, UIColor)]) {
        guard let gradient = gradient(colors: stops.map(\.1), locations: stops.map(\.0)) else { return }
        context.saveGState()
        context.drawLinearGradient(
            gradient,
            start: start,
            end: end,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        context.restoreGState()
    }

    static func radial(_ context: CGContext, center: CGPoint, radius: CGFloat, inner: UIColor, outer: UIColor) {
        guard let gradient = gradient(colors: [inner, outer], locations: [0, 1]) else { return }
        paint(context, center: center, radius: radius, gradient: gradient)
    }

    static func glowDot(_ context: CGContext, center: CGPoint, radius: CGFloat, color: UIColor) {
        guard let gradient = gradient(
            colors: [color, color.withAlphaComponent(0)],
            locations: [0, 1]
        ) else { return }
        paint(context, center: center, radius: radius, gradient: gradient)
    }

    private static func paint(_ context: CGContext, center: CGPoint, radius: CGFloat, gradient: CGGradient) {
        let reach = max(1, radius)
        context.saveGState()
        // Clip to the glow's own box: a radial gradient paints its whole clip
        // region, and these are called dozens of times per backdrop.
        context.clip(to: CGRect(x: center.x - reach, y: center.y - reach, width: reach * 2, height: reach * 2))
        context.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: reach,
            options: []
        )
        context.restoreGState()
    }

    /// A bubble drawn as a glass shell: a faint disc, a bright rim and a glint.
    static func bubble(_ context: CGContext, center: CGPoint, radius: CGFloat, alpha: CGFloat) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.setFillColor(UIColor(hex: 0x9BF0FF).withAlphaComponent(alpha * 0.10).cgColor)
        context.fillEllipse(in: rect)
        context.setStrokeColor(UIColor(hex: 0xE6FFFF).withAlphaComponent(alpha * 0.55).cgColor)
        context.setLineWidth(max(1, radius * 0.13))
        context.strokeEllipse(in: rect)
        context.setFillColor(UIColor.white.withAlphaComponent(alpha * 0.65).cgColor)
        context.fillEllipse(in: CGRect(
            x: center.x - radius * 0.50,
            y: center.y - radius * 0.60,
            width: radius * 0.46,
            height: radius * 0.36
        ))
    }

    /// Soft, cloud-like variation over the whole scene: what keeps a large flat
    /// gradient from reading as a printed panel.
    static func mottle(_ context: CGContext, size: CGSize, noise: NoiseSet, scale: Float, alpha: CGFloat) {
        guard let tile = mottleTile(noise: noise, scale: scale) else { return }
        context.saveGState()
        context.setBlendMode(.softLight)
        context.setAlpha(alpha)
        context.draw(tile, in: CGRect(origin: .zero, size: size), byTiling: true)
        context.restoreGState()
    }

    private static func mottleTile(noise: NoiseSet, scale: Float) -> CGImage? {
        let side = 128
        var bytes = [UInt8](repeating: 255, count: side * side * 4)
        for y in 0..<side {
            for x in 0..<side {
                let u = Float(x) / Float(side)
                let v = Float(y) / Float(side)
                let value = noise.fbm(u * scale, v * scale, octaves: 3) * 0.5 + 0.5
                let level = UInt8(min(255, max(0, value * 255)).rounded())
                let offset = (y * side + x) * 4
                bytes[offset] = level
                bytes[offset + 1] = level
                bytes[offset + 2] = level
                bytes[offset + 3] = 255
            }
        }
        return makeImage(bytes: bytes, width: side, height: side)
    }

    static func vignette(_ context: CGContext, size: CGSize, color: UIColor, strength: CGFloat) {
        let center = CGPoint(x: size.width / 2, y: size.height * 0.46)
        guard let gradient = gradient(
            colors: [color.withAlphaComponent(0), color.withAlphaComponent(strength)],
            locations: [0.30, 1]
        ) else { return }
        context.saveGState()
        context.clip(to: CGRect(origin: .zero, size: size))
        context.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: min(size.width, size.height) * 0.26,
            endCenter: center,
            endRadius: max(size.width, size.height) * 0.78,
            options: [.drawsAfterEndLocation]
        )
        context.restoreGState()
    }

    /// A quiet tooth over the whole scene: large flat gradients band on an
    /// 8-bit screen without it.
    static func grain(_ context: CGContext, size: CGSize, alpha: CGFloat) {
        guard let tile = noiseTile else { return }
        context.saveGState()
        context.setBlendMode(.overlay)
        context.setAlpha(alpha)
        context.draw(tile, in: CGRect(origin: .zero, size: size), byTiling: true)
        context.restoreGState()
    }

    private static let noiseTile: CGImage? = {
        let side = 96
        var bytes = [UInt8](repeating: 255, count: side * side * 4)
        var rng = SeedableRandomNumberGenerator(seed: 0x5EED_9A5E_C0DE_1234)
        for index in stride(from: 0, to: bytes.count, by: 4) {
            let value = UInt8.random(in: 0...255, using: &rng)
            bytes[index] = value
            bytes[index + 1] = value
            bytes[index + 2] = value
            bytes[index + 3] = 255
        }
        return makeImage(bytes: bytes, width: side, height: side)
    }()

    static func makeImage(bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

// MARK: - Colour mixing

extension UIColor {
    /// This colour moved `amount` of the way towards `other` (0 = self, 1 = other).
    func mixed(with other: UIColor, amount: CGFloat) -> UIColor {
        let t = min(max(amount, 0), 1)
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        guard getRed(&r1, green: &g1, blue: &b1, alpha: &a1),
              other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2) else { return self }
        return UIColor(
            red: r1 + (r2 - r1) * t,
            green: g1 + (g2 - g1) * t,
            blue: b1 + (b2 - b1) * t,
            alpha: a1 + (a2 - a1) * t
        )
    }

    /// The colour as 0...1 components, for the tile shader.
    var rgbFloat: (r: Float, g: Float, b: Float) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return (1, 1, 1) }
        return (Float(red), Float(green), Float(blue))
    }
}

private extension CGFloat {
    /// Rounds to the nearest multiple of `step`, for snapping traces to a grid.
    func rounded(toMultiple step: CGFloat) -> CGFloat {
        guard step > 0 else { return self }
        return (self / step).rounded() * step
    }
}
