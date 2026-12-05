import SwiftUI
import UIKit

/// Where a look's art comes from.
enum GameThemeArt: Equatable {
    /// Textures generated into Assets.xcassets/Themes by tools/theme_art.
    case textured
    /// Drawn in code by `DrawnTheme` (ThemeArtwork.swift).
    case drawn(DrawnTheme)
    /// Downloaded from the server by `RemoteThemePack`, so a look can arrive
    /// without a new build.
    case remote
}

/// A look for the play field: textured tiles plus a matching background.
/// A look is either generated art (`tools/theme_art/make_theme_art.py`) or drawn
/// in code (`ThemeArtwork.swift`); both land as decoded images, so the field
/// draws them the same way.
struct GameTheme: Equatable {
    /// Asset key for a textured look: `bg_<key>` and `tile_<key>_<element>`.
    let key: String
    /// Shown as a callout when the theme kicks in during a run.
    let name: String
    /// Cumulative Perfect catches required for this theme within a run.
    let unlockPerfects: Int
    /// Tile colours in element order (fire, water, leaf, lightning); used for
    /// the catch sparks so they match the tile that was hit.
    let tileColors: [UIColor]
    /// Lane divider lines drawn over the background.
    let laneLine: UIColor
    /// Callout colour for the theme's name, and the colour the edge beam takes.
    let accent: UIColor
    /// Textures from the asset catalogue, or art drawn in code.
    var art: GameThemeArt = .textured
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

enum GameThemes {
    private static func palette(_ hexes: UInt32...) -> [UIColor] {
        hexes.map { UIColor(hex: $0) }
    }

