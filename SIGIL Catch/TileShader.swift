import UIKit

/// Renders a tile the way the generated textures are made: build a height field
/// for the tile's material, light it from the top left with Lambert diffuse and
/// a Blinn highlight, then composite the result over its own soft drop shadow.
///
/// This is the same technique as `shade` / `finish` in
/// tools/theme_art/make_theme_art.py, and it is the reason a tile reads as a
/// real object (a biscuit, a pearl, a stone) rather than a coloured rounded
/// rectangle: the shape comes from the surface's own bumps, so the highlights
/// and shadows fall where a real one's would.
enum TileShader {
    /// The body and its shadow padding, in pixels: the frame the generated
    /// textures use (TILE_W / TILE_H / PAD in the art script).
    static let bodyWidth: Float = 270
    static let bodyHeight: Float = 360
    static let padding: Float = 36
    static let width = 342
    static let height = 432

    /// One point of the surface: its height, its colour there, and how opaque.
    struct Sample {
        var height: Float
        var red: Float
        var green: Float
        var blue: Float
        var alpha: Float = 1
    }

    /// How the surface catches light.
    struct Surface {
        var corner: Float = 30
        /// How steeply bumps lean the surface; 1 is a fair stone.
        var relief: Float = 1
        var ambient: Float = 0.5
        var diffuse: Float = 0.65
        var specular: Float = 0.3
        var shininess: Float = 28
        var shadowAlpha: Float = 0.5
        var shadowRadius: Float = 6
        var shadowY: Float = 8
    }

    /// Given a point on the tile (`x`, `y` in tile pixels, `u`, `v` in 0...1 and
    /// `depth` in pixels inside the rounded edge), describe the surface there.
    typealias Material = (_ x: Float, _ y: Float, _ u: Float, _ v: Float, _ depth: Float) -> Sample

    // MARK: Render

    static func render(surface: Surface, material: Material) -> UIImage? {
        let tileWidth = width
        let tileHeight = height
        let count = tileWidth * tileHeight

        var heights = [Float](repeating: 0, count: count)
        var reds = [Float](repeating: 0, count: count)
        var greens = [Float](repeating: 0, count: count)
        var blues = [Float](repeating: 0, count: count)
        var alphas = [Float](repeating: 0, count: count)

        // 1. Walk the surface, collecting its shape and its colour.
        for y in 0..<tileHeight {
            let localY = Float(y) + 0.5 - padding
            for x in 0..<tileWidth {
                let localX = Float(x) + 0.5 - padding
                let signedDistance = roundedRectDistance(localX, localY, bodyWidth, bodyHeight, surface.corner)
                let coverage = min(max(0.5 - signedDistance, 0), 1)
                let sample = material(
                    localX,
                    localY,
                    localX / bodyWidth,
                    localY / bodyHeight,
                    max(0, -signedDistance)
                )
                let index = y * tileWidth + x
                heights[index] = sample.height
                reds[index] = sample.red
                greens[index] = sample.green
                blues[index] = sample.blue
                alphas[index] = coverage * sample.alpha
            }
        }

        // 2. Light it: a single light from the top left, so every bump on the
        //    surface picks up a highlight on one side and shade on the other.
        light(
            heights: heights,
            reds: &reds,
            greens: &greens,
            blues: &blues,
            width: tileWidth,
            height: tileHeight,
            surface: surface
        )

        // 3. Its own drop shadow, blurred and nudged down, under it.
        let shadow = boxBlur(alphas, width: tileWidth, height: tileHeight, radius: Int(surface.shadowRadius))
        let shadowOffset = Int(surface.shadowY.rounded())

        var bytes = [UInt8](repeating: 0, count: count * 4)
        for y in 0..<tileHeight {
            for x in 0..<tileWidth {
                let index = y * tileWidth + x
                let tileAlpha = alphas[index]
                let shadowRow = y - shadowOffset
                let shadowAlpha = (shadowRow >= 0 && shadowRow < tileHeight)
                    ? shadow[shadowRow * tileWidth + x] * surface.shadowAlpha
                    : 0

                let outAlpha = tileAlpha + shadowAlpha * (1 - tileAlpha)
                let offset = index * 4
                guard outAlpha > 0.002 else { continue }
                // Tile over shadow (black) — the shadow only darkens.
                let reach = shadowAlpha * (1 - tileAlpha)
                let red = (reds[index] * tileAlpha + 0 * reach) / outAlpha
                let green = (greens[index] * tileAlpha + 0 * reach) / outAlpha
                let blue = (blues[index] * tileAlpha + 0 * reach) / outAlpha

                // Premultiplied, which is what Core Graphics wants here.
                let alpha = min(1, outAlpha)
                bytes[offset] = UInt8(min(255, max(0, red * alpha * 255)).rounded())
                bytes[offset + 1] = UInt8(min(255, max(0, green * alpha * 255)).rounded())
                bytes[offset + 2] = UInt8(min(255, max(0, blue * alpha * 255)).rounded())
                bytes[offset + 3] = UInt8(min(255, max(0, alpha * 255)).rounded())
            }
        }

        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(
                  width: tileWidth,
                  height: tileHeight,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: tileWidth * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .defaultIntent
              ) else { return nil }
        return UIImage(cgImage: image, scale: 1, orientation: .up)
    }

