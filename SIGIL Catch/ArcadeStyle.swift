import SwiftUI

/// Candy colours for the HUD and overlays, picked to sit on the dark purple field.
enum ArcadePalette {
    static let ink = Color(red: 0.09, green: 0.02, blue: 0.19)
    static let pink = Color(red: 1, green: 0.27, blue: 0.66)
    static let orange = Color(red: 1, green: 0.55, blue: 0.13)
    static let yellow = Color(red: 1, green: 0.89, blue: 0.22)
    static let lime = Color(red: 0.62, green: 1, blue: 0.27)
    static let cyan = Color(red: 0.27, green: 0.90, blue: 1)
    static let violet = Color(red: 0.74, green: 0.47, blue: 1)
    static let red = Color(red: 1, green: 0.20, blue: 0.30)

    /// One colour per letter of "Hold to start", cycling.
    static let rainbow: [Color] = [pink, orange, yellow, lime, cyan, violet]
}

/// Cartoon sticker text: the game face with a thick dark outline, a hard drop
/// shadow underneath and an optional coloured glow.
struct ArcadeLabel: View {
    private let plain: Text
    private let styled: Text
    private let outlineWidth: CGFloat
    private let depth: CGFloat
    private let glow: Color

    init(
        _ string: String,
        size: CGFloat,
        fill: AnyShapeStyle = AnyShapeStyle(Color.white),
        outline: CGFloat = 3,
        depth: CGFloat = 4,
        glow: Color = .clear,
        tracking: CGFloat = 1
    ) {
        plain = Text(verbatim: string).font(GameFonts.display(size)).tracking(tracking)
        styled = plain.foregroundStyle(fill)
        outlineWidth = outline
        self.depth = depth
        self.glow = glow
    }

    /// Each letter in its own colour, cycling through `letterColors` (spaces skipped).
    init(
        _ string: String,
        size: CGFloat,
        letterColors: [Color],
        outline: CGFloat = 3,
        depth: CGFloat = 4,
        glow: Color = .clear,
        tracking: CGFloat = 1
    ) {
        plain = Text(verbatim: string).font(GameFonts.display(size)).tracking(tracking)
        var colorIndex = 0
        var rainbow = Text(verbatim: "")
        for character in string {
            let color = letterColors.isEmpty ? Color.white : letterColors[colorIndex % letterColors.count]
            if character != " " { colorIndex += 1 }
            rainbow = rainbow + Text(verbatim: String(character)).foregroundColor(color)
        }
        styled = rainbow.font(GameFonts.display(size)).tracking(tracking)
        outlineWidth = outline
        self.depth = depth
        self.glow = glow
    }

    var body: some View {
        ZStack {
            // Eight copies of the text under the fill reads as a solid outline
            // without the twelve some of these labels used to carry: the HUD
            // rebuilds this on every catch, so the copies are not free.
            ForEach(0..<8, id: \.self) { step in
                let angle = CGFloat(step) / 8 * 2 * .pi
                plain
                    .foregroundStyle(ArcadePalette.ink)
                    .offset(x: cos(angle) * outlineWidth, y: sin(angle) * outlineWidth)
            }
            styled
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .compositingGroup()
        .shadow(color: ArcadePalette.ink, radius: 0, x: 0, y: depth)
        .shadow(color: glow, radius: 16)
    }
}

/// A spiky comic-book burst, used behind "NEW BEST!".
struct StarburstShape: Shape {
    var points = 12
    var innerRatio: CGFloat = 0.74

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outerX = rect.width / 2
        let outerY = rect.height / 2
        var path = Path()
        for index in 0..<(points * 2) {
            let angle = CGFloat(index) / CGFloat(points * 2) * 2 * .pi - .pi / 2
            let scale: CGFloat = index.isMultiple(of: 2) ? 1 : innerRatio
            let point = CGPoint(
                x: center.x + cos(angle) * outerX * scale,
                y: center.y + sin(angle) * outerY * scale
            )
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }
}