    /// Canonical order. The first eight keep the unlock thresholds they have
    /// always had (every ten Perfect catches); the drawn looks follow them, one
    /// every ten Perfects, from 80 to 390. Which look fills each milestone is shuffled
    /// per run (see `lookOrder`), but the milestones themselves never move, so
    /// every new look joins the rotation immediately without moving a single
    /// threshold.
    static private(set) var all: [GameTheme] = [
        GameTheme(
            key: "neon_jelly", name: "NEON JELLY", unlockPerfects: 0,
            tileColors: palette(0xFF4F86, 0x3FB0FF, 0x36E07A, 0xFFC21A),
            laneLine: UIColor(red: 0.55, green: 0.30, blue: 0.85, alpha: 0.30),
            accent: UIColor(hex: 0xFF5CC8)
        ),
        GameTheme(
            key: "biscuit", name: "BISCUIT BAKERY!", unlockPerfects: 10,
            tileColors: palette(0xDC544C, 0x6FBBDF, 0x7DBA4F, 0xF7B455),
            laneLine: UIColor(red: 0.42, green: 0.25, blue: 0.13, alpha: 0.35),
            accent: UIColor(hex: 0xFFC46B)
        ),
        GameTheme(
            key: "toy_box", name: "TOY BOX!", unlockPerfects: 20,
            tileColors: palette(0xE8352E, 0x2D6FE0, 0x2FAE4A, 0xFFC414),
            laneLine: UIColor(red: 0.13, green: 0.40, blue: 0.70, alpha: 0.25),
            accent: UIColor(hex: 0xFFD23F)
        ),
        GameTheme(
            key: "candy_shop", name: "CANDY SHOP!", unlockPerfects: 30,
            tileColors: palette(0xFF3B6B, 0x36A8FF, 0x3DDB86, 0xFFB020),
            laneLine: UIColor(red: 0.70, green: 0.15, blue: 0.45, alpha: 0.25),
            accent: UIColor(hex: 0x7CF2FF)
        ),
        GameTheme(
            key: "glass_lagoon", name: "GLASS LAGOON!", unlockPerfects: 40,
            tileColors: palette(0xFF6FA8, 0x5FD8FF, 0x7CFFB5, 0xFFE36A),
            laneLine: UIColor(red: 0.50, green: 0.95, blue: 1, alpha: 0.18),
            accent: UIColor(hex: 0x5FFBFF)
        ),
        GameTheme(
            key: "cozy_knit", name: "COZY KNIT!", unlockPerfects: 50,
            tileColors: palette(0xD9483B, 0x3F7FBF, 0x5E9E4A, 0xF2B33D),
            laneLine: UIColor(red: 0.55, green: 0.22, blue: 0.08, alpha: 0.28),
            accent: UIColor(hex: 0xFFF1A8)
        ),
        GameTheme(
            key: "frozen_aurora", name: "FROZEN AURORA!", unlockPerfects: 60,
            tileColors: palette(0xFF7BB5, 0x5AB8FF, 0x5CF2C2, 0xFFE680),
            laneLine: UIColor(red: 0.60, green: 0.85, blue: 1, alpha: 0.18),
            accent: UIColor(hex: 0x5CF2C2)
        ),
        GameTheme(
            key: "gem_vault", name: "GEM VAULT!!", unlockPerfects: 70,
            tileColors: palette(0xE3173E, 0x1F5BFF, 0x11B95C, 0xFFB300),
            laneLine: UIColor(red: 0.85, green: 0.65, blue: 1, alpha: 0.20),
            accent: UIColor(hex: 0xFFD86B)
        ),
        GameTheme(
            key: "deep_sea", name: "DEEP SEA!", unlockPerfects: 80,
            tileColors: palette(0xFF7A6E, 0x38C6FF, 0x2FE0A8, 0xFFE066),
            laneLine: UIColor(red: 0.60, green: 0.95, blue: 1, alpha: 0.20),
            accent: UIColor(hex: 0x5FFBE0),
            art: .drawn(.deepSea)
        ),
        GameTheme(
            key: "volcano", name: "ERUPTION!", unlockPerfects: 90,
            tileColors: palette(0xFF5A2E, 0xA46BFF, 0x52E06A, 0xFFD23F),
            laneLine: UIColor(red: 1, green: 0.55, blue: 0.25, alpha: 0.18),
            accent: UIColor(hex: 0xFF8A3A),
            art: .drawn(.volcano)
        ),
        GameTheme(
            key: "circuit", name: "NEON CIRCUIT!", unlockPerfects: 100,
            tileColors: palette(0xFF3D6E, 0x2BD9FF, 0x35FF9E, 0xFFE94A),
            laneLine: UIColor(red: 0.35, green: 0.85, blue: 1, alpha: 0.16),
            accent: UIColor(hex: 0x38E8FF),
            art: .drawn(.circuit)
        ),
        GameTheme(
            key: "grove", name: "ENCHANTED!", unlockPerfects: 110,
            tileColors: palette(0xE4573C, 0x3FA8C9, 0x56D94C, 0xF4E07A),
            laneLine: UIColor(red: 0.65, green: 1, blue: 0.60, alpha: 0.16),
            accent: UIColor(hex: 0x9CFF9E),
            art: .drawn(.grove)
        ),
        GameTheme(
            key: "desert", name: "DUNE DUSK!", unlockPerfects: 120,
            tileColors: palette(0xE2603A, 0x4FB6D9, 0x9FD169, 0xFFD166),
            laneLine: UIColor(red: 1, green: 0.80, blue: 0.55, alpha: 0.18),
            accent: UIColor(hex: 0xFFB066),
            art: .drawn(.desert)
        ),
        GameTheme(
            key: "paper", name: "PAPER CRAFT!", unlockPerfects: 130,
            tileColors: palette(0xFF6B7A, 0x5BA8F0, 0x6FD08C, 0xFFCE4A),
            laneLine: UIColor(red: 0.35, green: 0.22, blue: 0.14, alpha: 0.20),
            accent: UIColor(hex: 0xFFE0B0),
            art: .drawn(.paper)
        ),
        GameTheme(
            key: "cosmos", name: "STARFALL!", unlockPerfects: 140,
            tileColors: palette(0xFF8FC8, 0x8FB4FF, 0xB6FFE0, 0xFFE98A),
            laneLine: UIColor(red: 0.72, green: 0.68, blue: 1, alpha: 0.18),
            accent: UIColor(hex: 0xB9A6FF),
            art: .drawn(.cosmos)
        ),
        GameTheme(
            key: "alpine", name: "ALPINE DAWN!", unlockPerfects: 150,
            tileColors: palette(0xFF9BC8, 0x8FD8FF, 0xB6FFE4, 0xFFF0A8),
            laneLine: UIColor(red: 0.85, green: 0.94, blue: 1, alpha: 0.22),
            accent: UIColor(hex: 0xD6F4FF),
            art: .drawn(.alpine)
        ),
        GameTheme(
            key: "zen", name: "ZEN GARDEN!", unlockPerfects: 160,
            tileColors: palette(0xFF8E7A, 0x7FBCE0, 0x93D69A, 0xF7D98A),
            laneLine: UIColor(red: 0.35, green: 0.25, blue: 0.20, alpha: 0.22),
            accent: UIColor(hex: 0xFFC9D6),
            art: .drawn(.zen)
        ),
        GameTheme(
            key: "storm", name: "THUNDERHEAD!", unlockPerfects: 170,
            tileColors: palette(0xFF6B7A, 0x6FA8FF, 0x8CF0C0, 0xFFE066),
            laneLine: UIColor(red: 0.75, green: 0.85, blue: 1, alpha: 0.16),
            accent: UIColor(hex: 0xA8D8FF),
            art: .drawn(.storm)
        ),
        GameTheme(
            key: "city", name: "NIGHT CITY!", unlockPerfects: 180,
            tileColors: palette(0xFF5C8A, 0x4FD8FF, 0x7CFF9E, 0xFFD24A),
            laneLine: UIColor(red: 0.95, green: 0.55, blue: 0.95, alpha: 0.18),
            accent: UIColor(hex: 0xFF6FD8),
            art: .drawn(.city)
        ),
        GameTheme(
            key: "cave", name: "CRYSTAL CAVE!", unlockPerfects: 190,
            tileColors: palette(0xFF6FA8, 0x5FE8FF, 0x8CFFC0, 0xFFE47A),
            laneLine: UIColor(red: 0.55, green: 0.95, blue: 1, alpha: 0.18),
            accent: UIColor(hex: 0x66F2E0),
            art: .drawn(.cave)
        ),
        GameTheme(
            key: "glaze", name: "CRACKLE GLAZE!", unlockPerfects: 200,
            tileColors: palette(0xFF6B5E, 0x3BC4F0, 0x4FD98A, 0xFFD84D),
            laneLine: UIColor(red: 0.45, green: 0.95, blue: 0.85, alpha: 0.20),
            accent: UIColor(hex: 0x7FFFE0),
            art: .drawn(.glaze)
        ),
        GameTheme(
            key: "marble", name: "MARBLE HALL!", unlockPerfects: 210,
            tileColors: palette(0xE0445A, 0x3D7BE0, 0x2FB37A, 0xE8B931),
            laneLine: UIColor(red: 0.25, green: 0.25, blue: 0.30, alpha: 0.25),
            accent: UIColor(hex: 0xE9E3D6),
            art: .drawn(.marble)
        ),
        GameTheme(
            key: "jade", name: "JADE TEMPLE!", unlockPerfects: 220,
            tileColors: palette(0xE8604B, 0x3BA7D6, 0x3DBE7A, 0xF1C75A),
            laneLine: UIColor(red: 0.60, green: 1, blue: 0.80, alpha: 0.18),
            accent: UIColor(hex: 0x8FFFC4),
            art: .drawn(.jade)
        ),
        GameTheme(
            key: "sakura", name: "SAKURA!", unlockPerfects: 230,
            tileColors: palette(0xF0558A, 0x7BB8F5, 0x7FD9A6, 0xFFD36B),
            laneLine: UIColor(red: 0.60, green: 0.25, blue: 0.35, alpha: 0.18),
            accent: UIColor(hex: 0xFF9EC4),
            art: .drawn(.sakura)
        ),
        GameTheme(
            key: "carnival", name: "CARNIVAL!", unlockPerfects: 240,
            tileColors: palette(0xFF3B47, 0x2D7DFF, 0x21C36B, 0xFFCC1F),
            laneLine: UIColor(red: 1, green: 1, blue: 1, alpha: 0.20),
            accent: UIColor(hex: 0xFFE14D),
            art: .drawn(.carnival)
        ),
        GameTheme(
            key: "pixel", name: "PIXEL ARCADE!", unlockPerfects: 250,
            tileColors: palette(0xFF3F5E, 0x35C8FF, 0x4BE36E, 0xFFE03A),
            laneLine: UIColor(red: 0.50, green: 0.60, blue: 1, alpha: 0.20),
            accent: UIColor(hex: 0x6AF7FF),
            art: .drawn(.pixel)
        ),
        GameTheme(
            key: "bamboo", name: "BAMBOO GROVE!", unlockPerfects: 260,
            tileColors: palette(0xE2623D, 0x4BA3C7, 0x7BC24E, 0xF2D35E),
            laneLine: UIColor(red: 0.80, green: 1, blue: 0.80, alpha: 0.16),
            accent: UIColor(hex: 0xB8F5A0),
            art: .drawn(.bamboo)
        ),
        GameTheme(
            key: "mosaic", name: "MOSAIC!", unlockPerfects: 270,
            tileColors: palette(0xE8493C, 0x2F8FD8, 0x2DB38C, 0xF5B942),
            laneLine: UIColor(red: 0.95, green: 0.80, blue: 0.60, alpha: 0.22),
            accent: UIColor(hex: 0xFFC882),
            art: .drawn(.mosaic)
        ),
        GameTheme(
            key: "amber", name: "AMBER!", unlockPerfects: 280,
            tileColors: palette(0xF0604A, 0x58B9E6, 0x7AD16B, 0xFFC93C),
            laneLine: UIColor(red: 1, green: 0.80, blue: 0.40, alpha: 0.20),
            accent: UIColor(hex: 0xFFD36A),
            art: .drawn(.amber)
        ),
        GameTheme(
            key: "lantern", name: "LANTERN NIGHT!", unlockPerfects: 290,
            tileColors: palette(0xFF5E4D, 0x5CA8FF, 0x6BE08F, 0xFFD45A),
            laneLine: UIColor(red: 1, green: 0.70, blue: 0.50, alpha: 0.16),
            accent: UIColor(hex: 0xFFB36B),
            art: .drawn(.lantern)
        ),
        GameTheme(
            key: "foundry", name: "FOUNDRY!", unlockPerfects: 300,
            tileColors: palette(0xFF5A3C, 0x3FB8E8, 0x4DD682, 0xFFD23A),
            laneLine: UIColor(red: 0.70, green: 0.75, blue: 0.80, alpha: 0.18),
            accent: UIColor(hex: 0xFF9A4D),
            art: .drawn(.foundry)
        ),
        GameTheme(
            key: "sundae", name: "SUNDAE!", unlockPerfects: 310,
            tileColors: palette(0xFF6F91, 0x5CC8FF, 0x7EE0A0, 0xFFD166),
            laneLine: UIColor(red: 0.90, green: 0.70, blue: 0.50, alpha: 0.14),
            accent: UIColor(hex: 0xFF8FA8),
            art: .drawn(.sundae)
        ),
        GameTheme(
            key: "diner", name: "NEON DINER!", unlockPerfects: 320,
            tileColors: palette(0xFF3E8A, 0x2EE0FF, 0x4DF28C, 0xFFE95C),
            laneLine: UIColor(red: 1, green: 1, blue: 1, alpha: 0.18),
            accent: UIColor(hex: 0xFF4FA0),
            art: .drawn(.diner)
        ),
        GameTheme(
            key: "velvet", name: "VELVET STAGE!", unlockPerfects: 330,
            tileColors: palette(0xE03E4E, 0x4A8FE0, 0x3DB86C, 0xF5C451),
            laneLine: UIColor(red: 0.95, green: 0.80, blue: 0.50, alpha: 0.18),
            accent: UIColor(hex: 0xFFD46B),
            art: .drawn(.velvet)
        ),
        GameTheme(
            key: "copper", name: "PATINA!", unlockPerfects: 340,
            tileColors: palette(0xE8664A, 0x3CC2C9, 0x64D08C, 0xF2C14E),
            laneLine: UIColor(red: 0.90, green: 0.60, blue: 0.40, alpha: 0.20),
            accent: UIColor(hex: 0x7FF2E4),
            art: .drawn(.copper)
        ),
        GameTheme(
            key: "honeycomb", name: "HONEYCOMB!", unlockPerfects: 350,
            tileColors: palette(0xF2553F, 0x3AA0E6, 0x62D17A, 0xFFC630),
            laneLine: UIColor(red: 1, green: 0.85, blue: 0.40, alpha: 0.20),
            accent: UIColor(hex: 0xFFD95E),
            art: .drawn(.honeycomb)
        ),
        GameTheme(
            key: "boardwalk", name: "BOARDWALK!", unlockPerfects: 360,
            tileColors: palette(0xFF6A5C, 0x3EB1FF, 0x52D394, 0xFFC94D),
            laneLine: UIColor(red: 1, green: 0.90, blue: 0.70, alpha: 0.18),
            accent: UIColor(hex: 0xFFB86B),
            art: .drawn(.boardwalk)
        ),
        GameTheme(
            key: "stained", name: "STAINED GLASS!", unlockPerfects: 370,
            tileColors: palette(0xFF4D8D, 0x3DC8FF, 0x55E39A, 0xFFE25E),
            laneLine: UIColor(red: 0.95, green: 0.90, blue: 1, alpha: 0.16),
            accent: UIColor(hex: 0xF6C8FF),
            art: .drawn(.stained)
        ),
        GameTheme(
            key: "skyisle", name: "SKY ISLANDS!", unlockPerfects: 380,
            tileColors: palette(0xFF7F7F, 0x5CB8FF, 0x6BE3A0, 0xFFD870),
            laneLine: UIColor(red: 1, green: 1, blue: 1, alpha: 0.24),
            accent: UIColor(hex: 0xBDEBFF),
            art: .drawn(.skyIsland)
        ),
        GameTheme(
            key: "bubblegum", name: "BUBBLEGUM!", unlockPerfects: 390,
            tileColors: palette(0xFF4FA3, 0x52C9FF, 0x6EE7A5, 0xFFE15A),
            laneLine: UIColor(red: 1, green: 0.70, blue: 0.90, alpha: 0.20),
            accent: UIColor(hex: 0xFFA6DB),
            art: .drawn(.bubblegum)
        ),
    ]

