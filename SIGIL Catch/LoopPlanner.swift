import AVFoundation

/// Where a song comes round again, and how the join is made.
///
/// A song played with `AVAudioPlayerNode`'s `.loops` restarts at its first
/// sample: its tail is cut dead and its head begins again, which a player hears
/// as the song stopping and starting. `LoopSeam` describes the fix: the part of
/// the song that loops (`start` to `start + length`), and the hand-over that
/// makes the return seamless.
struct LoopSeam: Equatable {
    /// Frames dropped from the front, so the loop opens where the song gets going.
    let start: AVAudioFrameCount
    /// Frames of the song in one loop, from `start`. Always a whole number of bars.
    let length: AVAudioFrameCount
    /// Frames of the hand-over at the end of the loop, blended into its start.
    /// One bar, so the two bars that meet are the same place in the music.
    let crossfade: AVAudioFrameCount
    /// The tempo the seam was placed by.
    let beatsPerMinute: Double
}

/// Finds where a song should come round again, and makes that join seamless.
///
/// The plan is built once per song, while it is decoded off the frame path, so a
/// run only ever plays a buffer that is already whole. Two things are decided:
///
/// - **Where the loop opens.** A recording often starts with a slow fade-in a
///   run should not sit through. The loop opens on the first bar near the song's
///   loudest level, and never later than `maximumIntroBars` bars in.
/// - **Where it comes round.** The loop ends on a bar line of the song's tempo,
///   so the return lands on the beat. Among those bar lines it takes the one
///   whose last two bars sound most like the song's opening two bars, by loudness
///   shape, so a fade-out or a quiet outro is not chosen as the place to return
///   from. A loop that closes a whole number of four-bar phrases wins a tie.
///
/// The join is one bar long and blends the outgoing bar into the incoming one
/// with an equal-power fade. Both bars start on a downbeat, so the blend stays in
/// time, and the loop stays a whole number of bars so nothing drifts off the beat.
enum LoopPlanner {
    /// Used when a song's tempo cannot be measured.
    static let fallbackBeatsPerMinute: Double = 120

    /// Bars compared at the opening and at the end of the loop.
    static let comparedBars = 2

    /// How near the song's loudest bar a bar must be to open the loop, and the
    /// most bars that may be skipped to reach one.
    static let openingLevelShare = 0.7
    static let maximumIntroBars = 12

    /// The seam for `buffer`. A loop is never shorter than `minimumSeconds`.
    ///
    /// - Parameter beatsPerMinute: the tempo the build measured for this song,
    ///   when it knows one. Otherwise the tempo is measured here.
    static func seam(
        for buffer: AVAudioPCMBuffer,
        beatsPerMinute: Double? = nil,
        minimumSeconds: Double = 45
    ) -> LoopSeam {
        let frames = Int(buffer.frameLength)
        let sampleRate = buffer.format.sampleRate
        guard frames > 0, sampleRate > 0, let data = buffer.floatChannelData else {
            return LoopSeam(start: 0, length: 0, crossfade: 0, beatsPerMinute: fallbackBeatsPerMinute)
        }

        let bpm = beatsPerMinute.flatMap { $0 > 0 ? $0 : nil }
            ?? estimateBeatsPerMinute(buffer)
            ?? fallbackBeatsPerMinute
        let barFrames = Int((sampleRate * 60 / bpm * 4).rounded())
        let bars = barFrames > 0 ? frames / barFrames : 0
        // Too short for a bar-aligned loop: play it whole, with a short hand-over.
        guard bars > comparedBars + 2 else {
            let fade = min(Int(sampleRate * 0.25), frames / 8)
            return LoopSeam(
                start: 0,
                length: AVAudioFrameCount(frames),
                crossfade: AVAudioFrameCount(max(0, fade)),
                beatsPerMinute: bpm
            )
        }

        let channel = data[0]
        var levels: [Double] = []
        levels.reserveCapacity(bars)
        for bar in 0..<bars {
            levels.append(level(channel, from: bar * barFrames, frames: barFrames))
        }

        var startBar = 0
        if let loudest = levels.max(), loudest > 0 {
            let threshold = loudest * openingLevelShare
            let limit = min(bars, maximumIntroBars)
            startBar = levels.prefix(limit).firstIndex(where: { $0 >= threshold }) ?? 0
        }

        let shortestLoopBars = max(
            comparedBars + 1,
            Int((minimumSeconds * bpm / 60 / 4).rounded())
        )
        var bestEnd = bars
        var bestScore = -Double.infinity
        for end in stride(from: bars, through: startBar + shortestLoopBars, by: -1) {
            var score = 0.0
            for offset in 0..<comparedBars {
                let opening = levels[startBar + offset]
                let closing = levels[end - comparedBars + offset]
                // Loudness shapes must match: a fade-out scores badly here.
                score -= abs(opening - closing) * 4
            }
            let loopBars = end - startBar
            // Play as much of the song as possible, and close a whole phrase.
            score += 0.5 * Double(loopBars) / Double(bars - startBar)
            if loopBars.isMultiple(of: 8) {
                score += 0.25
            } else if loopBars.isMultiple(of: 4) {
                score += 0.12
            }
            if score > bestScore {
                bestScore = score
                bestEnd = end
            }
        }

        // The loop is whole bars, and the hand-over is one of them.
        let length = (bestEnd - startBar) * barFrames
        return LoopSeam(
            start: AVAudioFrameCount(startBar * barFrames),
            length: AVAudioFrameCount(length),
            crossfade: AVAudioFrameCount(barFrames),
            beatsPerMinute: bpm
        )
    }

