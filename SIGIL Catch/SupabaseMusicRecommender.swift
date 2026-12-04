import Foundation

/// The Supabase backend's recommendation service.
///
/// It speaks HTTPS to two edge functions (`music-recommendation` and
/// `music-events`), keeps the regional aggregate server-side, and blends it
/// with the same transparent scoring the local provider uses. Every call is
/// asynchronous and off the frame path, and no run ever waits on it: the local
/// random choice plays if the network is slow, unavailable or answers with
/// something this app cannot play.
///
/// What leaves the device: a coarse region code, the candidate arrangement ids,
/// what was just played, and which arrangement was chosen or started. Never the
/// exact device model, the score, a run's failure reason, an ad interaction or
/// any advertising identifier.
@MainActor
final class SupabaseMusicRecommender: MusicRecommendationProviding {
    static let baseURLKey = "SUPABASE_URL"
    static let anonKeyKey = "SUPABASE_ANON_KEY"
    static let installationTokenKey = "sigil-catch-installation-token"

    /// A run's suggestion is never worth waiting for; after this the local
    /// choice plays instead. Nonisolated so it can be a default argument.
    nonisolated private static let timeout: TimeInterval = 1.5
    /// How long events wait to be batched into one request.
    private static let flushDelay: Duration = .seconds(1.5)

    private let local: LocalMusicRecommender
    private let defaults: UserDefaults
    private let session: URLSession
    private var queued: [RemoteEvent] = []
    private var flushTask: Task<Void, Never>?

    /// The device's selected region, a coarse prior only. No GPS is requested;
    /// a person's own choices always outweigh what their region plays.
    var regionCode: String? {
        Locale.current.region?.identifier.uppercased()
    }

    private var baseURL: URL? {
        guard let raw = ApiKeyManager.shared.get(key: Self.baseURLKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty,
            let url = URL(string: raw) else { return nil }
        return url
    }

    private var anonKey: String? {
        guard let raw = ApiKeyManager.shared.get(key: Self.anonKeyKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        return raw
    }

    /// A first-party pseudonymous token, only so the backend can count distinct
    /// installations. It is never an advertising identifier.
    private var installationToken: String {
        if let stored = defaults.string(forKey: Self.installationTokenKey) { return stored }
        let token = UUID().uuidString
        defaults.set(token, forKey: Self.installationTokenKey)
        return token
    }

    init(local: LocalMusicRecommender, defaults: UserDefaults, session: URLSession = .shared) {
        self.local = local
        self.defaults = defaults
        self.session = session
    }

    // MARK: MusicRecommendationProviding

    func cachedRecommendation() -> MusicRecommendation? {
        local.cachedRecommendation()
    }

    func cachedArrangement() -> MusicArrangement? {
        local.cachedArrangement()
    }

    func recommendation(for context: RecommendationContext) async -> MusicRecommendation? {
        let fallback = await local.recommendation(for: context)
        guard context.personalizationEnabled,
              let baseURL, let anonKey,
              let answer = await remoteRecommendation(for: context, baseURL: baseURL, anonKey: anonKey) else {
            return fallback
        }
        local.store(answer)
        return answer
    }

    func record(_ event: RecommendationEvent) async {
        await local.record(event)
        guard let payload = payload(for: event) else { return }
        queued.append(payload)
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: Self.flushDelay)
            guard let self else { return }
            await self.flush()
        }
    }

    func resetStoredData() {
        local.resetStoredData()
        queued.removeAll()
        flushTask?.cancel()
        flushTask = nil
        defaults.removeObject(forKey: Self.installationTokenKey)
    }

    // MARK: Remote

