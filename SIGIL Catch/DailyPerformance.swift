import Foundation

/// How the runs add up day by day, which is what the game opens with.
///
/// One entry per day keeps the runs that finished on it, their scores added
/// together and the best of them. Yesterday's entry is put up as a card the first
/// time the game is opened that day, so opening the game says what the last day
/// of play came to rather than only what the best ever was.
///
/// Nothing here changes a score: a run still counts for the best score and the
/// leaderboard exactly as before, and no day is ever compared between players.
struct DailyPerformance: Codable, Equatable {
    /// What one day's runs came to.
    struct Day: Codable, Equatable {
        /// Runs that finished on the day.
        var runs = 0
        /// Every run of the day added up, which is the number the card leads
        /// with: a day of six runs at a hundred thousand is six hundred
        /// thousand, however the single best of them went.
        var total = 0
        /// The best run of the day.
        var best = 0

        /// The grade the day is given, from the best run it had: the same marks
        /// the game's own score table uses, so an A+ is a day that reached the
        /// top of what the game calls a great run.
        var grade: String {
            switch best {
            case 750_000...: "A+"
            case 300_000..<750_000: "A"
            case 120_000..<300_000: "B"
            case 50_000..<120_000: "C"
            case 20_000..<50_000: "D"
            default: "E"
            }
        }

        /// Nothing played, so there is no card for the day.
        var isEmpty: Bool { runs == 0 }
    }

    /// How many days are kept on the device: a month is more than the card or
    /// the streak ever needs, and old days are dropped as new ones arrive.
    static let keptDays = 31

    private(set) var days: [String: Day] = [:]
    /// The day the card was last put up, which is what keeps it a once-a-day
    /// moment rather than one in front of every run.
    private(set) var shownOn: String?

    init() {}

    // MARK: Days

    /// Counts a finished run on the day it ended.
    mutating func record(score: Int, on date: Date = Date(), calendar: Calendar = .current) {
        let key = Self.key(for: date, calendar: calendar)
        var day = days[key] ?? Day()
        day.runs += 1
        day.total += max(0, score)
        day.best = max(day.best, score)
        days[key] = day
        for old in days.keys.sorted().dropLast(Self.keptDays) {
            days[old] = nil
        }
    }

    /// What the day before `date` came to, or nil when nothing was played on it.
    func yesterday(from date: Date = Date(), calendar: Calendar = .current) -> Day? {
        guard let key = Self.yesterdayKey(from: date, calendar: calendar),
              let day = days[key], !day.isEmpty else { return nil }
        return day
    }

    /// Yesterday's runs, the first time the game is opened on a day, after which
    /// nil until the next day. Taking the card marks the day as shown, so it is a
    /// once-a-day moment and never in front of every run.
    mutating func card(from date: Date = Date(), calendar: Calendar = .current) -> Day? {
        let today = Self.key(for: date, calendar: calendar)
        guard shownOn != today else { return nil }
        guard let day = yesterday(from: date, calendar: calendar) else { return nil }
        shownOn = today
        return day
    }

    // MARK: Storage

    private static let storeKey = "sigil-catch-daily-performance-v1"

    /// The days this device kept, or none on a first launch.
    static func stored(in defaults: UserDefaults = .standard) -> DailyPerformance {
        guard let data = defaults.data(forKey: storeKey),
              let saved = try? JSONDecoder().decode(DailyPerformance.self, from: data) else {
            return DailyPerformance()
        }
        return saved
    }

    /// Keeps the days, and which day the card was put up on.
    func save(in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.storeKey)
    }

    // MARK: Dates

    /// A day's key, in the device's own calendar so a day is the player's day
    /// rather than one in another time zone.
    static func key(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            parts.year ?? 0,
            parts.month ?? 0,
            parts.day ?? 0
        )
    }

    private static func yesterdayKey(from date: Date, calendar: Calendar = .current) -> String? {
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: date) else { return nil }
        return key(for: yesterday, calendar: calendar)
    }
}
