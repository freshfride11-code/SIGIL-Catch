import AVFoundation
import Foundation

/// All of the game's sound: the adaptive music (a looping track, or layers that
/// play in sync and fade in as the run builds; see `MusicArrangement`), the per-element catch sounds, the
/// pitched catch tone, and the Perfect / combo / game-over effects.
///
/// Audio is an optional layer: if a file is missing or the audio session is
/// unavailable, the game keeps running silently.
@MainActor
final class GameAudio {
    enum Effect: String, CaseIterable {
        case fire
        case water
        case leaf
        case lightning
        case perfect
        case comboUp = "combo_up"
        case gameOver = "game_over"

        var resourceName: String { "sfx_" + rawValue }
    }

    enum Stem: String, CaseIterable {
        case bounceWithMe = "bounce_with_me"
        case melody
        case drums
        case bass
        case song
        case songInstrumental = "song_instrumental"
        case songVocals = "song_vocals"
        case afrobeat
        case uploadedTrack = "uploaded_track"
        case uploadedTrackTwo = "uploaded_track_2"
        case uploadedTrackThree = "uploaded_track_3"
        case uploadedTrackFour = "uploaded_track_4"
        case uploadedTrackFive = "uploaded_track_5"
        case uploadedTrackSix = "uploaded_track_6"

        var resourceName: String { "music_" + rawValue }

        /// Layers that pass through the low-pass filter that opens as the run builds.
        /// Vocals and the Afrobeat full mix skip it, keeping their defining parts clear.
        var isFiltered: Bool { self != .drums && self != .bass && self != .songVocals && self != .afrobeat && self != .bounceWithMe }

        init?(resourceName: String) {
            guard resourceName.hasPrefix("music_") else { return nil }
            self.init(rawValue: String(resourceName.dropFirst("music_".count)))
        }
    }

    /// The original layered loop is exactly this long (16 bars at 128 BPM).
    nonisolated static let loopSeconds: Double = 30
    nonisolated static let audioExtensions = ["m4a", "mp3", "wav", "aiff", "aif", "caf", "mp4", "aac"]
    /// The newest songs sent off the songs page that are decoded at once, so the
    /// device holds what a phone can keep in memory. Set from the device profile.
    private let maximumUploadedSongs: Int
    /// The parts a song is cut into for its rounds. Set from the device
    /// profile, so an older phone holds fewer of them.
    private let songParts: Int
    /// A finished song stretches less than the instrumental loop: vocals warble
    /// when sped up much.
    private static let songTempoShare: Float = 0.5
    /// Each new round plays a little faster than the one before, up to a cap,
    /// so a song carries on by pushing its own pace. The step is small enough
    /// that the second round is barely quicker and a run can reach the later
    /// rounds rather than being run over by them.
    private static let roundSpeedStep: Float = 0.02
    private static let maximumRoundSpeed: Float = 1.25

    private let engine = AVAudioEngine()
    private let musicMixer = AVAudioMixerNode()
    private let tempo = AVAudioUnitTimePitch()
    private let melodyFilter = AVAudioUnitEQ(numberOfBands: 1)
    private let filteredMixer = AVAudioMixerNode()
    private var arrangements: [Soundtrack: [Stem: [AVAudioPCMBuffer]]] = [:]
    private var arrangement: Soundtrack?
    private var lastPlayedArrangement: Soundtrack?
    private var needsNewArrangement = false
    private var wantsMusicToPlay = false
    /// The round a run's song is on, from 1: each part of the song is one
    /// round, and every round plays faster than the one before.
    private(set) var round = 1
    /// The part of the run's song that the whole run plays: every round is
    /// that same part, one step faster. Another run picks another part, so the
    /// parts vary between runs and never inside one.
    private var runPart = 0
    /// The music's speed for the round the run is on: a small step faster
    /// each round, so the second round is barely quicker and the later rounds
    /// stay playable rather than being run over by the second one.
    private var roundSpeed: Float { Self.roundSpeed(forRound: round) }

    /// The speed a round is played at: one step faster for every round after
    /// the first, up to the cap, so a run can reach the later rounds.
    nonisolated static func roundSpeed(forRound round: Int) -> Float {
        min(maximumRoundSpeed, 1 + roundSpeedStep * Float(max(1, round) - 1))
    }
    /// Called at each new round, with its number, so the run shakes, says get
    /// ready and steps its pace up with the music.
    var onRoundChanged: ((Int) -> Void)?
    /// Songs sent off the songs page that this device has not played yet. Each
    /// one plays at the next run, ahead of the shuffle, so a song that was just
    /// sent is heard rather than waiting for the shuffle to reach it.
    private var unheardUploads: Set<String> = []
    /// Which track each run has played, so every track plays once before any
    /// plays again. Kept on the device between launches.
    private var rotation = GameAudio.storedRotation()
    /// Called once the bundled audio is decoded: a run waits for the music and
    /// starts with it, so it never plays to silence.
    var onLoaded: (() -> Void)?
    /// True once the bundled audio is ready to play.
    var isLoaded: Bool { !arrangements.isEmpty }

