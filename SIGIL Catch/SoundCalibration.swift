import Foundation

/// How far behind the picture a phone's sound arrives, and what the player does
/// about it. The game is judged on the beat the player hears, so the delay is
/// taken out of the music's clock: a pair of Bluetooth headphones is set up once
/// rather than before every run.
///
/// The picture can be late as well — a mirrored or captured screen shows the
/// field after the game has drawn it — so the tiles are drawn that much earlier.
@MainActor
final class SoundCalibration: ObservableObject {
    static let shared = SoundCalibration()

    /// The sound delay the player set, in seconds: positive is sound that
    /// arrives after the picture, which is what Bluetooth headphones do.
    @Published private(set) var audioOffset: Double
    /// The picture delay, in seconds: positive is a screen that shows the field
    /// after the game has drawn it.
    @Published private(set) var visualOffset: Double

    /// The slider runs this far either side of no delay at all.
    static let maximumOffsetSeconds: Double = 0.2

    /// The metronome the player taps along to: four beats, two a second, so the
    /// whole check is over in a couple of seconds.
    static let metronomeBeatsPerMinute: Double = 120
    static let metronomeBeats = 4
    static var metronomeBeatSeconds: Double { 60 / metronomeBeatsPerMinute }

    /// How far a tap may sit from its beat and still be counted: a tap much
    /// further out is a missed beat rather than a delay.
    static let maximumTapGapSeconds: Double = 0.24

    /// The tone the metronome and the game's own catches play to, so the player
    /// taps along to the pitch a smash makes.
    static let metronomeTone: Double = 1_319

    private static let audioKey = "sigil-catch-audio-offset"
    private static let visualKey = "sigil-catch-visual-offset"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        audioOffset = Self.stored(Self.audioKey, in: defaults)
        visualOffset = Self.stored(Self.visualKey, in: defaults)
    }

    /// True when the player has set either delay, so the screen can say so.
    var isSet: Bool {
        abs(audioOffset) > 0.0005 || abs(visualOffset) > 0.0005
    }

    /// Sets the sound delay, kept within the slider's reach and saved on the
    /// device. The run that is playing reads it on its next frame.
    func setAudioOffset(_ seconds: Double) {
        audioOffset = Self.clamped(seconds)
        defaults.set(audioOffset, forKey: Self.audioKey)
    }

    func setVisualOffset(_ seconds: Double) {
        visualOffset = Self.clamped(seconds)
        defaults.set(visualOffset, forKey: Self.visualKey)
    }

    /// Puts both delays back to none, so a headset that was set up is forgotten.
    func reset() {
        setAudioOffset(0)
        setVisualOffset(0)
    }

    /// The delay the four taps show, in seconds: each tap's distance from the
    /// beat it was meant for, taken as the median so one late tap does not set
    /// the whole delay. `taps` are seconds from the first beat. Nil when too
    /// few taps landed on a beat to tell.
    static func estimate(taps: [Double]) -> Double? {
        let beat = metronomeBeatSeconds
        let gaps = taps.compactMap { tap -> Double? in
            let index = (tap / beat).rounded()
            let gap = tap - index * beat
            return abs(gap) <= maximumTapGapSeconds ? gap : nil
        }
        // Three of the four beats is enough: one fumbled tap should not cost
        // the player the whole check.
        guard gaps.count >= metronomeBeats - 1 else { return nil }
        let sorted = gaps.sorted()
        let middle = sorted.count / 2
        let median = sorted.count.isMultiple(of: 2)
            ? (sorted[middle - 1] + sorted[middle]) / 2
            : sorted[middle]
        return clamped(median)
    }

    private static func clamped(_ seconds: Double) -> Double {
        min(max(seconds, -maximumOffsetSeconds), maximumOffsetSeconds)
    }

    private static func stored(_ key: String, in defaults: UserDefaults) -> Double {
        guard defaults.object(forKey: key) != nil else { return 0 }
        return clamped(defaults.double(forKey: key))
    }
}
