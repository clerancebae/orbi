import AppKit
import Foundation
import OSLog
import SwiftData

/// Builds the shared ModelContainer and long-lived services once, at launch.
@MainActor
final class AppEnvironment {
    static let schema = Schema([TaskItem.self, WaterLog.self, ReadingItem.self])

    let modelContainer: ModelContainer
    let loginItems: LoginItemService
    let settings: AppSettings
    let taskStore: TaskStore
    let waterStore: WaterStore
    let notifications: NotificationService
    let calendar: CalendarService
    let reminders: ReminderScheduler
    let bubbles: BubblePresenter
    let endingSoonBubble: EndingSoonBubbleController
    let waterBubble: WaterReminderBubble
    let readingStore: ReadingStore
    let readingNudgeBubble: ReadingNudgeBubble
    let readingNudge: ReadingNudgeScheduler
    let taskNudgeBubble: TaskNudgeBubble
    let taskNudge: TaskNudgeScheduler
    let whileAgentWorks: WhileAgentWorks
    let limitPlanBubble: LimitPlanBubble
    let notifyBubble: NotifyBubble
    let askBubble: AskBubble
    let agentLog: AgentLogStore
    let agentConnections: AgentConnections
    let menuBarAppearance = MenuBarAppearance()
    /// nil in demo mode, so a throwaway in-memory session never overwrites the real status.json.
    let statusExporter: StatusExporter?
    private var systemObservers: [NSObjectProtocol] = []
    /// Non-nil when the on-disk store couldn't be opened and we fell back to memory.
    let storeError: String?

    private static let log = Logger(subsystem: "com.berke.Orbi", category: "AppEnvironment")