    /// Tempo of the selected music, or the fallback loop before the first run
    /// starts. The round's speed is in it, so the run's tiles speed up with it.
    var beatsPerMinute: Double {
        (arrangement ?? .bundled(.layeredLoop)).beatsPerMinute * Double(roundSpeed)
    }
    /// The bundled arrangement the current run plays, once the audio is loaded.
    /// A song sent off the songs page has no entry in the build, so it reads nil.
    var selectedArrangement: MusicArrangement? { arrangement?.arrangement }
    /// The track the current run plays: a bundled arrangement or a sent song.
    var selectedSoundtrack: Soundtrack? { arrangement }
    /// How long the part this round plays lasts, in the song's own seconds. A
    /// chart is shaped to it, so its last note is never after the music has run
    /// out. Nil while no part is scheduled.
    var roundPartSeconds: Double? {
        guard let arrangement, let buffers = arrangements[arrangement],
              let clock = Self.clockStem(parts: buffers),
              let parts = buffers[clock], !parts.isEmpty else { return nil }
        let part = parts[runPart % parts.count]
        guard part.format.sampleRate > 0 else { return nil }
        return Double(part.frameLength) / part.format.sampleRate
    }

    /// The music's own clock: seconds into the part the round plays, read from
    /// the player that clocks the round. A chart's notes are placed by it, so a
    /// tile is caught on its note whatever the frame rate does, and a faster run
    /// spreads its tiles rather than hitting them sooner. Nil while the music is
    /// not playing, and while a paused run is holding it.
    func musicTime() -> Double? {
        guard isMusicPlaying, !isMusicPaused, let arrangement,
              let buffers = arrangements[arrangement],
              let clock = Self.clockStem(parts: buffers),
              let player = stemPlayers[clock],
              let nodeTime = player.lastRenderTime,
              nodeTime.isSampleTimeValid,
              let playerTime = player.playerTime(forNodeTime: nodeTime),
              playerTime.sampleRate > 0 else { return nil }
        return Double(playerTime.sampleTime) / playerTime.sampleRate
    }
    /// Every track a run can play right now, newest sent songs included. The
    /// music recommendation chooses only from these, so a song sent off the
    /// songs page is recommended like one from the build.
    var catalogue: [Soundtrack] { playableSoundtracks() }
    /// The track the recommender would like next, set before a run starts.
    /// Only used when it is loaded and was not the one just played.
    var preferredArrangement: Soundtrack?
    /// Set before a first-course run: that run plays the intro song.
    var introSongForNextRun = false
    /// The intro song also opens the first run after launch, so a player
    /// who finished the course still meets it first.
    private var introSongPlayedThisLaunch = false
    /// Semitones that move the Perfect catch tune into the loaded music's key.
    var catchToneSemitones: Int { (arrangement ?? .bundled(.layeredLoop)).catchToneSemitones }
    /// The tempo the beatmap is written at: the music is played at it, so a pad
    /// lands on the beat the course asks for rather than the one the track
    /// happens to have. Nil plays the track at its own tempo.
    var beatmapBeatsPerMinute: Double?
    private var stemPlayers: [Stem: AVAudioPlayerNode] = [:]
    private var effectBuffers: [Effect: AVAudioPCMBuffer] = [:]
    private var effectPlayers: [AVAudioPlayerNode] = []
    private var nextEffectPlayer = 0
    private var tonePlayers: [AVAudioPlayerNode] = []
    private var nextTonePlayer = 0
    private var toneCache: [Int: AVAudioPCMBuffer] = [:]
    private let monoFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!

    private var targetMix = GameRules.musicMix(forTilesCaught: 0)
    private var stemLevels: [Stem: Float] = [:]
    private var cutoff = GameRules.closedMelodyCutoff
    private var musicFadeOutRemaining: Double?
    private(set) var isMusicPlaying = false
    /// iOS taking the audio away (the app went to the background, a call came
    /// in) and giving it back, which stops the engine under the music.
    private var interruptionObserver: NSObjectProtocol?
    /// The speaker, headphones or the call's own audio taking the sound: the
    /// session is put back to the mixable one when that happens, so going into
    /// a call or plugging in a headset never leaves the run silent.
    private var routeObserver: NSObjectProtocol?
    /// True once this run put the session's own category on it. A catch sound
    /// is played many times a second, and the category is not set on each one.
    private var sessionIsAwake = false

    private static let musicVolume: Float = 0.8
    /// Effects sit about 7 dB under the music so fast streaks don't bury it.
    private static let effectsGain: Float = 0.63
    private static let layerFadeSeconds: Float = 0.9
    private static let deathFadeSeconds: Double = 0.22

    init(songParts: Int = 3, maximumUploadedSongs: Int = RemoteMusicLibrary.maximumUploads) {
        self.songParts = max(1, songParts)
        self.maximumUploadedSongs = max(1, maximumUploadedSongs)
        // The music mixes with everything else, a FaceTime call included: the
        // call never cuts the game and the game never cuts the call.
        configureSession()

        // An interruption stops the engine under the music. Without this the
        // next run after the app came back played to silence.
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            Task { @MainActor in self?.handleInterruption(note) }
        }