    /// The most looks the game shows: the forty it carries, and six that a
    /// server pack may add.
    static let maximumThemes = 46

    /// Adds the looks the server sent after the ones in the app, so a new
    /// background and its tiles arrive without a new build. A look that is
    /// already there is left alone, the thresholds of the looks in the app never
    /// move, and anything past `maximumThemes` is dropped.
    @MainActor
    static func add(_ themes: [GameTheme]) {
        var added = false
        for theme in themes where all.count < maximumThemes {
            guard !all.contains(where: { $0.key == theme.key }) else { continue }
            all.append(theme)
            added = true
        }
        guard added else { return }
        // The new looks are painted behind the ones on screen, so a run that
        // reaches one finds its art decoded rather than a bare tile.
        ThemeArt.shared.reload()
    }

    /// Perfects between each new background and matching tile palette.
    static let perfectsPerThemeChange = 10

    /// Which milestone slot a run is in after this many cumulative Perfect
    /// catches. Slots are canonical positions in `all`; `lookOrder` says which
    /// look fills each slot for a given run.
    static func index(forPerfectCatches perfectCatches: Int) -> Int {
        let perfectCatches = max(0, perfectCatches)
        let last = all.count - 1
        guard let lastUnlock = all.last?.unlockPerfects, perfectCatches >= lastUnlock else {
            return all.lastIndex { perfectCatches >= $0.unlockPerfects } ?? 0
        }
        let steps = (perfectCatches - lastUnlock) / perfectsPerThemeChange
        // steps 0 -> last theme, then 1, 2, ... last, 1, 2, ...
        return 1 + (last - 1 + steps) % last
    }

