import AVFoundation
import Foundation

/// All of the game's sound: the adaptive music (three looping layers that play
/// in sync and fade in as the score climbs), the per-element catch sounds, the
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

        var resourceName: String { "music_" + rawValue }
    }

    /// Every music layer is exactly this long and loops on itself (16 bars at 128 BPM).
    nonisolated static let loopSeconds: Double = 30

    private let engine = AVAudioEngine()
    private let musicMixer = AVAudioMixerNode()
    private let tempo = AVAudioUnitTimePitch()
    private let melodyFilter = AVAudioUnitEQ(numberOfBands: 1)
    private var stemPlayers: [Stem: AVAudioPlayerNode] = [:]
    private var stemBuffers: [Stem: AVAudioPCMBuffer] = [:]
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

    private static let musicVolume: Float = 0.8
    /// Effects sit about 7 dB under the music so fast streaks don't bury it.
    private static let effectsGain: Float = 0.63
    private static let layerFadeSeconds: Float = 0.9
    private static let deathFadeSeconds: Double = 0.22

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])

        engine.attach(musicMixer)
        engine.attach(tempo)
        engine.attach(melodyFilter)
        engine.connect(musicMixer, to: tempo, format: stereoFormat)
        engine.connect(tempo, to: engine.mainMixerNode, format: stereoFormat)
        musicMixer.outputVolume = Self.musicVolume

        let band = melodyFilter.bands[0]
        band.filterType = .lowPass
        band.frequency = GameRules.closedMelodyCutoff
        band.bandwidth = 0.6
        band.bypass = false
        engine.connect(melodyFilter, to: musicMixer, format: stereoFormat)

        for stem in Stem.allCases {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            if stem == .melody {
                engine.connect(player, to: melodyFilter, format: stereoFormat)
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

        let stereo = stereoFormat
        let mono = monoFormat
        DispatchQueue.global(qos: .userInitiated).async {
            let loaded = Self.loadAudio(stereo: stereo, mono: mono)
            Task { @MainActor [weak self] in
                self?.stemBuffers = loaded.stems
                self?.effectBuffers = loaded.effects
            }
        }
    }

    // MARK: Music

    /// Starts the music from the top of the loop with the layers for `mix`.
    func startMusic(mix: MusicMix) {
        guard stemBuffers.count == Stem.allCases.count, startEngine() else { return }
        for player in stemPlayers.values {
            player.stop()
        }

        targetMix = mix
        cutoff = mix.melodyCutoff
        melodyFilter.bands[0].frequency = cutoff
        tempo.rate = mix.tempoRate
        musicMixer.outputVolume = Self.musicVolume
        musicFadeOutRemaining = nil

        // All layers start on the same sample so they stay locked together.
        let startTime = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.06))
        for stem in Stem.allCases {
            guard let player = stemPlayers[stem], let buffer = stemBuffers[stem] else { continue }
            let level = Self.level(of: stem, in: mix)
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
        cutoff = exp(log(cutoff) + (log(targetMix.melodyCutoff) - log(cutoff)) * glide)
        melodyFilter.bands[0].frequency = min(GameRules.openMelodyCutoff, cutoff)
        tempo.rate += (targetMix.tempoRate - tempo.rate) * glide
    }

    private func finishStoppingMusic() {
        for player in stemPlayers.values {
            player.stop()
        }
        musicFadeOutRemaining = nil
        isMusicPlaying = false
        musicMixer.outputVolume = Self.musicVolume
    }

    private static func level(of stem: Stem, in mix: MusicMix) -> Float {
        switch stem {
        case .melody: mix.melody
        case .drums: mix.drums
        case .bass: mix.bass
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

    private func startEngine() -> Bool {
        if engine.isRunning { return true }
        do {
            try engine.start()
            return true
        } catch {
            return false
        }
    }

    // MARK: Loading and synthesis

    private struct LoadedAudio {
        var stems: [Stem: AVAudioPCMBuffer] = [:]
        var effects: [Effect: AVAudioPCMBuffer] = [:]
    }

    nonisolated private static func loadAudio(stereo: AVAudioFormat, mono: AVAudioFormat) -> LoadedAudio {
        var loaded = LoadedAudio()
        let loopFrames = AVAudioFrameCount(stereo.sampleRate * loopSeconds)
        for stem in Stem.allCases {
            if let buffer = loadBuffer(named: stem.resourceName, format: stereo, exactFrames: loopFrames) {
                loaded.stems[stem] = buffer
            }
        }
        // Only keep the music if every layer loaded, so layers can never drift apart.
        if loaded.stems.count != Stem.allCases.count {
            loaded.stems = [:]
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
        guard let url = Bundle.main.url(forResource: name, withExtension: "m4a"),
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
