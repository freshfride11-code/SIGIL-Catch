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
    /// always had (every ten Perfect catches); the drawn looks follow them, two
    /// to a decade, from 80 to 190. Which look fills each milestone is shuffled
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
    ]

    /// The most looks the game shows: the twenty it carries, and six that a
    /// server pack may add.
    static let maximumThemes = 26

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

    /// Looks kept decoded: every look a run can show. The art is decoded at
    /// launch, so nothing is ever painted inside a frame and no look is ever
    /// dropped from under the run that is about to reach it.
    private static var cachedThemes: Int { GameThemes.all.count }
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

    /// Paints the art of every look as the app opens — the opening look first,
    /// then the rest one at a time — and marks the game ready only when the
    /// last of it has landed. The spacing keeps the decode from flooding the
    /// frames that are already drawing, and keeps the prompt quick.
    func prefetchAll() {
        prefetch(theme: 0)
        prefetch(theme: 1)
        Task { [weak self] in
            for theme in GameThemes.all.indices.dropFirst(2) {
                guard let self, !Task.isCancelled else { return }
                self.prefetch(theme: theme)
                try? await Task.sleep(for: .milliseconds(140))
            }
        }
        guard !isPrepared, !isCheckingAll else { return }
        isCheckingAll = true
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))
                guard let self, !Task.isCancelled else { return }
                // The opening look first: the prompt comes as soon as it and
                // its backdrop are painted, and the other looks are painted
                // behind it, long before the run reaches them.
                if !self.openingReady,
                   self.tileReady(theme: 0),
                   self.cachedBackground(theme: 0) != nil {
                    self.openingReady = true
                }
                guard self.openingReady,
                      GameThemes.all.indices.allSatisfy({ self.tileReady(theme: $0) }) else { continue }
                self.isPrepared = true
                self.isCheckingAll = false
                return
            }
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
