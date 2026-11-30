import Foundation
import Observation

/// Reminder-relevant settings as a value, so the scheduler's logic stays pure and testable.
struct ReminderSettings: Equatable, Sendable {
    var enabled: Bool
    var intervalMinutes: Int
    /// Minutes from midnight.
    var workStartMinutes: Int
    var workEndMinutes: Int
    var includeWeekends: Bool

    static let `default` = ReminderSettings(enabled: true, intervalMinutes: 45,
                                            workStartMinutes: 9 * 60, workEndMinutes: 18 * 60,
                                            includeWeekends: true)

    var isValid: Bool { intervalMinutes > 0 && workEndMinutes > workStartMinutes }
}

/// User settings, stored in the App Group's UserDefaults suite.
@MainActor
@Observable
final class AppSettings {
    private enum Key {
        static let waterGoal = "waterGoal"
        static let glassSizeMl = "glassSizeMl"
        static let remindersEnabled = "remindersEnabled"
        static let reminderIntervalMinutes = "reminderIntervalMinutes"
        static let workStartMinutes = "workStartMinutes"
        static let workEndMinutes = "workEndMinutes"
        static let includeWeekends = "includeWeekends"
        static let readingNudgeEnabled = "readingNudgeEnabled"
        static let readingNudgeMinutes = "readingNudgeMinutes"
        static let lastReadingNudgeDay = "lastReadingNudgeDay"
        static let showWater = "showWater"
        static let showReading = "showReading"
        static let agentReplies = "agentReplies"
        static let focusMode = "focusMode"
        static let bubbleHotkeys = "bubbleHotkeys"
        static let limitWarnings = "limitWarnings"
        static let taskNudgeEnabled = "taskNudgeEnabled"
        static let suggestWhileAgentsWork = "suggestWhileAgentsWork"
        static let quickReplies = "quickReplies"
        static let appLanguage = "appLanguage"
        static let taskNudgeHours = "taskNudgeHours"
        static let holdAgentReplies = "holdAgentReplies"
        static let holdMinutes = "holdMinutes"
        static let lastTaskNudge = "lastTaskNudge"
    }

    @ObservationIgnored private let defaults: UserDefaults
    /// Called after any reminder-related setting changes.
    @ObservationIgnored var onReminderSettingsChange: (() -> Void)?
    /// Called after a reading-nudge setting changes.
    @ObservationIgnored var onReadingNudgeChange: (() -> Void)?

    var waterGoal: Int { didSet { defaults.set(waterGoal, forKey: Key.waterGoal) } }
    var glassSizeMl: Int { didSet { defaults.set(glassSizeMl, forKey: Key.glassSizeMl) } }
    var remindersEnabled: Bool { didSet { persist(remindersEnabled, Key.remindersEnabled) } }
    var reminderIntervalMinutes: Int { didSet { persist(reminderIntervalMinutes, Key.reminderIntervalMinutes) } }
    var workStartMinutes: Int { didSet { persist(workStartMinutes, Key.workStartMinutes) } }
    var workEndMinutes: Int { didSet { persist(workEndMinutes, Key.workEndMinutes) } }
    var includeWeekends: Bool { didSet { persist(includeWeekends, Key.includeWeekends) } }
    var readingNudgeEnabled: Bool {
        didSet { defaults.set(readingNudgeEnabled, forKey: Key.readingNudgeEnabled); onReadingNudgeChange?() }
    }
    var readingNudgeMinutes: Int {
        didSet { defaults.set(readingNudgeMinutes, forKey: Key.readingNudgeMinutes); onReadingNudgeChange?() }
    }

    /// Water in the panel and menu bar (and its reminders). Off for people who only want the agent part.
    var showWater: Bool { didSet { persist(showWater, Key.showWater) } }
    /// Read later in the panel (and its daily nudge).
    var showReading: Bool {
        didSet { defaults.set(showReading, forKey: Key.showReading); onReadingNudgeChange?() }
    }
    /// Claude's "finished" bubble offers a reply field (async Stop hook). Off = a plain
    /// "finished" bubble, e.g. if a Claude Code update ever changes how that hook behaves.
    var agentReplies: Bool {
        didSet { defaults.set(agentReplies, forKey: Key.agentReplies); onAgentRepliesChange?() }
    }
    @ObservationIgnored var onAgentRepliesChange: (() -> Void)?

    /// Focus: while a task runs, water and read-later reminders wait until it's paused or done.
    /// Agent bubbles still show.
    var focusMode: Bool { didSet { defaults.set(focusMode, forKey: Key.focusMode); onFocusModeChange?() } }
    @ObservationIgnored var onFocusModeChange: (() -> Void)?
    /// While a task runs, agents' "finished" bubbles are held and shown together every
    /// `holdMinutes`. Permission requests always show at once (they block the agent).
    var holdAgentReplies: Bool {
        didSet { defaults.set(holdAgentReplies, forKey: Key.holdAgentReplies); onHoldChange?() }
    }
    var holdMinutes: Int { didSet { defaults.set(holdMinutes, forKey: Key.holdMinutes) } }
    @ObservationIgnored var onHoldChange: (() -> Void)?
    /// ⌥⌘Y / ⌥⌘N / ⌥⌘R answer agent bubbles from any app while one is open.
    var bubbleHotkeys: Bool { didSet { defaults.set(bubbleHotkeys, forKey: Key.bubbleHotkeys); onBubbleHotkeysChange?() } }
    @ObservationIgnored var onBubbleHotkeysChange: (() -> Void)?
    /// Your one-tap replies for the "finished" bubble, one per line; empty = the defaults.
    var quickReplies: String { didSet { defaults.set(quickReplies, forKey: Key.quickReplies) } }
    var quickReplyList: [String] { quickReplies.split(whereSeparator: \.isNewline).map(String.init) }
    /// Orbi's language; takes effect on the next launch (see `AppLanguage.apply`).
    var appLanguage: AppLanguage {
        didSet { defaults.set(appLanguage.rawValue, forKey: Key.appLanguage); appLanguage.apply() }
    }
    /// A bubble when a Claude plan limit passes 80 % or 95 %.
    var limitWarnings: Bool { didSet { defaults.set(limitWarnings, forKey: Key.limitWarnings) } }