    /// Up to `count` different parts of a song to play one after another as
    /// rounds, each one a seamless loop of whole bars.
    ///
    /// The song after its opening is cut into parts of at least
    /// `minimumSeconds`, skipping the slow fade-in the seam found. The parts
    /// are ordered by loudness, so the first round is the best part of the
    /// song to play and every round after it is a part the run has not heard.
    static func sectionSeams(
        of buffer: AVAudioPCMBuffer,
        beatsPerMinute: Double? = nil,
        count: Int = 3,
        minimumSeconds: Double = 40
    ) -> [LoopSeam] {
        let opening = seam(for: buffer, beatsPerMinute: beatsPerMinute, minimumSeconds: minimumSeconds)
        guard count > 1, opening.length > 0, opening.beatsPerMinute > 0,
              let data = buffer.floatChannelData else { return [opening] }
        let sampleRate = buffer.format.sampleRate
        guard sampleRate > 0 else { return [opening] }
        let barFrames = Int((sampleRate * 60 / opening.beatsPerMinute * 4).rounded())
        guard barFrames > 0 else { return [opening] }
        let bars = Int(buffer.frameLength) / barFrames
        let openingBar = Int(opening.start) / barFrames
        let minimumBars = max(8, Int((minimumSeconds * opening.beatsPerMinute / 60 / 4).rounded()))
        guard bars - openingBar >= minimumBars else { return [opening] }

        // Parts of whole bars, at least `minimumBars` each, and as many as the
        // song holds. The last part takes what is left over.
        let channel = data[0]
        let room = bars - openingBar
        let parts = min(count, max(1, room / minimumBars))
        let raw = room / parts
        let partBars = max(minimumBars, raw - raw % 4)
        var scored: [(seam: LoopSeam, energy: Double)] = []
        for index in 0..<parts {
            let startBar = openingBar + index * partBars
            let endBar = index == parts - 1 ? bars : startBar + partBars
            let length = endBar - startBar
            guard length >= minimumBars else { continue }
            var total = 0.0
            for bar in startBar..<endBar {
                total += level(channel, from: bar * barFrames, frames: barFrames)
            }
            scored.append((
                LoopSeam(
                    start: AVAudioFrameCount(startBar * barFrames),
                    length: AVAudioFrameCount(length * barFrames),
                    crossfade: AVAudioFrameCount(barFrames),
                    beatsPerMinute: opening.beatsPerMinute
                ),
                total / Double(length)
            ))
        }
        guard !scored.isEmpty else { return [opening] }
        // The loudest part is the first round: a quiet verse or a fade never
        // opens a run, and every part is played before one is played again.
        return scored.sorted { $0.energy > $1.energy }.map(\.seam)
    }

    /// A separate buffer of the part of `buffer` that `seam` describes, joined
    /// into one seamless loop. `buffer` itself is left as it was.
    static func section(of buffer: AVAudioPCMBuffer, seam: LoopSeam) -> AVAudioPCMBuffer? {
        let start = min(Int(seam.start), Int(buffer.frameLength))
        let length = min(Int(seam.length), Int(buffer.frameLength) - start)
        guard length > 0,
              let source = buffer.floatChannelData,
              let output = AVAudioPCMBuffer(
                  pcmFormat: buffer.format,
                  frameCapacity: AVAudioFrameCount(length)
              ),
              let destination = output.floatChannelData else { return nil }
        output.frameLength = AVAudioFrameCount(length)
        for channel in 0..<Int(buffer.format.channelCount) {
            destination[channel].update(from: source[channel] + start, count: length)
        }
        let window = LoopSeam(
            start: 0,
            length: AVAudioFrameCount(length),
            crossfade: seam.crossfade,
            beatsPerMinute: seam.beatsPerMinute
        )
        return apply(window, to: output)
    }

