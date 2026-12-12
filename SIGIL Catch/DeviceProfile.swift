import UIKit

/// What this iPhone or iPad can handle, so the game asks of it what it can take.
///
/// The device is read once, from the device itself: its hardware identifier
/// (`iPhone14,3` and the like), the chip the system reports, its memory and the
/// refresh rate of its screen. None of it leaves the phone — the privacy policy
/// says the device model is never sent — and it only shapes the game on this
/// device: how many frames a run is drawn at, how many sparks a catch throws,
/// whether the field's soft bloom is drawn, and how much music is decoded.
///
/// A model the table does not know is treated by what the system reports about
/// it, its memory and its screen, never guessed from the name alone. Low Power
/// Mode and a hot device ask for less than the hardware can take, so the rates
/// and effects drop until it is switched off and the device has cooled.
@MainActor
final class DeviceProfile {
    /// How much the game asks of a device, from the least to the most able.
    enum Tier: Int, Comparable, Equatable {
        /// An older phone: a 60 fps field, light effects and little decoded.
        case low
        /// A phone from the last few years: full effects at its screen's rate.
        case standard
        /// A recent Pro phone or Pro iPad: everything it can show.
        case high

        static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    static let shared = DeviceProfile()

    /// What people call this model, e.g. "iPhone 13 Pro Max".
    let model: String
    /// The hardware identifier Apple reports, e.g. "iPhone14,3".
    let identifier: String
    /// The chip the system reports, or an empty string when it reports none.
    let chip: String
    /// Physical memory in bytes.
    let memory: Int64
    /// The fastest the screen can refresh, 120 on a ProMotion display.
    let screenFrameRate: Int
    /// What the game asks of this device. Lower while Low Power Mode is on
    /// or the device is hot, so the battery and the thermals are spared.
    private(set) var tier: Tier
    /// Low Power Mode is on: the rates drop and the effects thin until it is
    /// switched off, and the game comes back up with it.
    private(set) var isLowPowerMode: Bool
    /// Called when the way the game is drawn changes, so the canvas can change
    /// its frame rate and the run can thin its effects with it.
    var onChange: (() -> Void)?

    private var isHot = false

    // MARK: Reading the device

