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

    /// Reads the pack from the server. A pack that cannot be read leaves the
    /// looks in the app alone: nothing is ever taken out of a run by it.
    static func fetch() async -> [GameTheme] {
        guard let data = await download(manifestName),
              let remote = try? JSONDecoder().decode([RemoteTheme].self, from: data) else {
            return []
        }
        return remote.prefix(maximumThemes).compactMap(theme(from:))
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
        return image(named: "\(themeKey)_\(elements[picked])", kind: "tile")
    }

    nonisolated static func background(themeKey: String) -> UIImage? {
        image(named: "\(themeKey)_bg", kind: "backdrop")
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

    private static func image(named name: String, kind: String) -> UIImage? {
        if let url = cachedURL(named: name),
           let image = UIImage(contentsOfFile: url.path) {
            return image.preparingForDisplay() ?? image
        }
        guard let data = downloadSync("themes/\(name).jpg")
            ?? downloadSync("themes/\(name).png") else { return nil }
        try? data.write(to: cacheDirectory.appendingPathComponent("\(name).jpg"), options: .atomic)
        return UIImage(data: data)
    }

    // MARK: Requests

    /// Downloads one file off the frame path, so a theme that is not on the
    /// device yet never holds up the run waiting for it.
    private static func downloadSync(_ path: String) -> Data? {
        guard let request = request(for: path) else { return nil }
        let semaphore = DispatchSemaphore(value: 0)
        var result: Data?
        URLSession.shared.dataTask(with: request) { data, response, _ in
            if let http = response as? HTTPURLResponse,
               (200..<300).contains(http.statusCode) {
                result = data
            }
            semaphore.signal()
        }.resume()
        _ = semaphore.wait(timeout: .now() + 8)
        return result
    }

    private static func download(_ path: String) async -> Data? {
        guard let request = request(for: path) else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        return data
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
