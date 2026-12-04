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
        var isFiltered: Bool { self != .drums && self != .bass && self != .songVocals && self != .afrobeat }

        init?(resourceName: String) {
            guard resourceName.hasPrefix("music_") else { return nil }
            self.init(rawValue: String(resourceName.dropFirst("music_".count)))
        }
    }

    /// The original layered loop is exactly this long (16 bars at 128 BPM).
    nonisolated static let loopSeconds: Double = 30
    nonisolated static let audioExtensions = ["m4a", "mp3", "wav"]
    nonisolated static let maximumSongSeconds: Double = 120
    /// The continuous Afrobeat excerpt starts at 0:34 and runs to the source end.
    nonisolated static let maximumAfrobeatSeconds: Double = 180
    /// Long owner-supplied recordings are about 140-198 s; keep them whole on loop.
    nonisolated static let maximumExtendedSongSeconds: Double = 200
    /// A finished song stretches less than the instrumental loop: vocals warble
    /// when sped up much.
    private static let songTempoShare: Float = 0.5

    private let engine = AVAudioEngine()
    private let musicMixer = AVAudioMixerNode()
    private let tempo = AVAudioUnitTimePitch()
    private let melodyFilter = AVAudioUnitEQ(numberOfBands: 1)
    private let filteredMixer = AVAudioMixerNode()
    private var arrangements: [MusicArrangement: [Stem: AVAudioPCMBuffer]] = [:]
    private var arrangement: MusicArrangement?
    private var lastPlayedArrangement: MusicArrangement?
    private var needsNewArrangement = false
    private var wantsMusicToPlay = false
    /// Called once the bundled audio is decoded: a run waits for the music and
    /// starts with it, so it never plays to silence.
    var onLoaded: (() -> Void)?
    /// True once the bundled audio is ready to play.
    var isLoaded: Bool { !arrangements.isEmpty }

    /// Tempo of the selected music, or the fallback loop before the first run starts.
    var beatsPerMinute: Double { (arrangement ?? .layeredLoop).beatsPerMinute }
    /// The arrangement chosen for the current run, once the bundled audio is loaded.
    var selectedArrangement: MusicArrangement? { arrangement }
    /// The arrangement the recommender would like next, set before a run starts.
    /// Only used when it is loaded and was not the one just played.
    var preferredArrangement: MusicArrangement?
    /// Semitones that move the Perfect catch tune into the loaded music's key.
    var catchToneSemitones: Int { (arrangement ?? .layeredLoop).catchToneSemitones }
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

    private static let musicVolume: Float = 0.8
    /// Effects sit about 7 dB under the music so fast streaks don't bury it.
    private static let effectsGain: Float = 0.63
    private static let layerFadeSeconds: Float = 0.9
    private static let deathFadeSeconds: Double = 0.22

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])

        // An interruption stops the engine under the music. Without this the
        // next run after the app came back played to silence.
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            Task { @MainActor in self?.handleInterruption(note) }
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
        DispatchQueue.global(qos: .userInitiated).async {
            let loaded = Self.loadAudio(stereo: stereo, mono: mono)
            Task { @MainActor [weak self] in
                self?.arrangements = loaded.arrangements
                self?.effectBuffers = loaded.effects
                self?.selectPendingArrangement()
                self?.startSelectedMusicIfReady()
                self?.onLoaded?()
            }
        }
    }

    // MARK: Music

    /// Chooses the soundtrack for a new run. If loading is still in progress,
    /// the choice is made as soon as the bundled audio is ready.
    func selectTrackForNewRun() {
        needsNewArrangement = true
        arrangement = nil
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
        let available = MusicArrangement.allCases.filter { arrangements[$0] != nil }
        if let preferredArrangement, available.contains(preferredArrangement), preferredArrangement != lastPlayedArrangement {
            arrangement = preferredArrangement
        } else {
            arrangement = MusicArrangement.next(after: lastPlayedArrangement, among: available)
        }
        lastPlayedArrangement = arrangement
        needsNewArrangement = false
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
        tempo.rate = tempoRate(for: targetMix, in: arrangement)
        musicMixer.outputVolume = Self.musicVolume
        musicFadeOutRemaining = nil

        // All layers start on the same sample so they stay locked together.
        let startTime = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.06))
        for stem in Stem.allCases {
            guard let player = stemPlayers[stem], let buffer = buffers[stem] else { continue }
            let level = Self.level(of: stem, in: targetMix)
            stemLevels[stem] = level
            player.volume = level
            player.scheduleBuffer(buffer, at: nil, options: .loops)
            player.play(at: startTime)
        }
        isMusicPlaying = true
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

    private func tempoRate(for mix: MusicMix, in arrangement: MusicArrangement) -> Float {
        guard arrangement != .layeredLoop else { return mix.tempoRate }
        return 1 + (mix.tempoRate - 1) * Self.songTempoShare
    }

    /// The filter the music sits behind for this mix. A song is a finished mix,
    /// not layers to build, so it plays open from its first moment instead of
    /// starting muffled; only the layered loop keeps a closed filter that clears
    /// as the run goes on.
    private func melodyCutoff(for mix: MusicMix, in arrangement: MusicArrangement) -> Float {
        arrangement.isStandaloneSong ? GameRules.openMelodyCutoff : mix.melodyCutoff
    }

    private func finishStoppingMusic() {
        for player in stemPlayers.values {
            player.stop()
        }
        musicFadeOutRemaining = nil
        isMusicPlaying = false
        musicMixer.outputVolume = Self.musicVolume
    }

    // MARK: Coming back to the app

    /// Starts the run's music again after iOS stopped the engine: the app was
    /// away, or a call or another app had the audio. The run keeps its track
    /// and picks it up where it left off. Safe to call whenever the app
    /// returns: it does nothing while the music is playing.
    func resumeMusicIfNeeded() {
        guard wantsMusicToPlay else { return }
        guard !engine.isRunning || !isMusicPlaying else { return }
        isMusicPlaying = false
        startSelectedMusicIfReady()
    }

    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            // The engine stops under the music and stays stopped until asked.
            for player in stemPlayers.values {
                player.stop()
            }
            isMusicPlaying = false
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

    private static func level(of stem: Stem, in mix: MusicMix) -> Float {
        switch stem {
        case .melody: mix.melody
        case .drums: mix.drums
        case .bass: mix.bass
        case .song, .songInstrumental, .afrobeat, .uploadedTrack, .uploadedTrackTwo, .uploadedTrackThree, .uploadedTrackFour, .uploadedTrackFive, .uploadedTrackSix: 1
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
        if engine.isRunning { return true }
        try? AVAudioSession.sharedInstance().setActive(true)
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

    // MARK: Loading and synthesis

    private struct LoadedAudio {
        var arrangements: [MusicArrangement: [Stem: AVAudioPCMBuffer]] = [:]
        var effects: [Effect: AVAudioPCMBuffer] = [:]
    }

    nonisolated private static func loadAudio(stereo: AVAudioFormat, mono: AVAudioFormat) -> LoadedAudio {
        var loaded = LoadedAudio()
        let availableNames = Set(MusicArrangement.allCases.flatMap(\.resourceNames).filter { name in
            audioExtensions.contains { Bundle.main.url(forResource: name, withExtension: $0) != nil }
                // A track downloaded from the music service is playable too,
                // even though the app does not carry it.
                || RemoteMusicLibrary.shared.isCached(name)
        })
        for arrangement in MusicArrangement.playable(available: availableNames) {
            let stems = arrangement.resourceNames.compactMap(Stem.init(resourceName:))
            // Cap songs to keep decoded audio memory in check (about 21 MB per
            // minute per file); the long owner-supplied cuts get dedicated caps.
            let maximumDuration: Double
            switch arrangement {
            case .layeredLoop: maximumDuration = loopSeconds
            case .afrobeat: maximumDuration = maximumAfrobeatSeconds
            case .uploadedTrackTwo, .uploadedTrackThree, .uploadedTrackFour, .uploadedTrackFive, .uploadedTrackSix: maximumDuration = maximumExtendedSongSeconds
            default: maximumDuration = maximumSongSeconds
            }
            let exactFrames = AVAudioFrameCount(
                stereo.sampleRate * maximumDuration
            )
            var buffers: [Stem: AVAudioPCMBuffer] = [:]
            for stem in stems {
                if let buffer = loadBuffer(named: stem.resourceName, format: stereo, exactFrames: exactFrames) {
                    buffers[stem] = buffer
                }
            }
            guard buffers.count == stems.count, !stems.isEmpty else { continue }
            // Song stems are cut to the shortest so they loop together.
            if let shortest = buffers.values.map(\.frameLength).min() {
                buffers = buffers.mapValues { trimmed($0, to: shortest) }
            }
            loaded.arrangements[arrangement] = buffers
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