    private init() {
        identifier = Self.hardwareIdentifier()
        model = Self.names[identifier] ?? Self.fallbackName(for: identifier)
        chip = Self.chipName()
        memory = Int64(ProcessInfo.processInfo.physicalMemory)
        screenFrameRate = Self.screenFrameRate()
        isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        let thermal = ProcessInfo.processInfo.thermalState
        isHot = thermal == .serious || thermal == .critical
        tier = Self.tier(memory: memory, frameRate: screenFrameRate, hot: isHot)

        // Low Power Mode and the device heating up away from the wall or in the
        // sun both change what the game can ask of it while it is running.
        let center = NotificationCenter.default
        center.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        center.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    /// Re-reads what the system knows about the power and the heat, and tells
    /// the game when what it can ask of the device changes.
    private func refresh() {
        let low = ProcessInfo.processInfo.isLowPowerModeEnabled
        let thermal = ProcessInfo.processInfo.thermalState
        let hot = thermal == .serious || thermal == .critical
        let next = Self.tier(memory: memory, frameRate: screenFrameRate, hot: hot)
        guard low != isLowPowerMode || next != tier else { return }
        isLowPowerMode = low
        isHot = hot
        tier = next
        onChange?()
    }

    // MARK: What the game asks of it

    /// The frames a second a run is drawn at: the screen's own rate, so a
    /// 120 Hz ProMotion phone steers and falls at 120 and never feels like
    /// it is lagging behind the thumb. Low Power Mode asks for 60, and a
    /// hot device (tier stepped down) asks for 60 too.
    var playFrameRate: Int {
        if isLowPowerMode { return 60 }
        if tier == .low { return min(60, max(30, screenFrameRate)) }
        return max(60, screenFrameRate)
    }

    /// The frames a second a still screen is checked at. A field that is not
    /// moving is not redrawn at all, so this is only the rate the game wakes at
    /// to see whether it should draw again.
    var idleFrameRate: Int {
        isLowPowerMode ? 10 : 15
    }

    /// Sparks for one catch: a perfect catch throws the most, and a phone that
    /// cannot take a crowd of them throws fewer rather than dropping frames.
    func sparkCount(perfect: Bool) -> Int {
        let base = perfect ? 30 : 18
        let share: Double
        switch tier {
        case .high: share = isLowPowerMode ? 0.6 : 1
        case .standard: share = isLowPowerMode ? 0.5 : 0.75
        case .low: share = 0.45
        }
        return max(6, Int((Double(base) * share).rounded()))
    }

    /// The soft bloom of light around the field is the first effect a phone
    /// that cannot take it gives up, rather than dropping frames for it.
    var drawsBloom: Bool {
        tier == .high && !isLowPowerMode
    }

    /// The parts of a song the device holds for its rounds: a phone with less
    /// memory holds fewer, and a round then comes round sooner.
    var songParts: Int {
        switch tier {
        case .high: 3
        case .standard: 2
        case .low: 1
        }
    }

    /// The songs sent off the songs page that are decoded at launch, so an
    /// older phone carries less audio in memory.
    var maximumUploadedSongs: Int {
        switch tier {
        case .high: 3
        case .standard: 2
        case .low: 1
        }
    }

    /// What the game decided, for the player to read: the phone it is on and
    /// what the game asks of it.
    var summary: String {
        let effects = drawsBloom ? "full effects" : "light effects"
        return "\(model) · \(playFrameRate) fps · \(effects)"
    }

    // MARK: Names

    /// Known hardware identifiers and what people call them.
    private static let names: [String: String] = [
        // iPhone
        "iPhone12,1": "iPhone 11",
        "iPhone12,3": "iPhone 11 Pro",
        "iPhone12,5": "iPhone 11 Pro Max",
        "iPhone13,1": "iPhone 12 mini",
        "iPhone13,2": "iPhone 12",
        "iPhone13,3": "iPhone 12 Pro",
        "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,2": "iPhone 13 Pro",
        "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,4": "iPhone 13",
        "iPhone14,5": "iPhone 13 mini",
        "iPhone15,2": "iPhone 14 Pro",
        "iPhone15,3": "iPhone 14 Pro Max",
        "iPhone15,4": "iPhone 14",
        "iPhone15,5": "iPhone 14 Plus",
        "iPhone16,1": "iPhone 15 Pro",
        "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,1": "iPhone 16 Pro",
        "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,3": "iPhone 16",
        "iPhone17,4": "iPhone 16 Plus",
        "iPhone18,1": "iPhone 17 Pro",
        "iPhone18,2": "iPhone 17 Pro Max",
        "iPhone18,3": "iPhone 17",
        "iPhone18,4": "iPhone 17 Plus",
        // iPad
        "iPad13,4": "iPad Pro 11-inch (3rd generation)",
        "iPad13,5": "iPad Pro 11-inch (3rd generation)",
        "iPad13,8": "iPad Pro 12.9-inch (5th generation)",
        "iPad13,9": "iPad Pro 12.9-inch (5th generation)",
        "iPad14,3": "iPad Pro 11-inch (4th generation)",
        "iPad14,4": "iPad Pro 11-inch (4th generation)",
        "iPad14,5": "iPad Pro 12.9-inch (6th generation)",
        "iPad14,6": "iPad Pro 12.9-inch (6th generation)",
        "iPad16,1": "iPad mini (A17 Pro)",
        "iPad16,3": "iPad Pro 11-inch (M4)",
        "iPad16,4": "iPad Pro 11-inch (M4)",
        "iPad16,5": "iPad Pro 13-inch (M4)",
        "iPad16,6": "iPad Pro 13-inch (M4)",
        "iPad13,18": "iPad (10th generation)",
        "iPad13,19": "iPad (10th generation)",
        "iPad14,8": "iPad Air 11-inch (M2)",
        "iPad14,9": "iPad Air 11-inch (M2)",
        "iPad14,10": "iPad Air 13-inch (M2)",
        "iPad14,11": "iPad Air 13-inch (M2)"
    ]

    /// What to call a model the table does not know: the iPhone's generation
    /// from its identifier, or simply the family the reports say it is in.
    private static func fallbackName(for identifier: String) -> String {
        if identifier.hasPrefix("iPhone") {
            // iPhone14,3 is a thirteenth-generation iPhone: the number one
            // below the identifier's, for the phones since the iPhone 11.
            if let generation = generation(of: identifier), generation >= 12 {
                return "iPhone \(generation - 1)"
            }
            return "iPhone"
        }
        if identifier.hasPrefix("iPad") { return "iPad" }
        if identifier.hasPrefix("iPod") { return "iPod touch" }
        if identifier.hasPrefix("Mac") { return "Mac" }
        return "This device"
    }

    /// The number in an identifier such as `iPhone14,3`, or nil when it has none.
    private static func generation(of identifier: String) -> Int? {
        let digits = identifier.drop { !$0.isNumber }.prefix { $0.isNumber }
        return Int(digits)
    }

    /// How much the device can take: its memory and its screen, stepped down
    /// while it is hot. The name never decides on its own, so an unknown model
    /// with a large screen and plenty of memory still plays everything.
    static func tier(memory: Int64, frameRate: Int, hot: Bool) -> Tier {
        let gigabytes = Double(memory) / 1_073_741_824
        var tier: Tier
        if frameRate >= 120, gigabytes >= 5.5 {
            tier = .high
        } else if frameRate >= 120 || gigabytes >= 3.5 {
            tier = .standard
        } else {
            tier = .low
        }
        // A hot device steps down one level rather than throttling mid-run, and
        // comes back up when it has cooled.
        if hot, tier == .high { tier = .standard }
        return tier
    }

    // MARK: Reading the system

    /// The hardware identifier, e.g. `iPhone14,3`, or "Unknown" when the
    /// system does not report one.
    private static func hardwareIdentifier() -> String {
        #if targetEnvironment(simulator)
        // The simulator runs on this Mac's chip and its screen, not on a
        // phone's, so the game asks as much of it as it can take.
        return "iPhone17,1"
        #else
        var systemInfo = utsname()
        guard uname(&systemInfo) == 0 else { return "Unknown" }
        return withUnsafePointer(to: &systemInfo.machine) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 1) { character in
                String(cString: character)
            }
        }
        #endif
    }

    /// The chip the system reports, e.g. `Apple A15 Bionic`, when it reports
    /// one, so a device the table does not know can still be told apart.
    private static func chipName() -> String {
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0 else {
            return ""
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 else {
            return ""
        }
        return String(cString: buffer)
    }

    /// The fastest the screen in the app's window can refresh. A window that is
    /// not on screen yet falls back to the main screen's rate.
    private static func screenFrameRate() -> Int {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let rates = scenes.compactMap { $0.screen.maximumFramesPerSecond }
        return max(60, rates.max() ?? UIScreen.main.maximumFramesPerSecond)
    }
}