    /// The look each milestone slot shows in one run. Slot 0 is always the
    /// opening look; the rest are shuffled from the run's seed, so every run
    /// takes a different route through the looks. Unlock thresholds are not
    /// touched by this: only which look appears at each one.
    static func lookOrder(seed: UInt64) -> [Int] {
        var rng = SeedableRandomNumberGenerator(seed: seed ^ 0x100C_0DE5_5EED)
        var rest = Array(1..<all.count)
        rest.shuffle(using: &rng)
        return [0] + rest
    }

    static func theme(at index: Int) -> GameTheme? {
        all.indices.contains(index) ? all[index] : nil
    }

    /// Tile art is drawn bigger than the tile by this share of its size on each
    /// side, for the baked-in drop shadow (PAD / TILE_W and PAD / TILE_H in the
    /// art script, and the same frame in ThemeArtwork.swift).
    static let tileArtPadding = CGSize(width: 36.0 / 270.0, height: 36.0 / 360.0)

    static func tileImageName(theme: Int, element: Int) -> String {
        let elements = ["fire", "water", "leaf", "lightning"]
        let key = Self.theme(at: theme)?.key ?? all[0].key
        let picked = ((element % elements.count) + elements.count) % elements.count
        return "tile_\(key)_\(elements[picked])"
    }

