import Foundation
import UIKit

/// The looks that are kept on the server rather than inside the app, so a new
/// background with its own tiles arrives without a new build.
///
/// The bucket holds `themes/themes.json`, a list of looks, and each look's art:
/// `themes/<key>_bg.jpg` and `themes/<key>_fire.jpg`, `_water`, `_leaf`,
/// `_lightning`. A look is downloaded once and kept on the device; a look whose
/// art is not downloaded yet is skipped rather than holding the game up.
enum RemoteThemePack {
    /// The bucket the soundtrack is in as well; one public bucket serves both,
    /// so a new theme needs no new bucket.
    static let bucket = "game-audio"
    private static let manifestName = "themes/themes.json"
    /// How many looks one pack may add: every look is decoded at launch, and a
    /// pack that grew without a limit would grow the app's memory with it.
    static let maximumThemes = 6

    /// One look as the pack describes it. A theme that cannot be read is
    /// dropped rather than guessed at, so a malformed entry never paints a
    /// look that is not the one meant for it.
    private struct RemoteTheme: Decodable {
        let key: String
        let name: String
        let unlockPerfects: Int
        /// Tile colours in element order, as hex: "#FF4F86".
        let tileColors: [String]
        let laneLine: String
        let accent: String
    }

    // MARK: Loading

    /// Reads the pack from the server, then downloads each look's art before the
    /// look joins the rotation, so a look never appears in a run before its art
    /// is on the device. A look whose art cannot be downloaded is left out
    /// rather than painted bare, and a pack that cannot be read leaves the
    /// looks in the app alone.
    static func fetch() async -> [GameTheme] {
        guard let data = await download(manifestName),
              let remote = try? JSONDecoder().decode([RemoteTheme].self, from: data) else {
            return []
        }
        var themes: [GameTheme] = []
        for entry in remote.prefix(maximumThemes) {
            guard let theme = theme(from: entry) else { continue }
            guard await prefetch(themeKey: theme.key) else { continue }
            themes.append(theme)
        }
        return themes
    }

    private static func theme(from remote: RemoteTheme) -> GameTheme? {
        guard !remote.key.isEmpty,
              !remote.name.isEmpty,
              remote.tileColors.count == 4,
              let laneLine = UIColor(hexString: remote.laneLine),
              let accent = UIColor(hexString: remote.accent) else { return nil }
        let colors = remote.tileColors.compactMap(UIColor.init(hexString:))
        guard colors.count == 4 else { return nil }
        return GameTheme(
            key: remote.key,
            name: remote.name,
            unlockPerfects: remote.unlockPerfects,
            tileColors: colors,
            laneLine: laneLine,
            accent: accent,
            art: .remote
        )
    }

    // MARK: Art

    private static let elements = ["fire", "water", "leaf", "lightning"]

    /// The tile of a look, from the device when it has been downloaded before,
    /// from the server otherwise. `nil` when it is not on the device yet, so a
    /// tile is left out of the rotation until it lands rather than painted bare.
    nonisolated static func tile(themeKey: String, element: Int) -> UIImage? {
        let picked = ((element % elements.count) + elements.count) % elements.count
        return image(named: "\(themeKey)_\(elements[picked])")
    }

    nonisolated static func background(themeKey: String) -> UIImage? {
        image(named: "\(themeKey)_bg")
    }

    /// Where downloaded art is kept between launches, so a look is fetched once.
    private static var cacheDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("sigil-catch-themes", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func cachedURL(named name: String) -> URL? {
        for ext in ["jpg", "png"] {
            let url = cacheDirectory.appendingPathComponent("\(name).\(ext)")
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    private static func image(named name: String) -> UIImage? {
        // A look is painted only from the device: the art was downloaded before
        // the look joined the rotation, so painting never waits on the network
        // and a run never hitches as it reaches a new look.
        guard let url = cachedURL(named: name),
              let image = UIImage(contentsOfFile: url.path) else { return nil }
        return image.preparingForDisplay() ?? image
    }

    // MARK: Requests

    private static func download(_ path: String) async -> Data? {
        guard let request = request(for: path) else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        return data
    }

    /// Downloads the look's backdrop and four tiles, so every image is on the
    /// device before the look can appear. The five files are fetched together,
    /// one look at a time, so a pack of looks never floods the network.
    nonisolated static func prefetch(themeKey: String) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            for name in fileNames(themeKey: themeKey) {
                group.addTask { await keep(named: name) }
            }
            var ready = true
            for await kept in group {
                ready = kept && ready
            }
            return ready
        }
    }

    private static func fileNames(themeKey: String) -> [String] {
        var names = ["\(themeKey)_bg"]
        for element in elements {
            names.append("\(themeKey)_\(element)")
        }
        return names
    }

    private static func keep(named name: String) async -> Bool {
        if cachedURL(named: name) != nil { return true }
        guard let data = await download("themes/\(name).jpg") else { return false }
        return (try? data.write(to: cacheDirectory.appendingPathComponent("\(name).jpg"), options: .atomic)) != nil
    }

    private static func request(for path: String) -> URLRequest? {
        guard let rawURL = ApiKeyManager.shared.get(key: "SUPABASE_URL")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !rawURL.isEmpty,
            let anonKey = ApiKeyManager.shared.get(key: "SUPABASE_ANON_KEY")?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !anonKey.isEmpty,
            let base = URL(string: rawURL),
            let url = URL(string: "storage/v1/object/public/\(bucket)/\(path)", relativeTo: base) else {
            return nil
        }
        var request = URLRequest(url: url, timeoutInterval: 6)
        // The publishable and anon keys both go in `apikey`; only a JWT-shaped
        // key also goes in `Authorization`, which is what the gateway verifies.
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        if anonKey.hasPrefix("ey") {
            request.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        }
        return request
    }
}

extension UIColor {
    /// A colour from the pack, written as "#FF4F86". Anything else is no
    /// colour at all, so a malformed entry is dropped rather than guessed at.
    convenience init?(hexString: String) {
        var digits = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(hex: value)
    }
}