    /// Trims `buffer` to `seam` and hands its tail over into its head, in place,
    /// so what is left is one seamless loop. Returns the same buffer.
    ///
    /// The loop is the trimmed song without its last `crossfade` frames. Its
    /// first `crossfade` frames are the outgoing bar's continuation mixed into
    /// the head: at the wrap the loop leaves the song's own last sample and comes
    /// back on the one that follows it, and then fades into the song's start.
    @discardableResult
    static func apply(_ seam: LoopSeam, to buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
        guard let data = buffer.floatChannelData else { return buffer }
        let available = Int(buffer.frameLength)
        let start = min(Int(seam.start), available)
        let length = min(Int(seam.length), available - start)
        guard length > 0 else { return buffer }
        // A hand-over longer than a quarter of the loop would swallow it.
        let fade = min(Int(seam.crossfade), length / 4)
        let loop = length - fade

        let bytes = length * MemoryLayout<Float>.size
        for channel in 0..<Int(buffer.format.channelCount) {
            let samples = data[channel]
            if start > 0 {
                memmove(samples, samples + start, bytes)
            }
            guard fade > 1 else { continue }
            for index in 0..<fade {
                let position = (Double(index) + 0.5) / Double(fade) * Double.pi / 2
                let head = samples[index] * Float(sin(position))
                let tail = samples[loop + index] * Float(cos(position))
                samples[index] = head + tail
            }
        }
        buffer.frameLength = AVAudioFrameCount(loop)
        return buffer
    }

    /// Makes `buffer` one seamless loop for `beatsPerMinute`, and returns it.
    @discardableResult
    static func loop(
        _ buffer: AVAudioPCMBuffer,
        beatsPerMinute: Double? = nil,
        minimumSeconds: Double = 45
    ) -> AVAudioPCMBuffer {
        let seam = seam(
            for: buffer,
            beatsPerMinute: beatsPerMinute,
            minimumSeconds: minimumSeconds
        )
        return apply(seam, to: buffer)
    }

    /// Tempo from the loudness curve: the pulse spacing whose peaks line up with
    /// the track's own energy peaks, over the 60 to 190 BPM a song is written at.
    static func estimateBeatsPerMinute(_ buffer: AVAudioPCMBuffer) -> Double? {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return nil }
        let sampleRate = buffer.format.sampleRate
        let channel = data[0]
        let frames = Int(buffer.frameLength)
        // Loudness, sampled every 10 ms.
        let hop = max(1, Int(sampleRate / 100))
        guard frames > hop * 32 else { return nil }

        var envelope: [Double] = []
        envelope.reserveCapacity(frames / hop)
        var index = 0
        while index + hop <= frames {
            var total = 0.0
            for offset in 0..<hop {
                let value = Double(channel[index + offset])
                total += value * value
            }
            envelope.append((total / Double(hop)).squareRoot())
            index += hop
        }
        guard envelope.count > 32 else { return nil }

        let mean = envelope.reduce(0, +) / Double(envelope.count)
        let centred = envelope.map { $0 - mean }
        var bestLag = 0
        var bestScore = 0.0
        // Lags of 31 to 100 steps of 10 ms are 190 to 60 BPM.
        for lag in 31...100 where lag < centred.count / 2 {
            var sum = 0.0
            for position in 0..<(centred.count - lag) {
                sum += centred[position] * centred[position + lag]
            }
            let score = sum / Double(centred.count - lag)
            if score > bestScore {
                bestScore = score
                bestLag = lag
            }
        }
        guard bestLag > 0 else { return nil }
        return 6_000 / Double(bestLag)
    }

    /// Root-mean-square loudness of one stretch of one channel, read from every
    /// 32nd sample: enough to compare bars, and cheap enough for every bar of a
    /// song while it loads.
    private static func level(
        _ samples: UnsafeMutablePointer<Float>,
        from start: Int,
        frames: Int
    ) -> Double {
        guard frames > 0, start >= 0 else { return 0 }
        var total = 0.0
        var count = 0
        var index = start
        let end = start + frames
        while index < end {
            let value = Double(samples[index])
            total += value * value
            count += 1
            index += 32
        }
        return count > 0 ? (total / Double(count)).squareRoot() : 0
    }
}