        // A call coming in or out of the speaker changes the route rather than
        // interrupting a mixable session, and the engine stops under it: the
        // category is put back and the music carries on from there.
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.handleRouteChange() }
        }

        engine.attach(musicMixer)
        engine.attach(tempo)
        engine.attach(melodyFilter)
        engine.attach(filteredMixer)
        engine.connect(musicMixer, to: tempo, format: stereoFormat)
        engine.connect(tempo, to: engine.mainMixerNode, format: stereoFormat)
        musicMixer.outputVolume = Self.musicVolume

        let band = melodyFilter.bands[0]
        band.filterType = .lowPass
        band.frequency = GameRules.closedMelodyCutoff
        band.bandwidth = 0.6
        band.bypass = false
        engine.connect(filteredMixer, to: melodyFilter, format: stereoFormat)
        engine.connect(melodyFilter, to: musicMixer, format: stereoFormat)

        for stem in Stem.allCases {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            if stem.isFiltered {
                engine.connect(player, to: filteredMixer, format: stereoFormat)
            } else {
                engine.connect(player, to: musicMixer, format: stereoFormat)
            }
            stemPlayers[stem] = player
            stemLevels[stem] = 0
        }

        for _ in 0..<6 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: monoFormat)
            effectPlayers.append(player)
        }
        for _ in 0..<3 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: monoFormat)
            tonePlayers.append(player)
        }

        // Every track the app does not carry is fetched once, off the frame
        // path, and kept on the device; a track already saved is not fetched
        // again, so the weight of the music is on the server, not the install.
        for name in MusicArrangement.allCases.flatMap(\.resourceNames) {
            RemoteMusicLibrary.shared.downloadIfNeeded(name)
        }

        let stereo = stereoFormat
        let mono = monoFormat
        let parts = songParts
        let uploads = maximumUploadedSongs
        DispatchQueue.global(qos: .userInitiated).async {
            // Everything the device already holds is decoded here, before a run
            // starts: the build's own songs and the newest songs sent off the
            // songs page, so a run never waits for a track to decode.
            let loaded = Self.loadAudio(
                stereo: stereo,
                mono: mono,
                songParts: parts,
                uploads: uploads
            )
            Task { @MainActor [weak self] in
                self?.arrangements = loaded.arrangements
                self?.effectBuffers = loaded.effects
                self?.unheardUploads = Set(
                    loaded.arrangements.keys.filter { $0.isUploaded }.map(\.identifier)
                )
                // No track is chosen here: opening the app is not a run, and a
                // pick made on the start screen would count a song the player
                // never heard and step the shuffle on without one.
                self?.startSelectedMusicIfReady()
                self?.onLoaded?()
                // A song sent while the app was closed is picked up here, off
                // the frame path, and joins the next run's shuffle.
                self?.pickUpSongsSentSinceTheBuild()
            }
        }
    }

    // MARK: Music

    /// Chooses the soundtrack for a new run. If loading is still in progress,
    /// the choice is made as soon as the bundled audio is ready.
    func selectTrackForNewRun() {
        needsNewArrangement = true
        arrangement = nil
        round = 1
        selectPendingArrangement()
    }

    /// Starts the selected track from its loop beginning with the layers for `mix`.
    func startMusic(mix: MusicMix) {
        targetMix = mix
        wantsMusicToPlay = true
        if arrangement == nil && !needsNewArrangement {
            needsNewArrangement = true
        }
        selectPendingArrangement()
        startSelectedMusicIfReady()
    }

    private func selectPendingArrangement() {
        guard needsNewArrangement, !arrangements.isEmpty else { return }
        let available = playableSoundtracks()
        // A song sent off the songs page plays at the next run, so a song that
        // was just added is heard instead of waiting for the shuffle to reach
        // it. A song already played joins the shuffle like any other.
        if (introSongForNextRun || !introSongPlayedThisLaunch),
           let intro = available.first(where: { $0.arrangement == .bounceWithMe }) {
            arrangement = intro
            introSongPlayedThisLaunch = true
            introSongForNextRun = false
        } else if let sent = available.first(where: { $0.isUploaded && unheardUploads.contains($0.identifier) }),
           sent != lastPlayedArrangement {
            arrangement = sent
        } else {
            // Coverage first: every track plays once before any plays again, and
            // the recommendation only orders the tracks that have played least.
            let byIdentifier = Dictionary(
                available.map { ($0.identifier, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            var generator = SystemRandomNumberGenerator()
            arrangement = rotation.choose(
                from: available.map(\.identifier),
                preferring: preferredArrangement?.identifier,
                using: &generator
            ).flatMap { byIdentifier[$0] }
        }
        lastPlayedArrangement = arrangement
        // The last song the app played is kept on the device as well, so even a
        // session closed before the rotation was written opens on another one.
        if let arrangement {
            UserDefaults.standard.set(arrangement.identifier, forKey: Self.lastPlayedKey)
        }
        // The run plays one part of its song from its first round to its last:
        // another run picks another part, so the parts vary between runs and
        // never inside one. A song never plays the same part twice in a row.
        if let arrangement, let parts = arrangements[arrangement],
           let count = parts.values.map(\.count).min(), count > 1 {
            var part = Int.random(in: 0..<count)
            if part == lastPart(of: arrangement) {
                part = (part + Int.random(in: 1..<count)) % count
            }
            runPart = part
            rememberPart(part, of: arrangement)
        } else {
            runPart = 0
        }
        if let arrangement {
            rotation.notePlayed(arrangement.identifier)
            saveRotation()
        }
        // A song the shuffle reaches is heard from now on, and one it skipped
        // this run plays at the next run instead.
        if let arrangement, arrangement.isUploaded {
            unheardUploads.remove(arrangement.identifier)
        }
        needsNewArrangement = false
    }

    /// Every track that can play now: the build's complete songs (or the
    /// layered loop when none of them is on the device), then the songs sent
    /// off the songs page since the build was made.
    private func playableSoundtracks() -> [Soundtrack] {
        let bundled = MusicArrangement.allCases.filter { arrangements[.bundled($0)] != nil }
        let songs = bundled.filter(\.isStandaloneSong)
        let sent = arrangements.keys.filter { $0.isUploaded }.sorted { $0.identifier < $1.identifier }
        return (songs.isEmpty ? bundled : songs).map(Soundtrack.bundled) + sent
    }

    /// Asks the music bucket for the songs that were sent off the songs page
    /// since this build was made, and decodes the ones that are not in the game
    /// yet, off the frame path. A run never waits on it: a song that lands
    /// while the game is open plays at the run after it arrived, and one sent
    /// while the app was closed is already decoded before the first run.
    private func pickUpSongsSentSinceTheBuild() {
        Task { [weak self] in
            let names = await RemoteMusicLibrary.shared.refreshUploads()
            guard let self else { return }
            let kept = self.arrangements.keys.filter { $0.isUploaded }.count
            let room = max(0, self.maximumUploadedSongs - kept)
            let missing = names.filter { self.arrangements[.uploaded($0)] == nil }.prefix(room)
            guard !missing.isEmpty else { return }
            let newNames = Array(missing)
            let stereo = self.stereoFormat
            DispatchQueue.global(qos: .userInitiated).async {
                var found: [Soundtrack: [Stem: [AVAudioPCMBuffer]]] = [:]
                for name in newNames {
                    guard let buffer = Self.loadBuffer(
                        named: name,
                        format: stereo,
                        exactFrames: nil
                    ) else { continue }
                    let sections = LoopPlanner.sectionSeams(of: buffer, count: self.songParts)
                        .compactMap { LoopPlanner.section(of: buffer, seam: $0) }
                    guard !sections.isEmpty else { continue }
                    found[.uploaded(name)] = [.song: sections]
                }
                guard !found.isEmpty else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.unheardUploads.formUnion(found.keys.map(\.identifier))
                    self.arrangements.merge(found) { _, new in new }
                    // The next run picks from what just arrived.
                    self.needsNewArrangement = true
                }
            }
        }
    }

    private func startSelectedMusicIfReady() {
        guard wantsMusicToPlay,
              let arrangement,
              let buffers = arrangements[arrangement],
              !buffers.isEmpty,
              startEngine() else { return }

        for player in stemPlayers.values {
            player.stop()
        }

        cutoff = melodyCutoff(for: targetMix, in: arrangement)
        melodyFilter.bands[0].frequency = cutoff
        round = 1
        tempo.rate = tempoRate(for: targetMix, in: arrangement)
        musicMixer.outputVolume = Self.musicVolume
        musicFadeOutRemaining = nil
        isMusicPaused = false

        // All layers start on the same sample so they stay locked together.
        let startTime = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.06))
        let clock = Self.clockStem(parts: buffers)
        let layered = arrangement.arrangement == .layeredLoop
        for stem in Stem.allCases {
            guard let player = stemPlayers[stem], let parts = buffers[stem],
                  !parts.isEmpty else { continue }
            let part = parts[runPart % parts.count]
            let level = Self.level(of: stem, in: targetMix)
            stemLevels[stem] = level
            player.volume = level
            // A part is already one seamless loop, its end mixed into its
            // start. The run's part plays every round of the run: a new round
            // is the same part of the song one step faster, not another part.
            if layered {
                player.scheduleBuffer(part, at: nil, options: .loops)
            } else if stem == clock {
                player.scheduleBuffer(part, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    Task { @MainActor in self?.roundFinished() }
                }
            } else {
                player.scheduleBuffer(part, at: nil, options: [])
            }
            player.play(at: startTime)
        }
        isMusicPlaying = true
        if !layered {
            queuePart(of: buffers, clocked: false)
        }
    }

    /// Queues the run's part of every stem behind what is already playing, so
    /// the hand-over at the end of a round needs nothing scheduled for it.
    /// The clock stem's part carries the hand-over after it when `clocked`.
    private func queuePart(of buffers: [Stem: [AVAudioPCMBuffer]], clocked: Bool) {
        let clock = Self.clockStem(parts: buffers)
        for stem in Stem.allCases {
            guard let player = stemPlayers[stem], let parts = buffers[stem],
                  !parts.isEmpty else { continue }
            let part = parts[runPart % parts.count]
            if clocked, stem == clock {
                player.scheduleBuffer(part, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    Task { @MainActor in self?.roundFinished() }
                }
            } else {
                player.scheduleBuffer(part, at: nil, options: [])
            }
        }
    }

    /// The run's part has finished and the same part has started again: the run
    /// is told so it holds for its breather, and the pace steps up with the
    /// music. The part after this one is queued behind it for the next round.
    private func roundFinished() {
        guard wantsMusicToPlay, isMusicPlaying, let arrangement,
              let buffers = arrangements[arrangement] else { return }
        round += 1
        onRoundChanged?(round)
        queuePart(of: buffers, clocked: true)
    }

    /// The stem whose parts clock the rounds: the instrumental when the song
    /// has one, so its vocals ride along, otherwise the full mix.
    nonisolated private static func clockStem(parts: [Stem: [AVAudioPCMBuffer]]) -> Stem? {
        let order: [Stem] = [.songInstrumental, .song, .afrobeat]
        return order.first { parts[$0] != nil } ?? parts.keys.first
    }

    /// Sets the layers the music should move towards; `update` fades them.
    func setMusicMix(_ mix: MusicMix) {
        guard isMusicPlaying, musicFadeOutRemaining == nil else { return }
        targetMix = mix
    }

    /// Ends the music. `dramatic` slams the filter shut and fades out fast for a loss.
    func stopMusic(dramatic: Bool) {
        wantsMusicToPlay = false
        guard isMusicPlaying else { return }
        if dramatic {
            musicFadeOutRemaining = Self.deathFadeSeconds
        } else {
            finishStoppingMusic()
        }
    }

    /// Called every frame: moves layer volumes, the melody filter and the tempo towards their targets.
    func update(delta: Double) {
        guard isMusicPlaying, delta > 0 else { return }

        if let remaining = musicFadeOutRemaining {
            let left = remaining - delta
            if left <= 0 {
                finishStoppingMusic()
            } else {
                musicFadeOutRemaining = left
                let fraction = Float(left / Self.deathFadeSeconds)
                musicMixer.outputVolume = Self.musicVolume * fraction * fraction
                melodyFilter.bands[0].frequency = max(120, cutoff * fraction * fraction)
            }
            return
        }

        let step = Float(delta) / Self.layerFadeSeconds
        for stem in Stem.allCases {
            let current = stemLevels[stem] ?? 0
            let target = Self.level(of: stem, in: targetMix)
            let next = current < target ? min(target, current + step) : max(target, current - step)
            if next != current {
                stemLevels[stem] = next
                stemPlayers[stem]?.volume = next
            }
        }

        // Open the filter smoothly (exponential glide, about 1 s).
        let glide = Float(1 - exp(-delta / 0.35))
        let targetCutoff = arrangement.map { melodyCutoff(for: targetMix, in: $0) } ?? targetMix.melodyCutoff
        cutoff = exp(log(cutoff) + (log(targetCutoff) - log(cutoff)) * glide)
        melodyFilter.bands[0].frequency = min(GameRules.openMelodyCutoff, cutoff)
        if let arrangement {
            tempo.rate += (tempoRate(for: targetMix, in: arrangement) - tempo.rate) * glide
        }
    }

    private func tempoRate(for mix: MusicMix, in arrangement: Soundtrack) -> Float {
        let song = arrangement.arrangement != .layeredLoop
            ? 1 + (mix.tempoRate - 1) * Self.songTempoShare
            : mix.tempoRate
        // The round's speed is the music's own, so the run speeds up with it.
        return song * roundSpeed * beatmapScale(in: arrangement)
    }

    /// The music is played at the tempo the beatmap is written at, so a pad lands
    /// on the beat of the track the player hears rather than on a beat the track
    /// happens to have.
    private func beatmapScale(in arrangement: Soundtrack) -> Float {
        guard let beatmapBeatsPerMinute, arrangement.beatsPerMinute > 0 else { return 1 }
        let scale = beatmapBeatsPerMinute / arrangement.beatsPerMinute
        return Float(min(1.6, max(0.6, scale)))
    }

    /// The filter the music sits behind for this mix. A song is a finished mix,
    /// not layers to build, so it plays open from its first moment instead of
    /// starting muffled; only the layered loop keeps a closed filter that clears
    /// as the run goes on.
    private func melodyCutoff(for mix: MusicMix, in arrangement: Soundtrack) -> Float {
        arrangement.isStandaloneSong ? GameRules.openMelodyCutoff : mix.melodyCutoff
    }

    private func finishStoppingMusic() {
        for player in stemPlayers.values {
            player.stop()
        }
        musicFadeOutRemaining = nil
        isMusicPlaying = false
        isMusicPaused = false
        musicMixer.outputVolume = Self.musicVolume
        round = 1
    }

    // MARK: Coming back to the app

    /// Starts the run's music again after iOS stopped the engine: the app was
    /// away, or a call or another app had the audio. The run keeps its track
    /// and picks it up where it left off. Safe to call whenever the app
    /// returns: it does nothing while the music is playing.
    func resumeMusicIfNeeded() {
        guard wantsMusicToPlay else { return }
        // A paused run keeps its music held: a route change, a call ending or
        // the app coming back must not start the song over a stopped field.
        guard !isMusicPaused else { return }
        // The session is woken first: iOS deactivates it while the app is away,
        // and the engine then reports running while the run plays to silence —
        // which only a restart of the app brought back.
        configureSession()
        guard engine.isRunning, isMusicPlaying,
              stemPlayers.values.contains(where: \.isPlaying) else {
            if let arrangement, let buffers = arrangements[arrangement], !buffers.isEmpty {
                // The players were stopped under a run that still believes it is
                // playing: the run's part starts again rather than silence.
                isMusicPlaying = false
            }
            startSelectedMusicIfReady()
            return
        }
    }

    /// True while a paused run has the music held: nothing starts it again
    /// until the run says so, whatever the audio session does in the meantime.
    private(set) var isMusicPaused = false

    /// Holds the music where it is for a paused run: the players pause on the
    /// sample they are on, so the music picks up where it stopped rather than
    /// starting the round's part again. The music bus is silenced too, so a
    /// player that is scheduled behind the pause cannot be heard either.
    func pauseMusic() {
        guard wantsMusicToPlay else { return }
        isMusicPaused = true
        musicMixer.outputVolume = 0
        for player in stemPlayers.values {
            player.pause()
        }
    }

    /// Carries the music on from the sample it was paused on, so a pause never
    /// cuts the round's part short.
    func resumePausedMusic() {
        guard isMusicPaused else {
            resumeMusicIfNeeded()
            return
        }
        isMusicPaused = false
        musicMixer.outputVolume = Self.musicVolume
        guard wantsMusicToPlay, isMusicPlaying, engine.isRunning else {
            resumeMusicIfNeeded()
            return
        }
        for player in stemPlayers.values {
            player.play()
        }
    }

    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            // The engine stops under the music and stays stopped until asked,
            // and the session iOS took is set up again on the way back.
            sessionIsAwake = false
            for player in stemPlayers.values {
                player.stop()
            }
            isMusicPlaying = false
            // A call that takes the audio away from a session that was mixing
            // with it still ends its own: the music is asked for again a
            // moment later, so a run on a FaceTime call keeps its soundtrack
            // and the music going in the call is never cut by the game.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.2))
                self?.resumeMusicIfNeeded()
            }
        case .ended:
            let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                .map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
            if options.contains(.shouldResume) {
                resumeMusicIfNeeded()
            }
        @unknown default:
            break
        }
    }

    // MARK: Rotation storage

    private static let rotationKey = "sigil-catch-song-rotation-v1"
    /// The track the last run played, kept on the device so the first run after
    /// the app opens never starts on the song the session ended on.
    private static let lastPlayedKey = "sigil-catch-last-track-v1"
    /// The part of the song each track played last, so a song never plays the
    /// same stretch of itself twice in a row.
    private static let partsKey = "sigil-catch-song-parts-v1"

    /// The rotation the device kept from earlier runs, or a fresh one. The song
    /// the last session ended on is put back at the front of what was heard
    /// recently, so a launch opens on another one even if that session ended
    /// before the rotation was written.
    private static func storedRotation() -> SongRotation {
        var rotation = SongRotation()
        if let data = UserDefaults.standard.data(forKey: rotationKey),
           let saved = try? JSONDecoder().decode(SongRotation.self, from: data) {
            rotation = saved
        }
        if let last = UserDefaults.standard.string(forKey: lastPlayedKey) {
            rotation.noteHeard(last)
        }
        return rotation
    }

    private func saveRotation() {
        guard let data = try? JSONEncoder().encode(rotation) else { return }
        UserDefaults.standard.set(data, forKey: Self.rotationKey)
    }

    /// The part of the song each track played last, kept across launches.
    private static func storedParts() -> [String: Int] {
        UserDefaults.standard.dictionary(forKey: partsKey) as? [String: Int] ?? [:]
    }

    /// The part `arrangement` played the last time it was heard, if it has been.
    private func lastPart(of arrangement: Soundtrack) -> Int? {
        Self.storedParts()[arrangement.identifier]
    }

    private func rememberPart(_ part: Int, of arrangement: Soundtrack) {
        var parts = Self.storedParts()
        parts[arrangement.identifier] = part
        UserDefaults.standard.set(parts, forKey: Self.partsKey)
    }

    private static func level(of stem: Stem, in mix: MusicMix) -> Float {
        switch stem {
        case .melody: mix.melody
        case .drums: mix.drums
        case .bass: mix.bass
        case .bounceWithMe, .song, .songInstrumental, .afrobeat, .uploadedTrack, .uploadedTrackTwo, .uploadedTrackThree, .uploadedTrackFour, .uploadedTrackFive, .uploadedTrackSix: 1
        case .songVocals: mix.vocals
        }
    }

    // MARK: Effects

    /// Plays an effect. `vary` nudges the level slightly each time so fast
    /// repeats don't sound like a machine gun.
    func play(_ effect: Effect, volume: Float = 1, vary: Bool = false) {
        guard let buffer = effectBuffers[effect], startEngine() else { return }
        let player = effectPlayers[nextEffectPlayer]
        nextEffectPlayer = (nextEffectPlayer + 1) % effectPlayers.count
        player.stop()
        player.volume = volume * Self.effectsGain * (vary ? Float.random(in: 0.84...1) : 1)
        player.scheduleBuffer(buffer, at: nil, options: [])
        player.play()
    }

    /// A soft bell-like pluck at `frequency`, used for the rising catch tune.
    func playTone(frequency: Double, volume: Float = 1) {
        guard startEngine() else { return }
        let key = Int(frequency.rounded())
        let buffer: AVAudioPCMBuffer
        if let cached = toneCache[key] {
            buffer = cached
        } else if let made = Self.makePluck(frequency: frequency, format: monoFormat) {
            toneCache[key] = made
            buffer = made
        } else {
            return
        }
        let player = tonePlayers[nextTonePlayer]
        nextTonePlayer = (nextTonePlayer + 1) % tonePlayers.count
        player.stop()
        player.volume = volume * Self.effectsGain
        player.scheduleBuffer(buffer, at: nil, options: [])
        player.play()
    }

    /// Starts the engine, waking the session first: iOS deactivates the session
    /// while the app is away, and the engine refuses to start on a session that
    /// is not active — the run then played its whole way in silence.
    private func startEngine() -> Bool {
        // The session is woken first, and only when it is asleep: a catch
        // sound is played many times a second, and setting the session up on
        // each one would put a cost on the frame path the run cannot take.
        wakeSessionIfNeeded()
        if engine.isRunning { return true }
        for player in stemPlayers.values {
            player.stop()
        }
        isMusicPlaying = false
        do {
            try engine.start()
            return true
        } catch {
            return false
        }
    }

    /// The game's own session: it mixes with everything else, so the music
    /// plays under a FaceTime call and the call keeps its own audio, and it is
    /// woken as it is set up.
    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)
        sessionIsAwake = true
    }

    /// Wakes a session iOS has deactivated, without setting the category again
    /// while it is awake.
    private func wakeSessionIfNeeded() {
        guard !sessionIsAwake else { return }
        configureSession()
    }

    /// The route changed: a FaceTime call started or ended, or headphones went
    /// in or out. The session is put back to the game's own mixable one and the
    /// music carries on, so a call starting mid-run never silences the game for
    /// the rest of the run and a headset is never met with a silent field.
    private func handleRouteChange() {
        configureSession()
        guard wantsMusicToPlay else { return }
        Task { [weak self] in
            // The route settles a moment after the notification, and the
            // engine stops under it, so the music is asked for once it has.
            try? await Task.sleep(for: .milliseconds(400))
            self?.resumeMusicIfNeeded()
        }
    }

    // MARK: Loading and synthesis

    private struct LoadedAudio {
        /// Each track's parts: one part per round, each one a seamless loop.
        var arrangements: [Soundtrack: [Stem: [AVAudioPCMBuffer]]] = [:]
        var effects: [Effect: AVAudioPCMBuffer] = [:]
    }

    nonisolated private static func loadAudio(
        stereo: AVAudioFormat,
        mono: AVAudioFormat,
        songParts: Int,
        uploads: Int
    ) -> LoadedAudio {
        var loaded = LoadedAudio()
        let availableNames = Set(MusicArrangement.allCases.flatMap(\.resourceNames).filter { name in
            audioExtensions.contains { Bundle.main.url(forResource: name, withExtension: $0) != nil }
                || Bundle.main.url(forResource: name, withExtension: "b64") != nil
                // A track downloaded from the music service is playable too,
                // even though the app does not carry it.
                || RemoteMusicLibrary.shared.isCached(name)
        })
        // A song is one complete piece, and its decoded length is its own, not a
        // fixed cap: the whole file is read, then cut into the parts a run plays
        // as rounds, each one a seamless loop of its own, so a round never
        // starts the same part of the song over again.
        for arrangement in MusicArrangement.playable(available: availableNames) where arrangement.isStandaloneSong {
            let stems = arrangement.resourceNames.compactMap(Stem.init(resourceName:))
            var full: [Stem: AVAudioPCMBuffer] = [:]
            for stem in stems {
                if let buffer = loadBuffer(named: stem.resourceName, format: stereo, exactFrames: nil) {
                    full[stem] = buffer
                }
            }
            guard full.count == stems.count, let clock = full[stems[0]] else { continue }
            // The intro song is hand-charted end to end: it plays whole as
            // one part, never cut into loop sections that would break sync.
            if arrangement == .bounceWithMe {
                loaded.arrangements[.bundled(arrangement)] = full.mapValues { [$0] }
                continue
            }
            let seams = LoopPlanner.sectionSeams(
                of: clock,
                beatsPerMinute: arrangement.beatsPerMinute,
                count: songParts
            )
            var parts: [Stem: [AVAudioPCMBuffer]] = [:]
            for stem in stems {
                guard let buffer = full[stem] else { continue }
                let sections = seams.compactMap { LoopPlanner.section(of: buffer, seam: $0) }
                guard !sections.isEmpty else { break }
                parts[stem] = sections
            }
            // Every stem of a round is cut to the same parts, so the vocals
            // ride the instrumental's rounds instead of drifting off them.
            guard let count = parts.values.map(\.count).min(), count > 0,
                  parts.count == stems.count else { continue }
            loaded.arrangements[.bundled(arrangement)] = parts.mapValues { Array($0.prefix(count)) }
        }
        // The layered loop is short by design and already exact: it repeats as
        // the 30-second piece it was built as, with no rounds of its own.
        let loopStems = MusicArrangement.layeredLoop.resourceNames.compactMap(Stem.init(resourceName:))
        var loopBuffers: [Stem: [AVAudioPCMBuffer]] = [:]
        let loopFrames = AVAudioFrameCount(stereo.sampleRate * loopSeconds)
        for stem in loopStems {
            if let buffer = loadBuffer(named: stem.resourceName, format: stereo, exactFrames: loopFrames) {
                loopBuffers[stem] = [buffer]
            }
        }
        if loopBuffers.count == loopStems.count, !loopStems.isEmpty {
            loaded.arrangements[.bundled(.layeredLoop)] = loopBuffers
        }
        // A song sent off the songs page keeps the name its sender gave it, so
        // it is read here rather than from the build: the newest few on the
        // device are decoded whole and cut into parts like the songs in the build.
        for name in RemoteMusicLibrary.shared.uploadedSongNames().prefix(uploads) {
            guard let buffer = loadBuffer(named: name, format: stereo, exactFrames: nil) else { continue }
            let sections = LoopPlanner.sectionSeams(of: buffer, count: songParts)
                .compactMap { LoopPlanner.section(of: buffer, seam: $0) }
            guard !sections.isEmpty else { continue }
            loaded.arrangements[.uploaded(name)] = [.song: sections]
        }
        for effect in Effect.allCases {
            if let buffer = loadBuffer(named: effect.resourceName, format: mono, exactFrames: nil) {
                loaded.effects[effect] = buffer
            }
        }
        return loaded
    }

    /// Reads a bundled .m4a into memory in `format`. With `exactFrames`, the
    /// result is trimmed to exactly that length so the loop is seamless.
    nonisolated private static func loadBuffer(named name: String, format: AVAudioFormat, exactFrames: AVAudioFrameCount?) -> AVAudioPCMBuffer? {
        guard let url = audioExtensions.lazy.compactMap({ Bundle.main.url(forResource: name, withExtension: $0) }).first
            ?? Self.decodedBase64AudioURL(named: name)
            ?? RemoteMusicLibrary.shared.cachedURL(for: name),
              let file = try? AVAudioFile(forReading: url),
              file.length > 0 else { return nil }

        let sourceFormat = file.processingFormat
        let capacity = AVAudioFrameCount(file.length)
        guard let source = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: capacity),
              (try? file.read(into: source)) != nil else { return nil }

        var result = source
        if sourceFormat.sampleRate != format.sampleRate || sourceFormat.channelCount != format.channelCount {
            guard let converted = convert(source, to: format) else { return nil }
            result = converted
        }

        guard let exactFrames else { return result }
        return trimmed(result, to: exactFrames)
    }

    /// A bundled song shipped as base64 text (the push route for this build
    /// could not carry binary audio): decoded once to a cache file, then
    /// read like any other audio file. Replace with the plain .m4a when a
    /// binary push is available; the loader prefers the real file.
    nonisolated private static func decodedBase64AudioURL(named name: String) -> URL? {
        guard let textURL = Bundle.main.url(forResource: name, withExtension: "b64"),
              let text = try? String(contentsOf: textURL, encoding: .utf8),
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters)
        else { return nil }
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        guard let cache else { return nil }
        let url = cache.appendingPathComponent(name + ".m4a")
        if (try? Data(contentsOf: url)) != data {
            try? data.write(to: url, options: .atomic)
        }
        return url
    }

    nonisolated private static func convert(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let converter = AVAudioConverter(from: buffer.format, to: format) else { return nil }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1_024
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if supplied {
                status.pointee = .endOfStream
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil ? output : nil
    }

    nonisolated private static func trimmed(_ buffer: AVAudioPCMBuffer, to frames: AVAudioFrameCount) -> AVAudioPCMBuffer {
        guard buffer.frameLength > frames,
              let output = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: frames),
              let source = buffer.floatChannelData,
              let destination = output.floatChannelData else { return buffer }
        output.frameLength = frames
        for channel in 0..<Int(buffer.format.channelCount) {
            destination[channel].update(from: source[channel], count: Int(frames))
        }
        return output
    }

    nonisolated private static func makePluck(frequency: Double, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let duration = 0.24
        let frames = AVAudioFrameCount(format.sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let sampleRate = format.sampleRate
        for index in 0..<Int(frames) {
            let time = Double(index) / sampleRate
            let attack = min(1, time / 0.008)
            let decay = exp(-time / 0.07)
            let release = min(1, (duration - time) / 0.03)
            let phase = 2 * Double.pi * frequency * time
            let tone = sin(phase) + 0.45 * sin(2 * phase) * exp(-time / 0.06) + 0.08 * sin(3 * phase) * exp(-time / 0.03)
            samples[index] = Float(tone * attack * decay * max(0, release) * 0.17)
        }
        return buffer
    }
}
