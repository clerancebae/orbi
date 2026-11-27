import Foundation
import Testing
@testable import Orbi

@MainActor
struct TaskNudgeTests {
    let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Istanbul")!  // valid fixed identifier
        return cal
    }()
    // Working hours 09:00–18:00, every 5 h.
    let config = TaskNudgeScheduler.Config(enabled: true, intervalHours: 5, work: .default)

    func date(day: Int = 27, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    func next(_ now: Date, last: Date?, opened: Bool, _ config: TaskNudgeScheduler.Config? = nil) -> Date? {
        TaskNudgeScheduler.nextNudge(now: now, lastNudge: last, justOpened: opened, config: config ?? self.config, calendar: calendar)
    }

    @Test func openingTheMac() {
        // First launch ever, in working hours → a minute later.
        #expect(next(date(10), last: nil, opened: true) == date(10, 1))
        // Last nudge yesterday → a minute later.
        #expect(next(date(10), last: date(day: 26, 16), opened: true) == date(10, 1))
        // Last nudge 20 min ago → not before an hour has passed.
        #expect(next(date(10), last: date(9, 40), opened: true) == date(10, 40))
        // Opened before the workday → at 09:00.
        #expect(next(date(7), last: date(day: 26, 16), opened: true) == date(9))
        // Opened after the workday → tomorrow 09:00.
        #expect(next(date(20), last: date(14), opened: true) == date(day: 28, 9))
    }

    @Test func everyFewHours() {
        #expect(next(date(10), last: date(10), opened: false) == date(15))
        // 5 h later is past 18:00 → tomorrow 09:00.
        #expect(next(date(14), last: date(14), opened: false) == date(day: 28, 9))
        var off = config; off.enabled = false
        #expect(next(date(10), last: nil, opened: true, off) == nil)
    }

    @Test func weekendsSkippedWhenOff() {
        var noWeekends = config; noWeekends.work.includeWeekends = false
        // 2026-11-28 is a Saturday → Monday 30th, 09:00.
        #expect(next(date(day: 28, 10), last: date(day: 27, 17), opened: true, noWeekends) == date(day: 30, 9))
    }

    @Test func shortSleepIsNotOpening() {
        var clock = date(10)
        var armed: Date?
        var posted = 0
        var last: Date? = date(10)
        let s = TaskNudgeScheduler(config: { config }, now: { clock }, calendar: calendar,
                                   summary: { TaskSummary(waiting: 3, doneToday: 0, titles: ["a"]) },
                                   post: { _ in posted += 1 },
                                   lastNudge: { last }, setLastNudge: { last = $0 },
                                   armTimer: { armed = $0 })
        s.rearm()
        #expect(armed == date(11))  // just launched, last nudge right now → one hour gap
        clock = armed!; s.fire()
        #expect(posted == 1 && armed == date(16))
        // 10 min lid close → still 16:00.
        clock = date(12); s.systemWillSleep(); clock = date(12, 10); s.systemDidWake()
        #expect(armed == date(16))
        // 2 h away → counts as opening the Mac: an hour after the last nudge, or a minute from now.
        clock = date(12, 20); s.systemWillSleep(); clock = date(14, 20); s.systemDidWake()
        #expect(armed == date(14, 21))
    }

    @Test func nothingWaitingStillCounts() {
        var clock = date(10)
        var last: Date?
        var posted = 0
        var armed: Date?
        let s = TaskNudgeScheduler(config: { config }, now: { clock }, calendar: calendar,
                                   summary: { nil }, post: { _ in posted += 1 },
                                   lastNudge: { last }, setLastNudge: { last = $0 },
                                   armTimer: { armed = $0 })
        s.rearm()
        clock = armed!; s.fire()
        #expect(posted == 0 && last == date(10, 1) && armed == date(15, 1))
    }
}
