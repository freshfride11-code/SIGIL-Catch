import AVFoundation
import Darwin
import Foundation

/// Neon Rain sound: you build the song, bad notes ruin it.
///
/// Approach (honest): "Bounce with Me" ships as a full mix, not stems, so
/// layers are built two ways at once —
///   1. the mix itself opens up: a low-pass filter + gain automation, from
///      muffled/quiet when only drums are built to full brightness at
///      SPARKLE, dipping hard for a bar when a bad note ruins the song;
///   2. synth layers generated in-engine on the 112 BPM grid under the mix:
///      kick/hat (DRUMS), bass (BASS), chord plucks (CHORDS), the right-note
///      melody you play (MELODY), claps + sparkle arp (SPARKLE).
/// A bad note is a detuned clash + glitch dip. Building vs ruined is
/// unmistakable even on phone speakers.
@MainActor
final class NeonAudio {
    private let engine = AVAudioEngine()
    private let mixPlayer = AVAudioPlayerNode()
    private let mixEQ = AVAudioUnitEQ(numberOfBands: 1)
    private var synthPlayers: [AVAudioPlayerNode] = []
    private var synthIndex = 0
    private var mixBuffer: AVAudioPCMBuffer?
    private var started = false

    private let sampleRate = 44_100.0
    private lazy var format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!

    var soundEnabled = true
    var musicEnabled = true

    // Pre-rendered synth buffers, built once.
    private var kickBuffer: AVAudioPCMBuffer?
    private var hatBuffer: AVAudioPCMBuffer?
    private var clapBuffer: AVAudioPCMBuffer?
    private var clashBuffer: AVAudioPCMBuffer?
    private var shatterBuffer: AVAudioPCMBuffer?
    private var noteCache: [Int: AVAudioPCMBuffer] = [:]
    private var bassCache: [Int: AVAudioPCMBuffer] = [:]

    func prepare() {
        guard !started else { return }
        started = true
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)

