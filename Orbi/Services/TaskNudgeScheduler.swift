import Foundation

/// What the "tasks waiting" bubble shows.
struct TaskSummary: Equatable, Sendable {
    var waiting: Int
    var doneToday: Int
    /// First few open tasks, in list order.
    var titles: [String]
}

/// "You haven't started these" nudge: when the Mac is opened (launch, or wake after a real sleep)
/// and every few hours after that, only during working hours, only when no task is running.
/// One one-shot timer.
@MainActor
final class TaskNudgeScheduler {
    struct Config: Equatable, Sendable {
        var enabled: Bool
        var intervalHours: Int
        /// Only the working window (start / end / weekends) is used.
        var work: ReminderSettings
    }

    /// Opening the Mac nudges only if the last nudge is at least this old.
    nonisolated static let openGap: TimeInterval = 60 * 60
    /// A sleep shorter than this (closing the lid for a coffee) doesn't count as opening the Mac.
    nonisolated static let minSleep: TimeInterval = 30 * 60
    /// After launch / wake, wait a little so the menu bar is ready and the login rush is over.
    nonisolated static let openDelay: TimeInterval = 60

    private let config: () -> Config
    private let now: () -> Date
    private let calendar: Calendar
    private let summary: () -> TaskSummary?
    private let post: (TaskSummary) -> Void
    private let lastNudge: () -> Date?
    private let setLastNudge: (Date) -> Void
    private let armOverride: ((Date?) -> Void)?
    private let timer = OneShotTimer(tolerance: 60)
    /// True after launch or a long sleep, until the next nudge time is reached.
    private(set) var justOpened = true
    private var sleptAt: Date?
    private(set) var nextNudge: Date?

    init(config: @escaping () -> Config,
         now: @escaping () -> Date = Date.init,
         calendar: Calendar = .current,
         summary: @escaping () -> TaskSummary?,
         post: @escaping (TaskSummary) -> Void,
         lastNudge: @escaping () -> Date?,
         setLastNudge: @escaping (Date) -> Void,
         armTimer: ((Date?) -> Void)? = nil) {
        self.config = config
        self.now = now
        self.calendar = calendar
        self.summary = summary
        self.post = post
        self.lastNudge = lastNudge
        self.setLastNudge = setLastNudge
        self.armOverride = armTimer
    }

    func rearm() {
        nextNudge = Self.nextNudge(now: now(), lastNudge: lastNudge(), justOpened: justOpened,
                                   config: config(), calendar: calendar)
        if let armOverride {
            armOverride(nextNudge)
        } else {
            timer.schedule(at: nextNudge) { [weak self] in self?.fire() }
        }
    }

    func fire() {
        let current = now()
        if let due = nextNudge, due > current.addingTimeInterval(1) { rearm(); return }
        justOpened = false
        guard config().enabled else { rearm(); return }
        // Counted even when nothing is shown (a task is running, or nothing is waiting),
        // so the next check is a full interval later instead of a loop.
        setLastNudge(current)
        if let summary = summary() { post(summary) }
        rearm()
    }

    func systemWillSleep() {
        if sleptAt == nil { sleptAt = now() }  // sleep and screen lock can both arrive
        timer.cancel()
    }

    func systemDidWake() {
        if let sleptAt, now().timeIntervalSince(sleptAt) >= Self.minSleep { justOpened = true }
        sleptAt = nil
        rearm()
    }

    /// Opening the Mac: a minute from now (if the last nudge is over an hour old), otherwise one
    /// interval after the last nudge. Then moved into working hours.
    nonisolated static func nextNudge(now: Date, lastNudge: Date?, justOpened: Bool,
                                      config: Config, calendar: Calendar) -> Date? {
        guard config.enabled, config.intervalHours > 0, config.work.isValid else { return nil }
        let interval = TimeInterval(config.intervalHours * 3600)
        let soon = now.addingTimeInterval(openDelay)
        let candidate: Date
        if let lastNudge {
            // Opened: an hour after the last nudge at the earliest (the gap is shorter than any interval).
            candidate = justOpened ? max(lastNudge.addingTimeInterval(min(openGap, interval)), soon)
                                   : max(lastNudge.addingTimeInterval(interval), now)
        } else {
            candidate = soon
        }
        // Into working hours: the start of the next working window if outside one.
        let firstDay = calendar.startOfDay(for: candidate)
        for offset in 0..<8 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: firstDay),
                  let window = ReminderScheduler.workingWindow(on: day, settings: config.work, calendar: calendar)
            else { continue }
            if offset == 0 {
                if candidate > window.end { continue }
                return max(candidate, window.start)
            }
            return window.start
        }
        return nil
    }
}