    // MARK: Lighting

    private static let lightDirection: (x: Float, y: Float, z: Float) = {
        let length = sqrt(Float(0.55 * 0.55 + 0.75 * 0.75 + 0.9 * 0.9))
        return (-0.55 / length, -0.75 / length, 0.9 / length)
    }()

    private static let halfway: (x: Float, y: Float, z: Float) = {
        let lx: Float = -0.55, ly: Float = -0.75, lz: Float = 0.9
        let length = sqrt(lx * lx + ly * ly + (lz + 1) * (lz + 1))
        return (lx / length, ly / length, (lz + 1) / length)
    }()

    private static func light(
        heights: [Float],
        reds: inout [Float],
        greens: inout [Float],
        blues: inout [Float],
        width: Int,
        height: Int,
        surface: Surface
    ) {
        let L = lightDirection
        let H = halfway
        for y in 0..<height {
            let upRow = max(0, y - 1) * width
            let downRow = min(height - 1, y + 1) * width
            let row = y * width
            for x in 0..<width {
                let index = row + x
                let left = heights[row + max(0, x - 1)]
                let right = heights[row + min(width - 1, x + 1)]
                let up = heights[upRow + x]
                let down = heights[downRow + x]

                var nx = -(right - left) * 0.5 * surface.relief
                var ny = -(down - up) * 0.5 * surface.relief
                var nz: Float = 1
                let length = sqrt(nx * nx + ny * ny + nz * nz)
                guard length > 0.000_001 else { continue }
                nx /= length
                ny /= length
                nz /= length

                let lambert = max(0, nx * L.x + ny * L.y + nz * L.z)
                let diffuse = surface.ambient + surface.diffuse * lambert

                var highlight: Float = 0
                if surface.specular > 0 {
                    let facing = max(0, nx * H.x + ny * H.y + nz * H.z)
                    if facing > 0 {
                        highlight = powf(facing, surface.shininess) * surface.specular
                    }
                }

                reds[index] = min(1, reds[index] * diffuse + highlight)
                greens[index] = min(1, greens[index] * diffuse + highlight)
                blues[index] = min(1, blues[index] * diffuse + highlight)
            }
        }
    }

    // MARK: Shapes

    /// Signed distance to a rounded rectangle: negative inside.
    static func roundedRectDistance(_ x: Float, _ y: Float, _ w: Float, _ h: Float, _ radius: Float) -> Float {
        let r = min(radius, min(w, h) / 2)
        let qx = abs(x - w / 2) - (w / 2 - r)
        let qy = abs(y - h / 2) - (h / 2 - r)
        let outside = sqrt(max(qx, 0) * max(qx, 0) + max(qy, 0) * max(qy, 0))
        let inside = min(max(qx, qy), 0)
        return outside + inside - r
    }

    /// Separable box blur, run twice for a soft, cheap falloff.
    private static func boxBlur(_ source: [Float], width: Int, height: Int, radius: Int) -> [Float] {
        guard radius > 0 else { return source }
        var result = source
        for _ in 0..<2 {
            result = boxPass(result, width: width, height: height, radius: radius, horizontal: true)
            result = boxPass(result, width: width, height: height, radius: radius, horizontal: false)
        }
        return result
    }

    private static func boxPass(_ source: [Float], width: Int, height: Int, radius: Int, horizontal: Bool) -> [Float] {
        var output = [Float](repeating: 0, count: source.count)
        let span = Float(radius * 2 + 1)
        if horizontal {
            for y in 0..<height {
                let row = y * width
                var sum: Float = 0
                for offset in -radius...radius {
                    sum += source[row + min(max(offset, 0), width - 1)]
                }
                for x in 0..<width {
                    output[row + x] = sum / span
                    sum -= source[row + min(max(x - radius, 0), width - 1)]
                    sum += source[row + min(max(x + radius + 1, 0), width - 1)]
                }
            }
        } else {
            for x in 0..<width {
                var sum: Float = 0
                for offset in -radius...radius {
                    sum += source[min(max(offset, 0), height - 1) * width + x]
                }
                for y in 0..<height {
                    output[y * width + x] = sum / span
                    sum -= source[min(max(y - radius, 0), height - 1) * width + x]
                    sum += source[min(max(y + radius + 1, 0), height - 1) * width + x]
                }
            }
        }
        return output
    }
}
