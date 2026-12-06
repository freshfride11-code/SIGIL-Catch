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

    /// How many songs sent off the songs page the game keeps. Each one is
    /// decoded whole in memory, so a handful is what a phone can hold.
    nonisolated static let maximumUploads = 3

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

    /// The songs on the device that the app was not built with, newest first.
    /// A song sent off the songs page keeps a name this build never heard, so
    /// the game finds it here and plays it like any other complete song.
    nonisolated func uploadedSongNames() -> [String] {
        let known = MusicArrangement.knownResourceNames
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        var seen: Set<String> = []
        var songs: [(name: String, added: Date)] = []
        for file in files {
            let name = file.lastPathComponent
            guard name.hasPrefix("music_"), let ext = extensionOf(name) else { continue }
            let resource = String(name.dropLast(ext.count + 1))
            guard !known.contains(resource), !seen.contains(resource) else { continue }
            let added = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            seen.insert(resource)
            songs.append((resource, added))
        }
        return songs.sorted { $0.added > $1.added }.map(\.name)
    }

    /// Downloads the track off the frame path and keeps it on the device. A
    /// download that fails leaves the track out of the selection rather than
    /// holding the game up, and the next launch tries again. Every extension
    /// the app plays is tried, so an owner-supplied `.mp3` arrives as well.
    func downloadIfNeeded(_ resource: String) {
        guard !isCached(resource), !downloading.contains(resource) else { return }
        downloading.insert(resource)
        Task { [weak self] in
            defer { self?.downloading.remove(resource) }
            guard let self else { return }
            for ext in GameAudio.audioExtensions {
                if await self.download(file: "\(resource).\(ext)") { return }
            }
        }
    }

    /// Picks up the songs that were sent off the songs page since this launch:
    /// the newest few in the bucket that are not on the device yet, one at a
    /// time and off the frame path. It returns the songs on the device after,
    /// newest first, so the caller can decode the ones that are new to it.
    /// Nothing ever waits on it, and a download that fails is tried again the
    /// next time the game opens.
    func refreshUploads() async -> [String] {
        var fetched = 0
        for file in await bucketSongs() {
            if fetched >= Self.maximumUploads { break }
            guard !isCached(resource(of: file)) else { continue }
            if await download(file: file) { fetched += 1 }
        }
        return uploadedSongNames()
    }

    // MARK: Bucket

    /// The songs in the bucket that the app was not built with, newest first.
    /// A file with no audio extension and a file the build already carries are
    /// both left out: the first cannot play, the second is in the game.
    private func bucketSongs() async -> [String] {
        guard let baseURL, let anonKey,
              let body = try? JSONSerialization.data(withJSONObject: [
                  "prefix": "", "limit": 100,
                  "sortBy": ["column": "name", "order": "asc"]
              ]) else { return [] }
        var request = URLRequest(url: baseURL.appendingPathComponent(
            "storage/v1/object/list/\(Self.bucket)"
        ))
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        if anonKey.hasPrefix("ey") {
            request.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return [] }
        let known = MusicArrangement.knownResourceNames
        // The bucket stamps each entry when it last changed, which is the order
        // a song was sent in; a name without one falls back to its own order.
        return items
            .compactMap { item -> (name: String, sent: Date)? in
                guard let name = item["name"] as? String,
                      extensionOf(name) != nil,
                      !known.contains(resource(of: name)) else { return nil }
                let stamp = item["updated_at"] as? String ?? item["created_at"] as? String
                return (name, stamp.flatMap(Self.date(from:)) ?? .distantPast)
            }
            .sorted { $0.sent == $1.sent ? $0.name > $1.name : $0.sent > $1.sent }
            .map(\.name)
    }

    /// Reads the timestamp the bucket stamps an entry with.
    nonisolated private static func date(from stamp: String) -> Date? {
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: stamp) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: stamp)
    }

    /// Saves one file from the bucket onto the device under the same name.
    private func download(file name: String) async -> Bool {
        guard let baseURL, let anonKey, !name.isEmpty else { return false }
        var request = URLRequest(url: baseURL.appendingPathComponent(
            "storage/v1/object/public/\(Self.bucket)/\(name)"
        ))
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        if anonKey.hasPrefix("ey") {
            request.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return false }
        try? data.write(to: folder.appendingPathComponent(name), options: .atomic)
        return true
    }

    /// The extension this file name plays as, or nil when it is not audio.
    nonisolated private func extensionOf(_ name: String) -> String? {
        let lowercased = name.lowercased()
        return GameAudio.audioExtensions.first { lowercased.hasSuffix("." + $0) }
    }

    /// The name a file is known by in the app: its file name without the
    /// extension, so `music_my_song.m4a` and `music_my_song.mp3` are one song.
    nonisolated private func resource(of file: String) -> String {
        guard let ext = extensionOf(file) else { return file }
        return String(file.dropLast(ext.count + 1))
    }
}