    private func remoteRecommendation(
        for context: RecommendationContext,
        baseURL: URL,
        anonKey: String
    ) async -> MusicRecommendation? {
        let candidates = context.candidateIDs.filter { MusicArrangement.withIdentifier($0) != nil }
        guard !candidates.isEmpty else { return nil }

        let request = RemoteRequest(
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0",
            regionCode: regionCode,
            candidateIDs: candidates,
            recentArrangementIDs: context.recentArrangementIDs,
            personalizationEnabled: true
        )
        // The edge function reads these fields at the top level of the body.
        guard let response: RemoteResponse = await post(
            request,
            to: baseURL.appending(path: "functions/v1/music-recommendation"),
            anonKey: anonKey
        ), response.schemaVersion == 1 else {
            return nil
        }

        // Only an id this app can actually play is ever used, whatever names
        // the server sends back.
        let regional = response.tallies.reduce(into: [String: RecommendationTally]()) { tallies, entry in
            guard candidates.contains(entry.key), MusicArrangement.withIdentifier(entry.key) != nil else { return }
            tallies[entry.key] = RecommendationTally(
                positive: entry.value.positive,
                negative: entry.value.negative,
                exposures: entry.value.positive + entry.value.negative
            )
        }
        let weight = min(max(response.regionalWeight, 0), 1)
        var generator = SystemRandomNumberGenerator()
        guard let chosen = RecommendationScoring.choose(
            candidates: candidates,
            avoiding: context.recentArrangementIDs.first,
            global: local.tallies(),
            regional: regional,
            weight: weight,
            using: &generator
        ) else { return nil }

        return MusicRecommendation(
            arrangementID: chosen,
            source: weight > 0 ? .regionalBlend : .global,
            recommendationID: UUID().uuidString
        )
    }

    private func flush() async {
        let batch = queued
        queued.removeAll()
        flushTask = nil
        guard !batch.isEmpty, let baseURL, let anonKey else { return }
        _ = await post(
            RemoteEventEnvelope(events: batch),
            to: baseURL.appending(path: "functions/v1/music-events"),
            anonKey: anonKey,
            timeout: 5
        ) as RemoteAck?
    }

    private func payload(for event: RecommendationEvent) -> RemoteEvent? {
        let id: String
        switch event {
        case .arrangementSelected(let value),
             .playbackStarted(let value),
             .playbackMilestone(let value):
            id = value
        }
        guard MusicArrangement.withIdentifier(id) != nil else { return nil }
        let name: String
        var liked: Bool?
        switch event {
        case .arrangementSelected: name = "arrangement_selected"
        case .playbackStarted: name = "playback_started"
        case .playbackMilestone:
            name = "playback_milestone"
            // The run reached a milestone with this arrangement: the only
            // positive this app reports, and it names the arrangement alone.
            liked = true
        }
        return RemoteEvent(
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0",
            regionCode: regionCode,
            arrangementID: id,
            event: name,
            liked: liked,
            installationToken: installationToken
        )
    }

    private func post<T: Decodable, Body: Encodable>(
        _ body: Body,
        to url: URL,
        anonKey: String,
        timeout: TimeInterval = timeout
    ) async -> T? {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        // The publishable and anon keys both go in `apikey`; only a JWT-shaped
        // key also goes in `Authorization`, which is what the gateway verifies.
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        if anonKey.hasPrefix("ey") {
            request.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(body)
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    // MARK: Wire format (see supabase/README.md)

    private struct RemoteRequest: Encodable {
        let schemaVersion = 1
        let appVersion: String
        let regionCode: String?
        let capabilityTier = "unknown"
        let candidateIDs: [String]
        let recentArrangementIDs: [String]
        let personalizationEnabled: Bool
    }

    private struct RemoteResponse: Decodable {
        let schemaVersion: Int
        let modelVersion: String?
        let regionCode: String?
        let regionalWeight: Double
        let tallies: [String: RemoteTally]
    }

    private struct RemoteTally: Decodable {
        let positive: Double
        let negative: Double
    }

    private struct RemoteEventEnvelope: Encodable {
        let events: [RemoteEvent]
    }

    private struct RemoteEvent: Encodable {
        let schemaVersion = 1
        let appVersion: String
        let regionCode: String?
        let arrangementID: String
        let event: String
        /// Only set for a run that kept the track: the one positive signal.
        let liked: Bool?
        let installationToken: String?
    }

    private struct RemoteAck: Decodable {
        let accepted: Int?
    }
}