    init() {
        loginItems = LoginItemService()
        settings = AppSettings(defaults: SharedContainer.defaults)
        AppLanguage.atLaunch = settings.appLanguage
        settings.appLanguage.apply()
        notifications = NotificationService()
        calendar = CalendarService()

        let demoBubble = Self.isDemoMode()

        do {
            if demoBubble { throw DemoMode() }
            try SharedContainer.ensureDirectories()
            let config = ModelConfiguration(schema: Self.schema, url: SharedContainer.storeURL)
            modelContainer = try ModelContainer(for: Self.schema, configurations: config)
            storeError = nil
            Self.log.info("Store opened at \(SharedContainer.storeURL.path, privacy: .public)")
        } catch is DemoMode {
            storeError = nil
            modelContainer = Self.makeInMemoryContainer()
        } catch {
            Self.log.error("Opening store failed, using in-memory store: \(error.localizedDescription, privacy: .public)")
            storeError = error.localizedDescription
            modelContainer = Self.makeInMemoryContainer()
        }

        taskStore = TaskStore(context: modelContainer.mainContext)
        bubbles = BubblePresenter()
        endingSoonBubble = EndingSoonBubbleController(store: taskStore, presenter: bubbles)

        let settings = self.settings
        let tasks = taskStore
        // Focus mode: water and read-later reminders wait while a task runs.
        let quiet: () -> Bool = { settings.focusMode && tasks.activeTask != nil }
        waterStore = WaterStore(context: modelContainer.mainContext, glassSize: { settings.glassSizeMl })
        waterBubble = WaterReminderBubble(presenter: bubbles, water: waterStore, settings: settings)
        reminders = ReminderScheduler(
            settings: { settings.reminderSettings },
            lastWater: waterStore.lastLogDate,
            meetings: calendar,
            notifier: waterBubble,
            quiet: quiet
        )
        waterBubble.reminders = reminders

        readingStore = ReadingStore(context: modelContainer.mainContext)
        readingNudgeBubble = ReadingNudgeBubble(presenter: bubbles, store: readingStore)
        notifyBubble = NotifyBubble(presenter: bubbles)
        agentLog = AgentLogStore(fileURL: demoBubble ? nil : SharedContainer.agentLogURL,
                                 queueDirectory: demoBubble ? nil : SharedContainer.queueDirectory)
        askBubble = AskBubble(presenter: bubbles, log: agentLog, hotkeysEnabled: { settings.bubbleHotkeys },
                              quickReplies: { settings.quickReplyList },
                              holdMinutes: { settings.holdAgentReplies && tasks.activeTask != nil ? settings.holdMinutes : nil })
        agentConnections = AgentConnections(replies: { settings.agentReplies })
        // Only the installed copy repairs hook paths, so a debug build never redirects them.
        if !demoBubble, Bundle.main.bundlePath.hasPrefix("/Applications/") {
            agentConnections.repairIfOutdated()
        }
        let readingStore = self.readingStore, readingNudgeBubble = self.readingNudgeBubble
        readingNudge = ReadingNudgeScheduler(
            config: { settings.readingNudgeConfig },
            summary: { readingStore.pendingSummary() },
            post: { readingNudgeBubble.show($0) },
            lastCheckedDay: { settings.lastReadingNudgeDay },
            setLastCheckedDay: { settings.lastReadingNudgeDay = $0 },
            quiet: quiet
        )

        let taskNudgeBubble = TaskNudgeBubble(presenter: bubbles, store: taskStore, settings: settings)
        self.taskNudgeBubble = taskNudgeBubble
        taskNudge = TaskNudgeScheduler(
            config: { settings.taskNudgeConfig },
            summary: { tasks.waitingSummary() },
            post: { taskNudgeBubble.show($0) },
            lastNudge: { settings.lastTaskNudge },
            setLastNudge: { settings.lastTaskNudge = $0 }
        )

        limitPlanBubble = LimitPlanBubble(presenter: bubbles, tasks: taskStore)
        let meanwhileBubble = WhileAgentWorksBubble(presenter: bubbles, tasks: taskStore, agents: agentLog)
        let agentLog = self.agentLog
        whileAgentWorks = WhileAgentWorks(
            enabled: { settings.suggestWhileAgentsWork },
            running: { agentLog.running },
            hasActiveTask: { tasks.activeTask != nil },
            todo: { tasks.openTasks.filter { $0.status == .todo }.map { ($0.title, $0.estimatedMinutes) } },
            post: { meanwhileBubble.show(agent: $0, pick: $1) }
        )

        statusExporter = demoBubble ? nil : StatusExporter(fileURL: SharedContainer.statusFileURL) {
            StatusSnapshotBuilder.current
        }

        StatusSnapshotBuilder.environment = self
        wire()

        #if DEBUG
        // Debug-only: `open Orbi.app --args -OrbiDemoBubble` shows the bubble with a
        // throwaway in-memory task, for checking its look without waiting for a real timer.
        if MenuBarDemo.isOn {
            MenuBarDemo.shared.start()
        } else if ScreenshotMode.isOn {
            ScreenshotMode.run(self)
        } else if demoBubble, let task = taskStore.add(title: "Write API docs", estimatedMinutes: 5) {
            taskStore.start(task)
            // Wait until launch finishes so the menu bar item exists to anchor to.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [endingSoonBubble] in
                endingSoonBubble.show(for: task)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [reminders] in
                reminders.fireNowForTesting()
            }
        }
        #endif
    }

    /// Connects stores and services. Every surface goes through the stores, so e.g. logging
    /// water from a notification action resets the reminder exactly like the panel's +1.
    private func wire() {
        let bubble = endingSoonBubble
        taskStore.onEndingSoon = { [weak bubble] task in bubble?.show(for: task) }
        taskStore.onTimeUp = { [weak bubble] task in bubble?.show(for: task) }

        let reminders = self.reminders
        let water = waterStore
        let settings = self.settings
        water.onLogged = { [weak reminders] in reminders?.waterLogged() }
        settings.onReminderSettingsChange = { [weak reminders] in reminders?.settingsChanged() }

        notifications.configure()
        notifications.onDrank = { [weak water] in water?.add() }
        notifications.onSnooze = { [weak reminders] in reminders?.snooze(minutes: 15) }
        notifications.waterSummary = { [weak water, weak settings] in
            guard let water, let settings else { return String(localized: "Time for a glass of water.") }
            return String(localized: "\(water.todayCount) of \(settings.waterGoal) glasses today. Stand up and stretch for a minute.")
        }

        reminders.start()
        settings.onReadingNudgeChange = { [weak readingNudge] in readingNudge?.rearm() }
        settings.onAgentRepliesChange = { [weak agentConnections] in agentConnections?.reconnectConnected() }
        settings.onBubbleHotkeysChange = { [weak askBubble] in askBubble?.updateHotkeys() }
        // Focus ends when no task runs any more, or when focus mode is turned off.
        let readingNudge = self.readingNudge
        let quietEnded = { [weak reminders, weak readingNudge] in
            reminders?.quietEnded()
            readingNudge?.quietEnded()
        }
        // Held agent replies show as soon as nothing runs, or holding is turned off.
        let askBubble = self.askBubble
        agentLog.showHeld = { [weak askBubble] in askBubble?.showHeld() }
        taskStore.onActiveChange = { [weak askBubble] active in
            if !active { quietEnded(); askBubble?.showHeld() }
        }
        settings.onHoldChange = { [weak settings, weak askBubble] in
            if settings?.holdAgentReplies == false { askBubble?.showHeld() }
        }
        settings.onFocusModeChange = { [weak settings] in if settings?.focusMode == false { quietEnded() } }
        readingNudge.rearm()
        // Not in demo / screenshot runs (no status exporter there): their throwaway tasks shouldn't trigger it.
        if statusExporter != nil {
            let taskNudge = self.taskNudge
            settings.onTaskNudgeChange = { [weak taskNudge] in taskNudge?.rearm() }
            taskStore.onAway = { [weak taskNudge] in taskNudge?.systemWillSleep() }
            taskStore.onBack = { [weak taskNudge] in taskNudge?.systemDidWake() }
            taskNudge.rearm()
        }
        statusExporter?.start()

        let handler: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in self?.systemDidChange() }
        }
        systemObservers.append(NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main, using: handler))
        systemObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: handler))

        let notifications = self.notifications
        let calendar = self.calendar
        Task {
            await notifications.requestAuthorization()
            await calendar.requestAccess()
            reminders.settingsChanged()  // calendar access may change deferral behaviour
        }
    }

    private func systemDidChange() {
        waterStore.refresh()
        readingStore.refresh()
        calendar.refresh()
        reminders.systemWoke()
        readingNudge.rearm()
    }

    /// Debug builds only: `-OrbiDemoBubble` / `-OrbiScreenshots` run on a throwaway in-memory store.
    @inline(never)
    private static func isDemoMode() -> Bool {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-OrbiDemoBubble") || args.contains("-OrbiScreenshots") || args.contains("-OrbiMenuBarDemo")
        #else
        false
        #endif
    }

    static func makeInMemoryContainer() -> ModelContainer {
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        do {
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            // An in-memory container with a valid schema cannot fail short of a programming error.
            fatalError("Could not create in-memory ModelContainer: \(error)")
        }
    }
}

/// Marker used to route debug demo mode to an in-memory store.
private struct DemoMode: Error {}