    static func backgroundImageName(theme: Int) -> String {
        "bg_\(Self.theme(at: theme)?.key ?? all[0].key)"
    }
}

/// Decoded art, a look at a time: tiles and a backdrop are large, so only the
/// looks around the one on screen are kept — and every look on the way is
/// painted in the background well before the run reaches it, so a tile never
/// shows up as a bare rectangle and then fills its texture in.
@MainActor
final class ThemeArt: ObservableObject {
    static let shared = ThemeArt()

    private var tiles: [Int: [Int: UIImage]] = [:]
    private var tileOrder: [Int] = []
    private var backgrounds: [Int: UIImage] = [:]
    private var backgroundOrder: [Int] = []
    private var pending: Set<String> = []
    /// True once every look's tiles are decoded. The opening screen waits for
    /// it: opening in two or three seconds is fine, a first run on bare tiles
    /// that fill in under the player is not.
    @Published private(set) var isPrepared = false
    /// True once the opening look's tiles and backdrop are decoded. The start
    /// prompt arrives as soon as it is, while the other looks keep decoding
    /// behind it, so the game opens quickly and is still ready.
    @Published private(set) var openingReady = false
    private var isCheckingAll = false

    /// Looks kept decoded: the ones a run can reach soon, plus the opening
    /// look. Painted art is kept on the device, so a look dropped from memory is
    /// decoded again from a small PNG rather than painted again.
    private static let cachedThemes = 8
    private static let cachedBackdrops = 3