        mixEQ.bands[0].filterType = .lowPass
        mixEQ.bands[0].frequency = 900
        mixEQ.bands[0].bypass = false
        engine.attach(mixPlayer)
        engine.attach(mixEQ)
        engine.connect(mixPlayer, to: mixEQ, format: format)
        engine.connect(mixEQ, to: engine.mainMixerNode, format: format)
        for _ in 0..<8 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            synthPlayers.append(player)
        }
        engine.prepare()
        try? engine.start()

        kickBuffer = render(duration: 0.22) { t in
            let f = 130.0 * exp(-t * 18) + 42
            return sin(2 * .pi * f * t) * exp(-t * 14) * 0.9
        }
        hatBuffer = render(duration: 0.05) { t in
            (Double.random(in: -1...1)) * exp(-t * 90) * 0.18
        }
        clapBuffer = render(duration: 0.16) { t in
            let burst = (t < 0.03 || (t > 0.05 && t < 0.08) || t > 0.1) ? 1.0 : 0.25
            return Double.random(in: -1...1) * burst * exp(-t * 22) * 0.32
        }
        // Bad note: minor-second clash, detuned saws + sub thud. Ugly on purpose.
        clashBuffer = render(duration: 0.55) { t in
            let env = exp(-t * 6)
            var s = 0.0
            for midi in [61.0, 62.0, 49.0] {
                let f = 440.0 * pow(2.0, (midi - 69) / 12)
                let phase = (f * t).truncatingRemainder(dividingBy: 1)
                s += (phase * 2 - 1) * 0.16
            }
            s += sin(2 * .pi * 55 * t) * exp(-t * 10) * 0.5
            return s * env
        }
        shatterBuffer = render(duration: 0.18) { t in
            Double.random(in: -1...1) * exp(-t * 34) * 0.22
                + sin(2 * .pi * 3200 * t) * exp(-t * 40) * 0.08
        }
        loadMix()
    }

    private func loadMix() {
        // Prefer a real .m4a if one is ever pushed; today the song ships as
        // base64 text (the push route is UTF-8 only) and decodes to cache.
        var url = Bundle.main.url(forResource: "music_bounce_with_me", withExtension: "m4a")
        if url == nil,
           let b64 = Bundle.main.url(forResource: "music_bounce_with_me", withExtension: "b64"),
           let text = try? String(contentsOf: b64, encoding: .utf8),
           let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) {
            let cache = FileManager.default.temporaryDirectory
                .appendingPathComponent("music_bounce_with_me.m4a")
            try? data.write(to: cache)
            url = cache
        }
        guard let url, let file = try? AVAudioFile(forReading: url) else { return }
        let frames = AVAudioFrameCount(file.length)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                            frameCapacity: frames) else { return }
        try? file.read(into: buffer)
        // Convert to engine format if needed by resampling through a converter.
        if file.processingFormat == format {
            mixBuffer = buffer
        } else if let converter = AVAudioConverter(from: file.processingFormat, to: format) {
            let ratio = sampleRate / file.processingFormat.sampleRate
            let outFrames = AVAudioFrameCount(Double(frames) * ratio) + 4096
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: outFrames) else { return }
            var error: NSError?
            var fed = false
            converter.convert(to: out, error: &error) { _, status in
                if fed { status.pointee = .endOfStream; return nil }
                fed = true
                status.pointee = .haveData
                return buffer
            }
            if error == nil { mixBuffer = out }
        }
    }

    /// Start the mix after the count-in. Returns nothing; the view owns the
    /// clock and passes beat positions back for layer scheduling.
    func startSong(countInSeconds: Double) {
        prepare()
        stopSong()
        applyLayers(1, ruined: false)
        guard soundEnabled, musicEnabled, let mixBuffer else { return }
        if !engine.isRunning { try? engine.start() }
        let when = AVAudioTime(hostTime: mach_absolute_time()
            + AVAudioTime.hostTime(forSeconds: countInSeconds))
        mixPlayer.scheduleBuffer(mixBuffer, at: when, options: [], completionHandler: nil)
        mixPlayer.play()
    }

    func stopSong() {
        mixPlayer.stop()
        for player in synthPlayers { player.stop() }
    }

    func pauseSong() { mixPlayer.pause() }
    func resumeSong() { if soundEnabled && musicEnabled { mixPlayer.play() } }

    /// Open/close the mix with the built layers; ruined dips it hard.
    func applyLayers(_ layers: Int, ruined: Bool) {
        let cutoff: Float
        let gain: Float
        if ruined {
            cutoff = 450; gain = -9
        } else {
            switch layers {
            case 1: cutoff = 900; gain = -6
            case 2: cutoff = 1_700; gain = -4
            case 3: cutoff = 3_400; gain = -2.5
            case 4: cutoff = 7_000; gain = -1.2
            default: cutoff = 15_000; gain = 0
            }
        }
        mixEQ.bands[0].frequency = cutoff
        mixEQ.globalGain = gain
    }

    /// Synth groove for one beat, given built layers. Called by the view as
    /// each beat crosses; scheduling is immediate (sub-10ms on device).
    func playBeat(_ beat: Int, layers: Int, ruined: Bool) {
        guard soundEnabled, musicEnabled, started else { return }
        let effective = ruined ? 1 : layers
        if let kickBuffer { play(kickBuffer, volume: effective >= 3 ? 0.55 : 0.8) }
        if effective >= 2, let hatBuffer { play(hatBuffer, volume: 0.7) }
        if effective >= 2 {
            // Bass roots follow C–G–Am–F, one bar each.
            let roots = [36, 43, 45, 41]
            let midi = roots[(beat / 4) % 4] + 12
            play(bassNote(midi), volume: 0.5)
        }
        if effective >= 3, beat % 4 == 0 {
            let chords = [[60, 64, 67], [59, 62, 67], [57, 60, 64], [57, 60, 65]]
            for midi in chords[(beat / 4) % 4] {
                play(note(midi, sparkle: false), volume: 0.16)
            }
        }
        if effective >= 5 {
            if beat % 4 == 1 || beat % 4 == 3, let clapBuffer {
                play(clapBuffer, volume: 0.8)
            }
            play(note(84 + [0, 4, 7, 4][beat % 4], sparkle: true), volume: 0.10)
        }
    }

    func playRightNote(midi: Int, perfect: Bool, layers: Int) {
        guard soundEnabled else { return }
        prepare()
        if let shatterBuffer { play(shatterBuffer, volume: perfect ? 0.9 : 0.55) }
        // The melody note you just played; brighter when MELODY is built.
        play(note(midi, sparkle: false), volume: layers >= 4 ? 0.85 : 0.55)
        if perfect, layers >= 5 {
            play(note(midi + 12, sparkle: true), volume: 0.22)
        }
    }

    func playBadNote() {
        guard soundEnabled else { return }
        prepare()
        if let clashBuffer { play(clashBuffer, volume: 1.0) }
    }

    func playLayerUp() {
        guard soundEnabled else { return }
        prepare()
        for (i, midi) in [72, 76, 79].enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.07) { [weak self] in
                self?.play(self?.note(midi + 12, sparkle: true), volume: 0.25)
            }
        }
    }

    // MARK: Synth plumbing

    private func play(_ buffer: AVAudioPCMBuffer?, volume: Float) {
        guard let buffer, !synthPlayers.isEmpty else { return }
        if !engine.isRunning { try? engine.start() }
        let player = synthPlayers[synthIndex % synthPlayers.count]
        synthIndex += 1
        player.volume = volume
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        player.play()
    }

    private func note(_ midi: Int, sparkle: Bool) -> AVAudioPCMBuffer? {
        let key = sparkle ? midi + 1000 : midi
        if let cached = noteCache[key] { return cached }
        let f = 440.0 * pow(2.0, Double(midi - 69) / 12)
        let buffer = render(duration: sparkle ? 0.35 : 0.5) { t in
            let env = exp(-t * (sparkle ? 9 : 5))
            return (sin(2 * .pi * f * t) * 0.55
                + sin(2 * .pi * f * 2 * t) * 0.18) * env
        }
        noteCache[key] = buffer
        return buffer
    }

    private func bassNote(_ midi: Int) -> AVAudioPCMBuffer? {
        if let cached = bassCache[midi] { return cached }
        let f = 440.0 * pow(2.0, Double(midi - 69) / 12)
        let buffer = render(duration: 0.42) { t in
            (sin(2 * .pi * f * t) * 0.7 + sin(2 * .pi * f * 2 * t) * 0.15)
                * exp(-t * 4)
        }
        bassCache[midi] = buffer
        return buffer
    }

    private func render(duration: Double,
                        _ sample: (Double) -> Double) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = frames
        for frame in 0..<Int(frames) {
            let t = Double(frame) / sampleRate
            let value = Float(max(-1, min(1, sample(t))))
            channels[0][frame] = value
            channels[1][frame] = value
        }
        return buffer
    }
}