    /// "Tasks waiting" nudge: when the Mac is opened and every few hours, if nothing runs.
    var taskNudgeEnabled: Bool {
        didSet { defaults.set(taskNudgeEnabled, forKey: Key.taskNudgeEnabled); onTaskNudgeChange?() }
    }
    var taskNudgeHours: Int {
        didSet { defaults.set(taskNudgeHours, forKey: Key.taskNudgeHours); onTaskNudgeChange?() }
    }
    @ObservationIgnored var onTaskNudgeChange: (() -> Void)?
    /// While an agent works for a few minutes and no task runs: suggest a short task (or hand it to the agent).
    var suggestWhileAgentsWork: Bool { didSet { defaults.set(suggestWhileAgentsWork, forKey: Key.suggestWhileAgentsWork) } }
    /// When the tasks nudge last ran. Not observed; only the scheduler uses it.
    var lastTaskNudge: Date? {
        get { defaults.object(forKey: Key.lastTaskNudge) as? Date }
        set { defaults.set(newValue, forKey: Key.lastTaskNudge) }
    }

    /// Day ("YYYY-MM-DD") the reading nudge last ran. Not observed; only the scheduler uses it.
    var lastReadingNudgeDay: String? {
        get { defaults.string(forKey: Key.lastReadingNudgeDay) }
        set { defaults.set(newValue, forKey: Key.lastReadingNudgeDay) }
    }

    init(defaults: UserDefaults) {
        let d = ReminderSettings.default
        defaults.register(defaults: [
            Key.waterGoal: 8,
            Key.glassSizeMl: 250,
            Key.remindersEnabled: d.enabled,
            Key.reminderIntervalMinutes: d.intervalMinutes,
            Key.workStartMinutes: d.workStartMinutes,
            Key.workEndMinutes: d.workEndMinutes,
            Key.includeWeekends: d.includeWeekends,
            Key.readingNudgeEnabled: true,
            Key.readingNudgeMinutes: 21 * 60,
            Key.showWater: true,
            Key.showReading: true,
            Key.agentReplies: true,
            Key.focusMode: false,
            Key.bubbleHotkeys: true,
            Key.limitWarnings: true,
            Key.taskNudgeEnabled: true,
            Key.suggestWhileAgentsWork: true,
            Key.quickReplies: "",
            Key.appLanguage: AppLanguage.english.rawValue,
            Key.taskNudgeHours: 5,
            Key.holdAgentReplies: true,
            Key.holdMinutes: 20,
        ])
        self.defaults = defaults
        waterGoal = defaults.integer(forKey: Key.waterGoal)
        glassSizeMl = defaults.integer(forKey: Key.glassSizeMl)
        remindersEnabled = defaults.bool(forKey: Key.remindersEnabled)
        reminderIntervalMinutes = defaults.integer(forKey: Key.reminderIntervalMinutes)
        workStartMinutes = defaults.integer(forKey: Key.workStartMinutes)
        workEndMinutes = defaults.integer(forKey: Key.workEndMinutes)
        includeWeekends = defaults.bool(forKey: Key.includeWeekends)
        readingNudgeEnabled = defaults.bool(forKey: Key.readingNudgeEnabled)
        readingNudgeMinutes = defaults.integer(forKey: Key.readingNudgeMinutes)
        showWater = defaults.bool(forKey: Key.showWater)
        showReading = defaults.bool(forKey: Key.showReading)
        agentReplies = defaults.bool(forKey: Key.agentReplies)
        focusMode = defaults.bool(forKey: Key.focusMode)
        bubbleHotkeys = defaults.bool(forKey: Key.bubbleHotkeys)
        limitWarnings = defaults.bool(forKey: Key.limitWarnings)
        taskNudgeEnabled = defaults.bool(forKey: Key.taskNudgeEnabled)
        suggestWhileAgentsWork = defaults.bool(forKey: Key.suggestWhileAgentsWork)
        quickReplies = defaults.string(forKey: Key.quickReplies) ?? ""
        appLanguage = AppLanguage(rawValue: defaults.string(forKey: Key.appLanguage) ?? "") ?? .english
        taskNudgeHours = defaults.integer(forKey: Key.taskNudgeHours)
        holdAgentReplies = defaults.bool(forKey: Key.holdAgentReplies)
        holdMinutes = defaults.integer(forKey: Key.holdMinutes)
    }

    var readingNudgeConfig: ReadingNudgeScheduler.Config {
        .init(enabled: readingNudgeEnabled && showReading, minutes: readingNudgeMinutes)
    }

    var taskNudgeConfig: TaskNudgeScheduler.Config {
        var work = reminderSettings
        work.enabled = true
        return .init(enabled: taskNudgeEnabled, intervalHours: taskNudgeHours, work: work)
    }

    var reminderSettings: ReminderSettings {
        ReminderSettings(enabled: remindersEnabled && showWater, intervalMinutes: reminderIntervalMinutes,
                         workStartMinutes: workStartMinutes, workEndMinutes: workEndMinutes,
                         includeWeekends: includeWeekends)
    }

    private func persist(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        onReminderSettingsChange?()
    }
}