    /// Art is painted here, off the frame path. The priority is the point: a
    /// run reaches its next look within a handful of Perfects, and work left at
    /// `.utility` loses the CPU to the frames the game is drawing and lands
    /// after the tiles it was painted for.
    private static let queue = DispatchQueue(
        label: "sigil-catch.theme-art",
        qos: .userInitiated,
        attributes: .concurrent
    )

    init() {}

    /// The tile, painted now when it is not decoded yet. A tile drawn without
    /// its art is a bare rectangle that does not belong to the look on screen,
    /// so the one moment it costs is worth paying rather than showing the
    /// wrong thing; the prefetch below is what keeps it from ever being needed.
    func tile(theme: Int, element: Int) -> UIImage? {
        guard let themeData = GameThemes.theme(at: theme) else { return nil }
        let element = ((element % 4) + 4) % 4
        if let cached = tiles[theme]?[element] { return cached }
        guard let image = Self.renderTile(themeData, theme: theme, element: element) else { return nil }
        store(tile: image, theme: theme, element: element)
        return image
    }

    func background(theme: Int) -> UIImage? {
        guard let themeData = GameThemes.theme(at: theme) else { return nil }
        if let cached = backgrounds[theme] { return cached }
        guard let image = Self.renderBackground(themeData, theme: theme) else { return nil }
        store(background: image, theme: theme)
        return image
    }

