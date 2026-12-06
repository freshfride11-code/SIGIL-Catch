import MediaPlayer

/// A track playing in another app, read while the game is open.
struct ListeningTrack: Equatable {
    let title: String
    let artist: String
    let genre: String
}

/// What music is playing around the game, read from the system.
///
/// iOS publishes the track that is playing — Apple Music through the system
/// music player, and any other app that publishes now-playing information —
/// and this reads it while the game is open. The tracking permission gates it:
/// the music permission is asked for only when the player allowed tracking, so
/// nothing is read behind a "Ask App Not to Track", and a player who refuses
/// the music permission is left alone too.
///
/// Nothing here is sent anywhere: the title, the artist and the genre stay on
/// the device, and only the genre tilts which of the game's own songs plays
/// next, so taste never leaves the phone. A pause is the moment it is read:
/// the app a player left the game for is the one whose music names the taste.
@MainActor
final class MusicListeningSignal {
    static let shared = MusicListeningSignal()

    @Published private(set) var nowPlaying: ListeningTrack?
    /// True once the music library permission has been allowed.
    @Published private(set) var isAllowed = false
    /// Genres heard since the app opened, with how many tracks of each.
    private(set) var genreCounts: [String: Int] = [:]
    private var isRequesting = false

    /// The genre heard most since the app opened, if any. The genre is all the
    /// recommendation ever sees: never a title, an artist or a play count.
    var topGenre: String? {
        genreCounts.max { $0.value < $1.value }?.key
    }

    /// Asks for the music library permission, which is what lets the game read
    /// the track that is playing. Asked only when tracking is allowed, and the
    /// system asks the player only the first time.
    func requestAccess() async {
        guard !isRequesting else { return }
        isRequesting = true
        defer { isRequesting = false }
        if MPMediaLibrary.authorizationStatus() == .notDetermined {
            await withCheckedContinuation { continuation in
                MPMediaLibrary.requestAuthorization { _ in
                    continuation.resume()
                }
            }
        }
        isAllowed = MPMediaLibrary.authorizationStatus() == .authorized
        refresh()
    }

    /// Reads what is playing, on the way back to the game and on a pause, so a
    /// song still playing in another app names the taste it left.
    func refresh() {
        guard isAllowed else { return }
        let player = MPMusicPlayerController.systemMusicPlayer
        let item = player.nowPlayingItem
        let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
        let isPlaying = player.playbackState == .playing
            || MPNowPlayingInfoCenter.default().playbackState == .playing
        let title = item?.title ?? info?[MPMediaItemPropertyTitle] as? String
        let artist = item?.artist ?? info?[MPMediaItemPropertyArtist] as? String
        let genre = item?.genre ?? info?[MPMediaItemPropertyGenre] as? String
        guard isPlaying, let title, !title.isEmpty else {
            nowPlaying = nil
            return
        }
        let track = ListeningTrack(
            title: title,
            artist: artist ?? "",
            genre: (genre ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        )
        nowPlaying = track
        if !track.genre.isEmpty {
            genreCounts[track.genre, default: 0] += 1
        }
    }
}
