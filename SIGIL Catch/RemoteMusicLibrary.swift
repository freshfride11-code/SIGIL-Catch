import Foundation

/// The soundtrack that is kept on the server rather than inside the app.
///
/// Each track is downloaded once into the app's cache and played from the
/// device after that, so the installed game carries no audio of its own. Every
/// download runs off the frame path, and a run never waits on the network: a
/// track that isn't on the device yet is skipped from the selection until it
/// lands, so the game stays playable offline.
@MainActor
final class RemoteMusicLibrary {
    static let shared = RemoteMusicLibrary()

    /// The Storage bucket the tracks are uploaded to. Public read, so the app
    /// needs no signed URL: the project's public key is enough.
    static let bucket = "game-audio"

    /// Where downloaded tracks are kept, between launches. Only the file system
    /// is touched, so it can be read from the frame path's caller.
    nonisolated var folder: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("sigil-catch-music", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private var downloading: Set<String> = []
    private let session: URLSession

    private init(session: URLSession = .shared) {
        self.session = session
    }

    var isConfigured: Bool { baseURL != nil && anonKey != nil }

    private var baseURL: URL? {
        guard let raw = ApiKeyManager.shared.get(key: "SUPABASE_URL")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty,
            let url = URL(string: raw) else { return nil }
        return url
    }

    private var anonKey: String? {
        guard let raw = ApiKeyManager.shared.get(key: "SUPABASE_ANON_KEY")?
            .trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        return raw
    }

    /// The file this resource is kept as, whichever extension it was saved with.
    nonisolated func cachedURL(for resource: String) -> URL? {
        for ext in GameAudio.audioExtensions {
            let url = folder.appendingPathComponent("\(resource).\(ext)")
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    nonisolated func isCached(_ resource: String) -> Bool {
        cachedURL(for: resource) != nil
    }

    /// Downloads the track off the frame path and keeps it on the device. A
    /// download that fails leaves the track out of the selection rather than
    /// holding the game up, and the next launch tries again. Every extension
    /// the app plays is tried, so an owner-supplied `.mp3` arrives as well.
    func downloadIfNeeded(_ resource: String) {
        guard !isCached(resource), !downloading.contains(resource),
              let baseURL, let anonKey else { return }
        downloading.insert(resource)
        Task { [weak self] in
            defer { self?.downloading.remove(resource) }
            guard let self else { return }
            for ext in GameAudio.audioExtensions {
                var request = URLRequest(url: baseURL.appendingPathComponent(
                    "storage/v1/object/public/\(Self.bucket)/\(resource).\(ext)"
                ))
                request.setValue(anonKey, forHTTPHeaderField: "apikey")
                if anonKey.hasPrefix("ey") {
                    request.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
                }
                guard let (data, response) = try? await session.data(for: request),
                      let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode) else { continue }
                try? data.write(
                    to: self.folder.appendingPathComponent("\(resource).\(ext)"),
                    options: .atomic
                )
                return
            }
        }
    }
}