    /// The backdrop only when it is already decoded: it is a whole screen of
    /// pixels, and painting it inside a frame is a freeze the player feels.
    func cachedBackground(theme: Int) -> UIImage? {
        backgrounds[theme]
    }

    /// Decodes a look's art ahead of time, so reaching it does not hitch.
    func preload(theme: Int) {
        prefetch(theme: theme)
    }

    /// Paints the opening look first, then the looks just behind it, and marks
    /// the game ready when those have landed. Looks further on are decoded when
    /// a run reaches the milestone before them (see `prefetch(around:)`), so the
    /// launch does not decode every look the game carries.
    func prefetchAll() {
        prefetch(theme: 0)
        prefetch(theme: 1)
        guard !isPrepared, !isCheckingAll else { return }
        isCheckingAll = true
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))
                guard let self, !Task.isCancelled else { return }
                // The opening look first: the prompt comes as soon as it and
                // its backdrop are painted.
                if !self.openingReady,
                   self.tileReady(theme: 0),
                   self.cachedBackground(theme: 0) != nil {
                    self.openingReady = true
                }
                guard self.openingReady, self.tileReady(theme: 1) else { continue }
                self.isPrepared = true
                self.isCheckingAll = false
                return
            }
        }
    }

    /// Looks decoded ahead of the run's milestone: a run's theme changes are
    /// covered before it starts, so a theme change never waits on the art.
    private static let lookahead = 6    /// Decodes the looks that a run can reach next. `looks` is the run's look
    /// order, `slot` its current milestone. `dropping` lets go of the looks the
    /// run has moved past, and only then: during a run the art is never released
    /// and read again, which is the work that made a theme change hitch.
    func prefetch(around slot: Int, looks: [Int], dropping: Bool) {
        guard !looks.isEmpty else { return }
        var wanted: [Int] = [0]
        for step in 0...Self.lookahead {
            wanted.append(looks[(slot + step) % looks.count])
        }
        for theme in wanted { prefetch(theme: theme) }
        guard dropping else { return }
        let keep = Set(wanted)
        for theme in Array(tiles.keys) where !keep.contains(theme) {
            tiles.removeValue(forKey: theme)
            tileOrder.removeAll { $0 == theme }
        }
        for theme in Array(backgrounds.keys) where !keep.contains(theme) {
            backgrounds.removeValue(forKey: theme)
            backgroundOrder.removeAll { $0 == theme }
        }
    }

    private func tileReady(theme: Int) -> Bool {
        tiles[theme]?.count == 4
    }

    // MARK: Kept on the device

    /// Where painted art is kept between launches. A look that has been painted
    /// once is decoded from a small PNG next time instead of being painted
    /// again, so the app opens faster on every launch after the first.
    private static let cacheDirectory: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("sigil-catch-art", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    private static func tileCacheName(theme: Int, element: Int) -> String {
        let key = GameThemes.theme(at: theme)?.key ?? "look"
        return "tile-\(theme)-\(key)-\(element).png"
    }

    private static func backdropCacheName(theme: Int) -> String {
        let key = GameThemes.theme(at: theme)?.key ?? "look"
        return "backdrop-\(theme)-\(key).png"
    }

    private static func cachedArt(named name: String) -> UIImage? {
        let url = cacheDirectory.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url),
              let image = UIImage(data: data) else { return nil }
        return image.preparingForDisplay() ?? image
    }

    private static func keepArt(_ image: UIImage, named name: String) {
        guard let data = image.pngData() else { return }
        try? data.write(to: cacheDirectory.appendingPathComponent(name), options: .atomic)
    }

    func prefetch(theme: Int) {
        guard let themeData = GameThemes.theme(at: theme) else { return }
        if tiles[theme] == nil {
            let key = "tiles-\(theme)"
            if pending.insert(key).inserted {
                Self.queue.async {
                    var rendered: [Int: UIImage] = [:]
                    for element in 0..<4 {
                        // Once a look has been painted, its art is kept on the
                        // device, so the next launch decodes a small PNG
                        // instead of painting the pixels again.
                        if let kept = Self.cachedArt(named: Self.tileCacheName(theme: theme, element: element)) {
                            rendered[element] = kept
                        } else if let image = Self.renderTile(themeData, theme: theme, element: element) {
                            rendered[element] = image
                            Self.keepArt(image, named: Self.tileCacheName(theme: theme, element: element))
                        }
                    }
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.pending.remove(key)
                        for (element, image) in rendered {
                            self.store(tile: image, theme: theme, element: element)
                        }
                    }
                }
            }
        }
        if backgrounds[theme] == nil {
            let key = "backdrop-\(theme)"
            if pending.insert(key).inserted {
                Self.queue.async {
                    let kept = Self.cachedArt(named: Self.backdropCacheName(theme: theme))
                    let rendered = kept ?? Self.renderBackground(themeData, theme: theme)
                    if kept == nil, let rendered {
                        Self.keepArt(rendered, named: Self.backdropCacheName(theme: theme))
                    }
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.pending.remove(key)
                        if let rendered { self.store(background: rendered, theme: theme) }
                    }
                }
            }
        }
    }

    // MARK: Storage

    private func store(tile image: UIImage, theme: Int, element: Int) {
        if tiles[theme] == nil {
            tileOrder.removeAll { $0 == theme }
            tileOrder.append(theme)
            while tileOrder.count > Self.cachedThemes {
                tiles.removeValue(forKey: tileOrder.removeFirst())
            }
        }
        tiles[theme, default: [:]][element] = image
    }

    private func store(background image: UIImage, theme: Int) {
        if backgrounds[theme] == nil {
            backgroundOrder.removeAll { $0 == theme }
            backgroundOrder.append(theme)
            while backgroundOrder.count > Self.cachedBackdrops {
                backgrounds.removeValue(forKey: backgroundOrder.removeFirst())
            }
        }
        backgrounds[theme] = image
    }

    /// Decodes the looks that just arrived from the server, after the ones in
    /// the app were already decoded. The opening look is on screen by then, so
    /// the start prompt is not taken back for them.
    func reload() {
        isPrepared = false
        prefetchAll()
    }

    // MARK: Rendering

    private nonisolated static func renderTile(_ theme: GameTheme, theme index: Int, element: Int) -> UIImage? {
        switch theme.art {
        case .textured:
            guard let image = UIImage(named: GameThemes.tileImageName(theme: index, element: element)) else {
                return nil
            }
            return image.preparingForDisplay() ?? image
        case .drawn(let drawn):
            let color = theme.tileColors.indices.contains(element) ? theme.tileColors[element] : UIColor.white
            return drawn.tileImage(color: color, element: element)
        case .remote:
            // A look from the server: its art is downloaded once and kept on
            // the device, and until it lands the tile is left out rather than
            // painted bare.
            return RemoteThemePack.tile(themeKey: theme.key, element: element)
        }
    }

    private nonisolated static func renderBackground(_ theme: GameTheme, theme index: Int) -> UIImage? {
        switch theme.art {
        case .textured:
            guard let image = UIImage(named: GameThemes.backgroundImageName(theme: index)) else { return nil }
            return image.preparingForDisplay() ?? image
        case .drawn(let drawn):
            return drawn.backgroundImage()
        case .remote:
            return RemoteThemePack.background(themeKey: theme.key)
        }
    }
}
