import Foundation
import Testing
@testable import SIGIL_Catch

struct DailyPerformanceTests {
    /// A calendar that stays the same wherever the test runs.
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// A day to record on, with one day added for each step from a fixed date.
    private func day(_ offset: Int) -> Date {
        let first = Date(timeIntervalSince1970: 0)
        return calendar.date(byAdding: .day, value: offset, to: first)!
    }

    // MARK: Days

    @Test func aDayAddsUpEveryRunOfTheDay() {
        var daily = DailyPerformance()
        daily.record(score: 120_000, on: day(0), calendar: calendar)
        daily.record(score: 80_000, on: day(0), calendar: calendar)
        daily.record(score: 400_000, on: day(0), calendar: calendar)
        let yesterday = daily.yesterday(from: day(1), calendar: calendar)
        // The card leads with the day's runs added up, not with its best one.
        #expect(yesterday?.total == 600_000)
        #expect(yesterday?.runs == 3)
        #expect(yesterday?.best == 400_000)
    }

    @Test func aDayWithNoRunHasNoCard() {
        var daily = DailyPerformance()
        daily.record(score: 300_000, on: day(0), calendar: calendar)
        #expect(daily.yesterday(from: day(2), calendar: calendar) == nil)
    }

    @Test func anotherDaysRunsAreNotCountedIn() {
        var daily = DailyPerformance()
        daily.record(score: 300_000, on: day(0), calendar: calendar)
        daily.record(score: 500_000, on: day(1), calendar: calendar)
        let yesterday = daily.yesterday(from: day(2), calendar: calendar)
        #expect(yesterday?.total == 500_000)
        #expect(yesterday?.runs == 1)
    }

    @Test func onlyAMonthOfDaysIsKept() {
        var daily = DailyPerformance()
        for offset in 0...(DailyPerformance.keptDays + 5) {
            daily.record(score: offset, on: day(offset), calendar: calendar)
        }
        // The oldest days are dropped as new ones arrive, so the device keeps
        // a month and not a year of them.
        #expect(daily.yesterday(from: day(DailyPerformance.keptDays + 6), calendar: calendar) != nil)
        let old = calendar.date(byAdding: .day, value: 1, to: day(0))!
        #expect(daily.yesterday(from: old, calendar: calendar) == nil)
    }

    @Test func aDayIsGradedByItsBestRun() {
        var poor = DailyPerformance.Day()
        poor.best = 12_000
        #expect(poor.grade == "E")
        poor.best = 60_000
        #expect(poor.grade == "C")
        poor.best = 150_000
        #expect(poor.grade == "B")
        poor.best = 400_000
        #expect(poor.grade == "A")
        poor.best = 800_000
        #expect(poor.grade == "A+")
    }

    // MARK: Card

    @Test func theCardIsPutUpOnceADay() {
        var daily = DailyPerformance()
        daily.record(score: 250_000, on: day(0), calendar: calendar)
        let first = daily.card(from: day(1), calendar: calendar)
        #expect(first?.total == 250_000)
        // The same day, again: the card has been seen and is not put up twice.
        #expect(daily.card(from: day(1), calendar: calendar) == nil)
        // The next day, the day before it had no run, so there is nothing to say.
        #expect(daily.card(from: day(2), calendar: calendar) == nil)
        daily.record(score: 90_000, on: day(2), calendar: calendar)
        #expect(daily.card(from: day(3), calendar: calendar)?.total == 90_000)
    }

    @Test func askingForTheCardTwiceInADayCountsAsShown() {
        var daily = DailyPerformance()
        daily.record(score: 40_000, on: day(0), calendar: calendar)
        #expect(daily.card(from: day(1), calendar: calendar) != nil)
        // A launch that opens and closes again does not put the card back up.
        #expect(daily.card(from: day(1), calendar: calendar) == nil)
    }

    // MARK: Storage

    @Test func theDaysAreKeptBetweenLaunches() throws {
        let suite = UserDefaults(suiteName: "sigil-catch-daily-performance-tests")!
        suite.removePersistentDomain(forName: "sigil-catch-daily-performance-tests")

        var daily = DailyPerformance.stored(in: suite)
        daily.record(score: 200_000, on: day(0), calendar: calendar)
        daily.record(score: 100_000, on: day(0), calendar: calendar)
        _ = daily.card(from: day(1), calendar: calendar)
        daily.save(in: suite)

        let restored = DailyPerformance.stored(in: suite)
        let yesterday = restored.yesterday(from: day(1), calendar: calendar)
        #expect(yesterday?.total == 300_000)
        #expect(yesterday?.runs == 2)
        // The card that was put up today is not put up again after a launch.
        var reopened = restored
        #expect(reopened.card(from: day(1), calendar: calendar) == nil)

        suite.removePersistentDomain(forName: "sigil-catch-daily-performance-tests")
    }
}
