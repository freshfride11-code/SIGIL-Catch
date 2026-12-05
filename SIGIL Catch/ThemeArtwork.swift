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
    case cosmos
    case alpine
    case zen
    case storm
    case city
    case cave
    case glaze
    case marble
    case jade
    case sakura
    case carnival
    case pixel
    case bamboo
    case mosaic
    case amber
    case lantern
    case foundry
    case sundae
    case diner
    case velvet
    case copper
    case honeycomb
    case boardwalk
    case stained
    case skyIsland
    case bubblegum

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
        case .cosmos: return Self.moonstoneMaterial(rgb: rgb, noise: noise)
        case .alpine: return Self.glacierMaterial(rgb: rgb, noise: noise)
        case .zen: return Self.pebbleMaterial(rgb: rgb, noise: noise)
        case .storm: return Self.slateMaterial(rgb: rgb, noise: noise)
        case .city: return Self.signMaterial(rgb: rgb, noise: noise)
        case .cave: return Self.crystalMaterial(rgb: rgb, noise: noise)
        case .glaze: return Self.glazeMaterial(rgb: rgb, noise: noise)
        case .marble: return Self.marbleMaterial(rgb: rgb, noise: noise)
        case .jade: return Self.jadeMaterial(rgb: rgb, noise: noise)
        case .sakura: return Self.sakuraMaterial(rgb: rgb, noise: noise)
        case .carnival: return Self.carnivalMaterial(rgb: rgb, noise: noise)
        case .pixel: return Self.pixelMaterial(rgb: rgb, noise: noise)
        case .bamboo: return Self.bambooMaterial(rgb: rgb, noise: noise)
        case .mosaic: return Self.mosaicMaterial(rgb: rgb, noise: noise)
        case .amber: return Self.amberMaterial(rgb: rgb, noise: noise)
        case .lantern: return Self.lanternMaterial(rgb: rgb, noise: noise)
        case .foundry: return Self.foundryMaterial(rgb: rgb, noise: noise)
        case .sundae: return Self.sundaeMaterial(rgb: rgb, noise: noise)
        case .diner: return Self.dinerMaterial(rgb: rgb, noise: noise)
        case .velvet: return Self.velvetMaterial(rgb: rgb, noise: noise)
        case .copper: return Self.copperMaterial(rgb: rgb, noise: noise)
        case .honeycomb: return Self.honeycombMaterial(rgb: rgb, noise: noise)
        case .boardwalk: return Self.boardwalkMaterial(rgb: rgb, noise: noise)
        case .stained: return Self.stainedMaterial(rgb: rgb, noise: noise)
        case .skyIsland: return Self.skyIslandMaterial(rgb: rgb, noise: noise)
        case .bubblegum: return Self.bubblegumMaterial(rgb: rgb, noise: noise)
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

    // MARK: Moonstone (starfall)

    /// A cratered stone: dust grain, dished craters with raised lips, and flecks
    /// of crystal that catch the light like a starfield.
    private static func moonstoneMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let craters: [(x: Float, y: Float, radius: Float)] = [
            (0.28, 0.30, 34), (0.66, 0.22, 22), (0.48, 0.60, 28),
            (0.22, 0.78, 18), (0.76, 0.72, 24)
        ]
        let surface = TileShader.Surface(
            corner: 34, relief: 1.15, ambient: 0.50, diffuse: 0.62,
            specular: 0.26, shininess: 20,
            shadowAlpha: 0.50, shadowRadius: 8, shadowY: 9
        )
        let material: TileShader.Material = { _, _, u, v, depth in
            let dome = pow(smoothstep(0, 140, depth), 0.60)
            let dust = noise.fbm(u * 4, v * 4, octaves: 3)
            let grit = noise.fbm(u * 18, v * 18, octaves: 1)

            var bowl: Float = 0
            var lip: Float = 0
            for crater in craters {
                let dx = (u - crater.x) * 270
                let dy = (v - crater.y) * 360
                let distance = sqrt(dx * dx + dy * dy)
                bowl = max(bowl, 1 - smoothstep(crater.radius * 0.45, crater.radius, distance))
                lip = max(lip, exp(-pow((distance - crater.radius * 0.95) / (crater.radius * 0.22), 2)))
            }

            let height = dome * 22 + dust * 4 + grit * 1.2 - bowl * 9 + lip * 5

            let deep = (r: rgb.r * 0.56, g: rgb.g * 0.58, b: rgb.b * 0.70)
            let pale = (
                r: min(1, rgb.r * 1.05 + 0.14),
                g: min(1, rgb.g * 1.05 + 0.14),
                b: min(1, rgb.b * 1.05 + 0.18)
            )
            let lit = pow(dome, 0.7)
            var red = mix(deep.r, pale.r, lit) + dust * 0.02
            var green = mix(deep.g, pale.g, lit) + dust * 0.02
            var blue = mix(deep.b, pale.b, lit) + dust * 0.03

            // Flecks of crystal across the stone.
            let fleck = max(0, noise.fbm(u * 26, v * 26, octaves: 1) - 0.55) * 2.2
            red += fleck * 0.26
            green += fleck * 0.26
            blue += fleck * 0.34

            // The lips of the craters catch a pale edge; the bowls go dark.
            red = mix(red, min(1, red * 1.30 + 0.10), lip * 0.5) * (1 - bowl * 0.28)
            green = mix(green, min(1, green * 1.30 + 0.10), lip * 0.5) * (1 - bowl * 0.28)
            blue = mix(blue, min(1, blue * 1.30 + 0.12), lip * 0.5) * (1 - bowl * 0.26)

            let rim = 1 - smoothstep(0, 18, depth)
            red = mix(red, red * 0.62, rim)
            green = mix(green, green * 0.62, rim)
            blue = mix(blue, blue * 0.66, rim)

            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    // MARK: Glacier (alpine dawn)

    /// Packed snow over ice: a soft dome, sugar grain, long frozen facets and a
    /// scatter of crystals that sparkle where they face the light.
    private static func glacierMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 46, relief: 0.85, ambient: 0.74, diffuse: 0.40,
            specular: 0.85, shininess: 64,
            shadowAlpha: 0.34, shadowRadius: 10, shadowY: 8
        )
        let material: TileShader.Material = { _, _, u, v, depth in
            let dome = pow(smoothstep(0, 160, depth), 0.50)
            let sugar = noise.fbm(u * 12, v * 12, octaves: 2)
            let wave = noise.fbm(u * 2.2, v * 2.2, octaves: 2)

            // Long facets where the melt has frozen again.
            let facet = abs(sin((u * 3.1 + v * 1.4 + wave * 0.8) * .pi))
            let ridge = pow(1 - facet, 2.5) * 7
            let sparkle = max(0, noise.fbm(u * 30, v * 30, octaves: 1) - 0.60) * 3

            let height = dome * 28 + sugar * 1.8 + ridge + sparkle * 0.5

            let shade = pow(dome, 0.6)
            var red = mix(rgb.r * 0.62, min(1, rgb.r * 1.10 + 0.30), shade)
            var green = mix(rgb.g * 0.68, min(1, rgb.g * 1.10 + 0.28), shade)
            var blue = mix(rgb.b * 0.80, min(1, rgb.b * 1.08 + 0.26), shade)
            red += sugar * 0.014
            green += sugar * 0.014
            blue += sugar * 0.016

            // Facet edges read as brighter ice; crystals spark near white.
            red = mix(red, 1, min(1, ridge * 0.05))
            green = mix(green, 1, min(1, ridge * 0.05))
            blue = mix(blue, 1, min(1, ridge * 0.05))
            let glint = min(1, sparkle * 0.7)
            red += glint * 0.55
            green += glint * 0.58
            blue += glint * 0.65

            let rim = 1 - smoothstep(0, 16, depth)
            red = mix(red, red * 0.72, rim)
            green = mix(green, green * 0.74, rim)
            blue = mix(blue, blue * 0.82, rim)

            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    // MARK: Pebble (zen garden)

    /// A river stone: a deep, soft dome, a fine speckle, a band of mineral
    /// running through it and one shallow hollow worn into the side.
    private static func pebbleMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 78, relief: 0.75, ambient: 0.62, diffuse: 0.46,
            specular: 0.55, shininess: 46,
            shadowAlpha: 0.40, shadowRadius: 9, shadowY: 9
        )
        let material: TileShader.Material = { _, _, u, v, depth in
            let dome = pow(smoothstep(0, 190, depth), 0.42)
            let speckle = noise.fbm(u * 16, v * 16, octaves: 2)
            let warp = noise.fbm(u * 2.4, v * 2.4, octaves: 3)

            // A band of another mineral running across the stone.
            let band = pow(abs(sin((v * 3.2 + u * 1.1 + warp * 0.7) * .pi)), 6)

            // One shallow hollow, worn into the side.
            let hx = (u - 0.34) * 270
            let hy = (v - 0.62) * 360
            let hollow = 1 - smoothstep(18, 52, sqrt(hx * hx + hy * hy))

            let height = dome * 40 + speckle * 1.1 - hollow * 5

            let shade = pow(dome, 0.55)
            var red = mix(rgb.r * 0.48, min(1, rgb.r * 1.10 + 0.12), shade)
            var green = mix(rgb.g * 0.48, min(1, rgb.g * 1.10 + 0.12), shade)
            var blue = mix(rgb.b * 0.50, min(1, rgb.b * 1.10 + 0.14), shade)
            red += speckle * 0.018
            green += speckle * 0.017
            blue += speckle * 0.016

            // The mineral band is paler and slightly cooler.
            red = mix(red, min(1, red * 0.86 + 0.22), band * 0.7)
            green = mix(green, min(1, green * 0.88 + 0.22), band * 0.7)
            blue = mix(blue, min(1, blue * 0.94 + 0.24), band * 0.7)

            // A polished sheen along the top of the dome.
            let sheen = pow(shade, 3) * 0.05
            red += sheen
            green += sheen
            blue += sheen

            let rim = 1 - smoothstep(0, 22, depth)
            red = mix(red, red * 0.68, rim)
            green = mix(green, green * 0.68, rim)
            blue = mix(blue, blue * 0.70, rim)

            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    // MARK: Slate (thunderhead)

    /// Wet slate: thin plates stacked in layers, chipped at the corners, with
    /// beads of rain sitting proud of the surface and catching the light.
    private static func slateMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let beads: [(x: Float, y: Float, radius: Float)] = [
            (0.30, 0.26, 9), (0.52, 0.20, 6), (0.70, 0.30, 7.5), (0.40, 0.44, 5)
        ]
        let surface = TileShader.Surface(
            corner: 16, relief: 1.25, ambient: 0.44, diffuse: 0.62,
            specular: 0.60, shininess: 30,
            shadowAlpha: 0.52, shadowRadius: 7, shadowY: 9
        )
        let material: TileShader.Material = { _, _, u, v, depth in
            let warp = noise.fbm(u * 2.6, v * 2.6, octaves: 3)
            let grain = noise.fbm(u * 14, v * 14, octaves: 2)

            // Stacked plates: a step every so often, each with a lit lip.
            let layered = v * 6.4 + warp * 0.9
            let shelf = layered - layered.rounded(.down)
            let plateLip = exp(-pow(shelf / 0.09, 2))
            let plateShadow = exp(-pow((shelf - 0.96) / 0.08, 2))

            // Chipped corners.
            let chip = max(0, noise.fbm(u * 3.4, v * 3.4, octaves: 2) - 0.30) * 12

            var beadHeight: Float = 0
            var beadLight: Float = 0
            for bead in beads {
                let dx = (u - bead.x) * 270
                let dy = (v - bead.y) * 360
                let distance = sqrt(dx * dx + dy * dy)
                let dome = 1 - smoothstep(bead.radius * 0.2, bead.radius, distance)
                beadHeight += dome * 4
                beadLight = max(beadLight, dome)
            }

            let height = pow(smoothstep(0, 40, depth), 0.6) * 12
                + plateLip * 2.4 - plateShadow * 1.6
                + grain * 1.4 - chip * 0.5 + beadHeight

            let deep = (r: rgb.r * 0.34, g: rgb.g * 0.38, b: rgb.b * 0.48)
            var red = deep.r + grain * 0.02
            var green = deep.g + grain * 0.024
            var blue = deep.b + grain * 0.03

            // Each plate catches a thin line of light along its lip.
            red += plateLip * 0.16
            green += plateLip * 0.19
            blue += plateLip * 0.24

            // The beads sit wet and bright.
            red += beadLight * 0.20
            green += beadLight * 0.24
            blue += beadLight * 0.32

            let rim = 1 - smoothstep(0, 14, depth)
            red = mix(red, 0.04, rim * 0.7)
            green = mix(green, 0.05, rim * 0.7)
            blue = mix(blue, 0.07, rim * 0.7)

            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    // MARK: Signboard (night city)

    /// A lit sign: a glossy panel with a tube of neon running round its face, a
    /// soft bloom behind the tube, and the shadow of a window grid under it.
    private static func signMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 28, relief: 0.70, ambient: 0.52, diffuse: 0.48,
            specular: 0.95, shininess: 96,
            shadowAlpha: 0.50, shadowRadius: 8, shadowY: 9
        )
        let material: TileShader.Material = { x, y, u, v, depth in
            let bevel = pow(smoothstep(0, 34, depth), 0.7)
            let grain = noise.fbm(u * 6, v * 6, octaves: 2)

            // The neon tube: a line running just inside the panel's edge.
            let edge = TileShader.roundedRectDistance(x, y, 270, 360, 28)
            let tube = exp(-pow((edge + 30) / 3.0, 2))
            let bloom = exp(-pow((edge + 30) / 13, 2)) * 0.55

            // A quiet grid of unlit windows under the glass.
            var window: Float = 0
            for row in 0..<7 {
                for column in 0..<4 {
                    let wx = 52 + Float(column) * 56
                    let wy = 64 + Float(row) * 38
                    let dx = abs(x - wx)
                    let dy = abs(y - wy)
                    let inside = (1 - smoothstep(13, 17, dx)) * (1 - smoothstep(8, 11, dy))
                    window = max(window, inside * 0.5)
                }
            }

            let height = bevel * 9 + grain * 1.0 + tube * 3.4 + window * 0.8

            var red = rgb.r * 0.13 + grain * 0.010
            var green = rgb.g * 0.13 + grain * 0.012
            var blue = rgb.b * 0.20 + grain * 0.016
            red += window * 0.06
            green += window * 0.07
            blue += window * 0.09

            // Neon: a white-hot core inside a coloured bloom.
            red += rgb.r * (tube * 1.5 + bloom * 0.9) + tube * 0.35
            green += rgb.g * (tube * 1.5 + bloom * 0.9) + tube * 0.35
            blue += rgb.b * (tube * 1.5 + bloom * 0.9) + tube * 0.38

            let rim = 1 - smoothstep(0, 12, depth)
            red = mix(red, 0.03, rim * 0.6)
            green = mix(green, 0.02, rim * 0.6)
            blue = mix(blue, 0.05, rim * 0.6)

            return TileShader.Sample(
                height: height,
                red: min(1, red), green: min(1, green), blue: min(1, blue),
                alpha: 1
            )
        }
        return (surface, material)
    }

    // MARK: Crystal (crystal cave)

    /// A cut crystal: intersecting facets raised into sharp ridges, a chamfer at
    /// the edge, and a glow that comes from inside the stone.
    private static func crystalMaterial(
        rgb: (r: Float, g: Float, b: Float),
        noise: NoiseSet
    ) -> (TileShader.Surface, TileShader.Material) {
        let surface = TileShader.Surface(
            corner: 12, relief: 1.5, ambient: 0.40, diffuse: 0.72,
            specular: 1.0, shininess: 90,
            shadowAlpha: 0.46, shadowRadius: 8, shadowY: 9
        )
        let material: TileShader.Material = { _, _, u, v, depth in
            let chamfer = pow(smoothstep(0, 30, depth), 0.8) * 20
            let grain = noise.fbm(u * 7, v * 7, octaves: 2)

            // Two families of facets crossing the stone.
            let first = abs(sin((u * 2.6 + v * 1.1) * .pi))
            let second = abs(sin((u * -1.4 + v * 3.0) * .pi))
            let ridgeA = pow(1 - first, 3) * 24
            let ridgeB = pow(1 - second, 3) * 20

            // A glow from deep inside, brightest at the heart.
            let dx = (u - 0.5) * 270
            let dy = (v - 0.5) * 360
            let core = max(0, 1 - sqrt(dx * dx + dy * dy) / 230)
            let inner = pow(core, 1.8)

            let height = chamfer + ridgeA + ridgeB + grain * 1.2

            let deep = (r: rgb.r * 0.30, g: rgb.g * 0.34, b: rgb.b * 0.45)
            let bright = (
                r: min(1, rgb.r * 1.15 + 0.18),
                g: min(1, rgb.g * 1.15 + 0.18),
                b: min(1, rgb.b * 1.15 + 0.20)
            )
            var red = mix(deep.r, bright.r, inner)
            var green = mix(deep.g, bright.g, inner)
            var blue = mix(deep.b, bright.b, inner)

            // Facet ridges read as pale, hard edges.
            let ridge = min(1, (ridgeA + ridgeB) / 30)
            red = mix(red, 0.92, ridge * 0.55)
            green = mix(green, 0.96, ridge * 0.55)
            blue = mix(blue, 1.0, ridge * 0.55)

            red += inner * 0.16
            green += inner * 0.20
            blue += inner * 0.24

            let rim = 1 - smoothstep(0, 12, depth)
            red = mix(red, red * 0.55, rim)
            green = mix(green, green * 0.58, rim)
            blue = mix(blue, blue * 0.66, rim)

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
            case .cosmos: Self.drawCosmos(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .alpine: Self.drawAlpine(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .zen: Self.drawZen(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .storm: Self.drawStorm(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .city: Self.drawCity(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .cave: Self.drawCave(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .glaze: Self.drawGlaze(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .marble: Self.drawMarble(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .jade: Self.drawJade(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .sakura: Self.drawSakura(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .carnival: Self.drawCarnival(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .pixel: Self.drawPixel(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .bamboo: Self.drawBamboo(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .mosaic: Self.drawMosaic(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .amber: Self.drawAmber(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .lantern: Self.drawLantern(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .foundry: Self.drawFoundry(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .sundae: Self.drawSundae(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .diner: Self.drawDiner(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .velvet: Self.drawVelvet(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .copper: Self.drawCopper(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .honeycomb: Self.drawHoneycomb(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .boardwalk: Self.drawBoardwalk(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .stained: Self.drawStained(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .skyIsland: Self.drawSkyIsland(context, size: Self.backgroundSize, noise: noise, rng: &rng)
            case .bubblegum: Self.drawBubblegum(context, size: Self.backgroundSize, noise: noise, rng: &rng)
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

    private static func drawCosmos(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x05030F)),
            (0.42, UIColor(hex: 0x0A0822)),
            (0.74, UIColor(hex: 0x150A2C)),
            (1, UIColor(hex: 0x03020A))
        ])
        // Nebulae, each a soft bloom of one colour.
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.24, y: size.height * 0.26),
            radius: size.height * 0.44,
            inner: UIColor(hex: 0x7B3CFF).withAlphaComponent(0.26),
            outer: UIColor(hex: 0x7B3CFF).withAlphaComponent(0)
        )
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.80, y: size.height * 0.46),
            radius: size.height * 0.40,
            inner: UIColor(hex: 0xFF3C9A).withAlphaComponent(0.20),
            outer: UIColor(hex: 0xFF3C9A).withAlphaComponent(0)
        )
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.50, y: size.height * 0.76),
            radius: size.height * 0.36,
            inner: UIColor(hex: 0x2FB4FF).withAlphaComponent(0.18),
            outer: UIColor(hex: 0x2FB4FF).withAlphaComponent(0)
        )
        // The band of the galaxy: a dense drift of faint stars.
        for _ in 0..<440 {
            let along = CGFloat.random(in: 0...1, using: &rng)
            let spread = CGFloat.random(in: -0.10...0.10, using: &rng)
            let x = size.width * (along * 1.15 - 0.08)
            let y = size.height * (0.20 + along * 0.62 + spread)
            let radius = CGFloat.random(in: 0.5...1.6, using: &rng)
            context.setFillColor(
                UIColor.white.withAlphaComponent(CGFloat.random(in: 0.10...0.55, using: &rng)).cgColor
            )
            context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        // The brighter stars, each with its own halo.
        for _ in 0..<26 {
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            let y = CGFloat.random(in: 0...size.height * 0.9, using: &rng)
            let radius = CGFloat.random(in: 1.2...2.6, using: &rng)
            let tint = [
                UIColor(hex: 0xFFFFFF), UIColor(hex: 0xC8D8FF),
                UIColor(hex: 0xFFE4B8), UIColor(hex: 0xFFC8F0)
            ][Int.random(in: 0..<4, using: &rng)]
            ArtDraw.glowDot(
                context,
                center: CGPoint(x: x, y: y),
                radius: radius * 9,
                color: tint.withAlphaComponent(0.45)
            )
            context.setFillColor(tint.withAlphaComponent(0.95).cgColor)
            context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        // A ringed planet, low and to one side.
        let planet = CGPoint(x: size.width * 0.74, y: size.height * 0.28)
        let planetRadius = size.width * 0.21
        ArtDraw.glowDot(
            context,
            center: planet,
            radius: planetRadius * 2.4,
            color: UIColor(hex: 0x9C6BFF).withAlphaComponent(0.30)
        )
        context.saveGState()
        context.addEllipse(in: CGRect(
            x: planet.x - planetRadius,
            y: planet.y - planetRadius,
            width: planetRadius * 2,
            height: planetRadius * 2
        ))
        context.clip()
        if let sphere = ArtDraw.gradient(
            colors: [UIColor(hex: 0xD3B4FF), UIColor(hex: 0x6B3FB0), UIColor(hex: 0x1B0B33)],
            locations: [0, 0.55, 1]
        ) {
            context.drawRadialGradient(
                sphere,
                startCenter: CGPoint(x: planet.x - planetRadius * 0.34, y: planet.y - planetRadius * 0.38),
                startRadius: 0,
                endCenter: planet,
                endRadius: planetRadius * 1.3,
                options: [.drawsAfterEndLocation]
            )
        }
        // Weather bands across the planet.
        for index in 0..<5 {
            let y = planet.y - planetRadius + planetRadius * 2 * CGFloat(index) / 4.5
            context.saveGState()
            context.translateBy(x: planet.x, y: y)
            context.rotate(by: 0.10)
            context.setFillColor(UIColor(hex: 0x3C1B72).withAlphaComponent(0.16).cgColor)
            context.fill(CGRect(
                x: -planetRadius,
                y: -planetRadius * 0.06,
                width: planetRadius * 2,
                height: planetRadius * CGFloat.random(in: 0.05...0.12, using: &rng)
            ))
            context.restoreGState()
        }
        context.restoreGState()
        // Its rings, tipped over the face.
        context.saveGState()
        context.translateBy(x: planet.x, y: planet.y)
        context.rotate(by: -0.34)
        context.setStrokeColor(UIColor(hex: 0xD8C0FF).withAlphaComponent(0.34).cgColor)
        context.setLineWidth(planetRadius * 0.11)
        context.strokeEllipse(in: CGRect(
            x: -planetRadius * 1.65, y: -planetRadius * 0.42,
            width: planetRadius * 3.3, height: planetRadius * 0.84
        ))
        context.setStrokeColor(UIColor(hex: 0xFFE4FF).withAlphaComponent(0.22).cgColor)
        context.setLineWidth(planetRadius * 0.04)
        context.strokeEllipse(in: CGRect(
            x: -planetRadius * 1.92, y: -planetRadius * 0.56,
            width: planetRadius * 3.84, height: planetRadius * 1.12
        ))
        context.restoreGState()
        // A pair of shooting stars.
        for _ in 0..<2 {
            let startX = CGFloat.random(in: size.width * 0.10...size.width * 0.80, using: &rng)
            let startY = CGFloat.random(in: size.height * 0.05...size.height * 0.35, using: &rng)
            let length = CGFloat.random(in: 90...180, using: &rng)
            let tip = CGPoint(x: startX + length, y: startY + length * 0.45)
            context.beginPath()
            context.move(to: CGPoint(x: startX, y: startY))
            context.addLine(to: tip)
            context.setStrokeColor(UIColor.white.withAlphaComponent(0.5).cgColor)
            context.setLineWidth(2)
            context.strokePath()
            ArtDraw.glowDot(context, center: tip, radius: 20, color: UIColor.white.withAlphaComponent(0.5))
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x02010A), strength: 0.70)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    private static func drawAlpine(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x1E2C55)),
            (0.26, UIColor(hex: 0x5A6E9E)),
            (0.48, UIColor(hex: 0xB7AEC4)),
            (0.62, UIColor(hex: 0xF2D6B6)),
            (0.78, UIColor(hex: 0xD9C2CC)),
            (1, UIColor(hex: 0xA9B2C8))
        ])
        ArtDraw.mottle(context, size: size, noise: noise, scale: 4, alpha: 0.12)
        // The low sun, just clearing the ridge.
        ArtDraw.glowDot(
            context,
            center: CGPoint(x: size.width * 0.60, y: size.height * 0.62),
            radius: size.height * 0.36,
            color: UIColor(hex: 0xFFE0B0).withAlphaComponent(0.45)
        )
        let sunRadius = size.width * 0.055
        context.setFillColor(UIColor(hex: 0xFFF4DE).withAlphaComponent(0.96).cgColor)
        context.fillEllipse(in: CGRect(
            x: size.width * 0.60 - sunRadius,
            y: size.height * 0.62 - sunRadius,
            width: sunRadius * 2,
            height: sunRadius * 2
        ))
        // Two ranges, the far one paler and lower.
        drawRange(
            context, size: size, base: size.height * 0.62, peak: size.height * 0.26,
            color: UIColor(hex: 0x8C93B6), snow: UIColor(hex: 0xE4E9F6), rng: &rng
        )
        drawRange(
            context, size: size, base: size.height * 0.79, peak: size.height * 0.30,
            color: UIColor(hex: 0x4C5478), snow: UIColor(hex: 0xF2F6FF), rng: &rng
        )
        // Mist lying in the valley.
        ArtDraw.linear(
            context,
            from: CGPoint(x: size.width / 2, y: size.height * 0.60),
            to: CGPoint(x: size.width / 2, y: size.height * 0.76),
            stops: [
                (0, UIColor.white.withAlphaComponent(0)),
                (0.5, UIColor.white.withAlphaComponent(0.18)),
                (1, UIColor.white.withAlphaComponent(0))
            ]
        )
        // Snowfall.
        for _ in 0..<220 {
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            let y = CGFloat.random(in: 0...size.height, using: &rng)
            let radius = CGFloat.random(in: 0.9...2.6, using: &rng)
            context.setFillColor(UIColor.white.withAlphaComponent(CGFloat.random(in: 0.25...0.80, using: &rng)).cgColor)
            context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x2A3358), strength: 0.45)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    /// One jagged range, with snow lying on the peaks that stand highest.
    private static func drawRange(
        _ context: CGContext,
        size: CGSize,
        base: CGFloat,
        peak: CGFloat,
        color: UIColor,
        snow: UIColor,
        rng: inout SeedableRandomNumberGenerator
    ) {
        let ridge = CGMutablePath()
        ridge.move(to: CGPoint(x: -20, y: size.height + 20))
        ridge.addLine(to: CGPoint(x: -20, y: base))
        var x: CGFloat = -20
        var peaks: [CGPoint] = []
        while x < size.width + 40 {
            x += CGFloat.random(in: 70...150, using: &rng)
            let y = base - CGFloat.random(in: 0...peak, using: &rng)
            peaks.append(CGPoint(x: x, y: y))
            ridge.addLine(to: CGPoint(x: x, y: y))
        }
        ridge.addLine(to: CGPoint(x: size.width + 20, y: size.height + 20))
        ridge.closeSubpath()
        context.addPath(ridge)
        context.setFillColor(color.cgColor)
        context.fillPath()

        // Snow on everything above the halfway mark.
        for peakPoint in peaks where peakPoint.y < base - peak * 0.35 {
            let width = CGFloat.random(in: 34...70, using: &rng)
            let height = CGFloat.random(in: 18...40, using: &rng)
            let cap = CGMutablePath()
            cap.move(to: CGPoint(x: peakPoint.x, y: peakPoint.y - 4))
            cap.addLine(to: CGPoint(x: peakPoint.x + width, y: peakPoint.y + height))
            cap.addQuadCurve(
                to: CGPoint(x: peakPoint.x - width, y: peakPoint.y + height),
                control: CGPoint(x: peakPoint.x, y: peakPoint.y + height * 1.5)
            )
            cap.closeSubpath()
            context.addPath(cap)
            context.setFillColor(snow.withAlphaComponent(0.88).cgColor)
            context.fillPath()
        }
    }

    private static func drawZen(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0xF7E7CB)),
            (0.50, UIColor(hex: 0xEFDAB8)),
            (1, UIColor(hex: 0xDCC29C))
        ])
        ArtDraw.mottle(context, size: size, noise: noise, scale: 2.2, alpha: 0.10)
        ArtDraw.glowDot(
            context,
            center: CGPoint(x: size.width * 0.86, y: size.height * 0.10),
            radius: size.height * 0.34,
            color: UIColor(hex: 0xFFF6E2).withAlphaComponent(0.55)
        )

        // The raked sand: grooves running around a stone at one side.
        let stoneCenter = CGPoint(x: size.width * 0.62, y: size.height * 0.52)
        for index in 0..<34 {
            let radius = 70 + CGFloat(index) * 33
            context.addArc(
                center: stoneCenter,
                radius: radius,
                startAngle: -2.45,
                endAngle: 3.65,
                clockwise: false
            )
            context.setStrokeColor(
                UIColor(hex: 0x9C7A57).withAlphaComponent(index.isMultiple(of: 3) ? 0.14 : 0.075).cgColor
            )
            context.setLineWidth(4)
            context.strokePath()
            // The lit lip of each groove.
            context.addArc(
                center: stoneCenter,
                radius: radius + 4,
                startAngle: -2.45,
                endAngle: 3.65,
                clockwise: false
            )
            context.setStrokeColor(UIColor.white.withAlphaComponent(0.16).cgColor)
            context.setLineWidth(2)
            context.strokePath()
        }

        // A few dark stones, each sitting in its own shadow.
        let stones: [(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat)] = [
            (0.62, 0.52, 0.26, 0.17), (0.30, 0.30, 0.16, 0.11),
            (0.24, 0.72, 0.20, 0.13), (0.78, 0.80, 0.13, 0.09)
        ]
        for stone in stones {
            let rect = CGRect(
                x: size.width * stone.x - size.width * stone.width / 2,
                y: size.height * stone.y - size.width * stone.height / 2,
                width: size.width * stone.width,
                height: size.width * stone.height
            )
            context.saveGState()
            context.setShadow(
                offset: CGSize(width: 4, height: 10),
                blur: 16,
                color: UIColor(hex: 0x6B4A32).withAlphaComponent(0.45).cgColor
            )
            context.setFillColor(UIColor(hex: 0x3E3A38).cgColor)
            context.fillEllipse(in: rect)
            context.restoreGState()
            // A soft top light on the stone.
            context.saveGState()
            context.addEllipse(in: rect)
            context.clip()
            if let dome = ArtDraw.gradient(
                colors: [UIColor(hex: 0x9C9892), UIColor(hex: 0x35322F)],
                locations: [0, 1]
            ) {
                context.drawRadialGradient(
                    dome,
                    startCenter: CGPoint(x: rect.midX - rect.width * 0.18, y: rect.midY - rect.height * 0.30),
                    startRadius: 0,
                    endCenter: CGPoint(x: rect.midX, y: rect.midY),
                    endRadius: rect.width * 0.65,
                    options: [.drawsAfterEndLocation]
                )
            }
            context.restoreGState()
        }

        // Blossom, drifted across the sand.
        for _ in 0..<48 {
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            let y = CGFloat.random(in: 0...size.height, using: &rng)
            let petal = CGFloat.random(in: 6...13, using: &rng)
            context.saveGState()
            context.translateBy(x: x, y: y)
            context.rotate(by: CGFloat.random(in: 0...(2 * .pi), using: &rng))
            context.setFillColor(
                UIColor(hex: 0xFFC0D2).withAlphaComponent(CGFloat.random(in: 0.55...0.95, using: &rng)).cgColor
            )
            context.fillEllipse(in: CGRect(x: -petal, y: -petal * 0.55, width: petal * 2, height: petal * 1.1))
            context.restoreGState()
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x6B4A32), strength: 0.26)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    private static func drawStorm(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x121A29)),
            (0.34, UIColor(hex: 0x22304A)),
            (0.70, UIColor(hex: 0x3A4B66)),
            (1, UIColor(hex: 0x1B2534))
        ])
        ArtDraw.mottle(context, size: size, noise: noise, scale: 4.5, alpha: 0.18)
        // Heavy cloud stacked across the top.
        for _ in 0..<16 {
            let x = CGFloat.random(in: -60...(size.width + 60), using: &rng)
            let y = CGFloat.random(in: 0...size.height * 0.42, using: &rng)
            let radius = CGFloat.random(in: 110...280, using: &rng)
            ArtDraw.glowDot(
                context,
                center: CGPoint(x: x, y: y),
                radius: radius,
                color: UIColor(hex: 0x0B1220).withAlphaComponent(CGFloat.random(in: 0.30...0.55, using: &rng))
            )
        }
        // A break in the cloud, where the light comes through.
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.64, y: size.height * 0.30),
            radius: size.height * 0.30,
            inner: UIColor(hex: 0x9FB8D8).withAlphaComponent(0.26),
            outer: UIColor(hex: 0x9FB8D8).withAlphaComponent(0)
        )
        // Rain, falling at a slant.
        for _ in 0..<300 {
            let x = CGFloat.random(in: -40...(size.width + 40), using: &rng)
            let y = CGFloat.random(in: 0...size.height, using: &rng)
            let length = CGFloat.random(in: 18...54, using: &rng)
            context.beginPath()
            context.move(to: CGPoint(x: x, y: y))
            context.addLine(to: CGPoint(x: x - length * 0.30, y: y + length))
            context.setStrokeColor(
                UIColor(hex: 0xC8DCF6).withAlphaComponent(CGFloat.random(in: 0.06...0.20, using: &rng)).cgColor
            )
            context.setLineWidth(CGFloat.random(in: 1...2.4, using: &rng))
            context.strokePath()
        }
        // Lightning: a jagged bolt down from the cloud, lit three times over.
        let bolt = CGMutablePath()
        var boltX = size.width * 0.66
        var boltY = size.height * 0.04
        bolt.move(to: CGPoint(x: boltX, y: boltY))
        while boltY < size.height * 0.52 {
            boltX += CGFloat.random(in: -34...34, using: &rng)
            boltY += CGFloat.random(in: 40...80, using: &rng)
            bolt.addLine(to: CGPoint(x: boltX, y: boltY))
        }
        for (width, alpha) in [(CGFloat(14), CGFloat(0.10)), (CGFloat(6), CGFloat(0.34)), (CGFloat(2), CGFloat(0.95))] {
            context.addPath(bolt)
            context.setLineJoin(.round)
            context.setStrokeColor(UIColor(hex: 0xEAF6FF).withAlphaComponent(alpha).cgColor)
            context.setLineWidth(width)
            context.strokePath()
        }
        ArtDraw.glowDot(
            context,
            center: CGPoint(x: boltX, y: boltY),
            radius: size.width * 0.42,
            color: UIColor(hex: 0xCFE8FF).withAlphaComponent(0.22)
        )
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x05080F), strength: 0.62)
        ArtDraw.grain(context, size: size, alpha: 0.055)
    }

    private static func drawCity(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x160A2E)),
            (0.34, UIColor(hex: 0x37124C)),
            (0.60, UIColor(hex: 0x7A1F63)),
            (0.78, UIColor(hex: 0xC2476B)),
            (1, UIColor(hex: 0x2A0B22))
        ])
        ArtDraw.mottle(context, size: size, noise: noise, scale: 6, alpha: 0.12)
        // Stars in the last of the evening.
        for _ in 0..<90 {
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            let y = CGFloat.random(in: 0...size.height * 0.30, using: &rng)
            let radius = CGFloat.random(in: 0.6...1.9, using: &rng)
            context.setFillColor(UIColor.white.withAlphaComponent(CGFloat.random(in: 0.20...0.85, using: &rng)).cgColor)
            context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        // The moon.
        let moonRadius = size.width * 0.062
        ArtDraw.glowDot(
            context,
            center: CGPoint(x: size.width * 0.78, y: size.height * 0.16),
            radius: moonRadius * 5,
            color: UIColor(hex: 0xFFF0DA).withAlphaComponent(0.42)
        )
        context.setFillColor(UIColor(hex: 0xFFF6E8).withAlphaComponent(0.96).cgColor)
        context.fillEllipse(in: CGRect(
            x: size.width * 0.78 - moonRadius, y: size.height * 0.16 - moonRadius,
            width: moonRadius * 2, height: moonRadius * 2
        ))

        // Two layers of skyline, with lit windows on the near one.
        for layer in 0..<2 {
            let base = size.height * (layer == 0 ? 0.70 : 0.80)
            let tallest = size.height * (layer == 0 ? 0.16 : 0.26)
            let color = UIColor(hex: layer == 0 ? 0x2C1140 : 0x0F0419)
            let windowColor = layer == 0 ? UIColor(hex: 0xFFD79A) : UIColor(hex: 0xCBEAFF)
            var x: CGFloat = -30
            while x < size.width + 30 {
                let width = CGFloat.random(in: 42...96, using: &rng)
                let height = CGFloat.random(in: tallest * 0.35...tallest, using: &rng)
                let rect = CGRect(x: x, y: base - height, width: width, height: height + size.height * 0.4)
                context.setFillColor(color.withAlphaComponent(layer == 0 ? 0.92 : 0.98).cgColor)
                context.fill(rect)

                // Windows.
                let columns = Int(max(1, width / 16))
                let rows = Int(max(1, height / 20))
                for row in 0..<rows {
                    for column in 0..<columns {
                        guard CGFloat.random(in: 0...1, using: &rng) < 0.45 else { continue }
                        let wx = rect.minX + 6 + CGFloat(column) * (width - 12) / CGFloat(columns)
                        let wy = rect.minY + 8 + CGFloat(row) * (height - 12) / CGFloat(rows)
                        context.setFillColor(
                            windowColor.withAlphaComponent(CGFloat.random(in: 0.35...0.95, using: &rng)).cgColor
                        )
                        context.fill(CGRect(x: wx, y: wy, width: 5, height: 7))
                    }
                }
                // A rooftop edge catching the last light.
                context.setFillColor(UIColor(hex: 0xFF9ABE).withAlphaComponent(0.22).cgColor)
                context.fill(CGRect(x: x, y: base - height, width: width, height: 2))
                x += width + CGFloat.random(in: 6...18, using: &rng)
            }
        }
        // Neon signs hanging over the street.
        for _ in 0..<5 {
            let x = CGFloat.random(in: size.width * 0.08...size.width * 0.92, using: &rng)
            let y = CGFloat.random(in: size.height * 0.52...size.height * 0.74, using: &rng)
            let color = [UIColor(hex: 0xFF3CA8), UIColor(hex: 0x3CE8FF), UIColor(hex: 0xFFD24A)][
                Int.random(in: 0..<3, using: &rng)
            ]
            ArtDraw.glowDot(context, center: CGPoint(x: x, y: y), radius: 54, color: color.withAlphaComponent(0.45))
            context.setFillColor(color.withAlphaComponent(0.95).cgColor)
            context.fill(CGRect(x: x - 26, y: y - 4, width: 52, height: 8))
        }
        // Warm haze off the street.
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.5, y: size.height * 0.82),
            radius: size.height * 0.30,
            inner: UIColor(hex: 0xFF7E6B).withAlphaComponent(0.20),
            outer: UIColor(hex: 0xFF7E6B).withAlphaComponent(0)
        )
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x0A0314), strength: 0.55)
        ArtDraw.grain(context, size: size, alpha: 0.05)
    }

    private static func drawCave(
        _ context: CGContext,
        size: CGSize,
        noise: NoiseSet,
        rng: inout SeedableRandomNumberGenerator
    ) {
        ArtDraw.vertical(context, rect: CGRect(origin: .zero, size: size), stops: [
            (0, UIColor(hex: 0x0C0720)),
            (0.45, UIColor(hex: 0x171034)),
            (1, UIColor(hex: 0x05020E))
        ])
        ArtDraw.mottle(context, size: size, noise: noise, scale: 3, alpha: 0.14)
        // The light the crystals throw off.
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.50, y: size.height * 0.44),
            radius: size.height * 0.46,
            inner: UIColor(hex: 0x4FE8FF).withAlphaComponent(0.20),
            outer: UIColor(hex: 0x4FE8FF).withAlphaComponent(0)
        )
        ArtDraw.radial(
            context,
            center: CGPoint(x: size.width * 0.22, y: size.height * 0.72),
            radius: size.height * 0.32,
            inner: UIColor(hex: 0xB44CFF).withAlphaComponent(0.18),
            outer: UIColor(hex: 0xB44CFF).withAlphaComponent(0)
        )
        // Stalactites hanging from the roof.
        for index in 0..<9 {
            let x = size.width * (CGFloat(index) / 8) + CGFloat.random(in: -26...26, using: &rng)
            let width = size.width * CGFloat.random(in: 0.05...0.12, using: &rng)
            let height = size.height * CGFloat.random(in: 0.08...0.20, using: &rng)
            let tooth = CGMutablePath()
            tooth.move(to: CGPoint(x: x - width, y: -20))
            tooth.addLine(to: CGPoint(x: x + width, y: -20))
            tooth.addLine(to: CGPoint(x: x + CGFloat.random(in: -14...14, using: &rng), y: height))
            tooth.closeSubpath()
            context.addPath(tooth)
            context.setFillColor(UIColor(hex: 0x080316).withAlphaComponent(0.95).cgColor)
            context.fillPath()
        }
        // Clusters of crystal, the brightest thing in the cave.
        let clusters: [(x: CGFloat, y: CGFloat, scale: CGFloat)] = [
            (0.18, 0.30, 1.0), (0.82, 0.26, 0.8), (0.34, 0.86, 1.2),
            (0.72, 0.90, 0.9), (0.50, 0.14, 0.7), (0.92, 0.62, 0.6),
            (0.08, 0.62, 0.7)
        ]
        let tints = [UIColor(hex: 0x5FE8FF), UIColor(hex: 0xB45CFF), UIColor(hex: 0x8CFFC0)]
        for (index, cluster) in clusters.enumerated() {
            let tint = tints[index % tints.count]
            let origin = CGPoint(x: size.width * cluster.x, y: size.height * cluster.y)
            ArtDraw.glowDot(
                context,
                center: origin,
                radius: size.width * 0.20 * cluster.scale,
                color: tint.withAlphaComponent(0.30)
            )
            for _ in 0..<4 {
                let shardWidth = CGFloat.random(in: 18...40, using: &rng) * cluster.scale
                let shardHeight = CGFloat.random(in: 60...150, using: &rng) * cluster.scale
                let centre = CGPoint(
                    x: origin.x + CGFloat.random(in: -46...46, using: &rng) * cluster.scale,
                    y: origin.y + CGFloat.random(in: -26...26, using: &rng) * cluster.scale
                )
                let rotation = CGFloat.random(in: -0.9...0.9, using: &rng)
                let shard = crystalPath(center: centre, width: shardWidth, height: shardHeight, rotation: rotation)
                context.addPath(shard)
                context.setFillColor(tint.withAlphaComponent(0.42).cgColor)
                context.fillPath()
                context.addPath(shard)
                context.setStrokeColor(tint.mixed(with: .white, amount: 0.65).withAlphaComponent(0.85).cgColor)
                context.setLineWidth(1.8)
                context.strokePath()
            }
        }
        // Dust floating in the light.
        for _ in 0..<70 {
            let x = CGFloat.random(in: 0...size.width, using: &rng)
            let y = CGFloat.random(in: 0...size.height, using: &rng)
            let radius = CGFloat.random(in: 0.6...2.0, using: &rng)
            context.setFillColor(
                UIColor(hex: 0xD8FBFF).withAlphaComponent(CGFloat.random(in: 0.15...0.60, using: &rng)).cgColor
            )
            context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        ArtDraw.vignette(context, size: size, color: UIColor(hex: 0x02010A), strength: 0.74)
        ArtDraw.grain(context, size: size, alpha: 0.055)
    }

    /// A shard of crystal: a kite standing on one point.
    private static func crystalPath(center: CGPoint, width: CGFloat, height: CGFloat, rotation: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: -height * 0.5))
        path.addLine(to: CGPoint(x: width * 0.5, y: -height * 0.08))
        path.addLine(to: CGPoint(x: 0, y: height * 0.5))
        path.addLine(to: CGPoint(x: -width * 0.5, y: -height * 0.08))
        path.closeSubpath()
        var transform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: rotation)
        return path.copy(using: &transform) ?? path
    }

    static func circlePath(center: CGPoint, radius: CGFloat) -> CGPath {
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

func mix(_ a: Float, _ b: Float, _ t: Float) -> Float {
    a + (b - a) * min(max(t, 0), 1)
}

func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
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
struct NoiseSet {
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
enum ArtDraw {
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

    /// Dropped: the soft cloud wash read as a faint smudge floating on the
    /// backdrop rather than as part of it, so every look is painted clean.
    /// `mottleTile` stays for the tiles that use it as a surface.
    static func mottle(_ context: CGContext, size: CGSize, noise: NoiseSet, scale: Float, alpha: CGFloat) {
        _ = size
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
