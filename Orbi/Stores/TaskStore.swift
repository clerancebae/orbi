import AppKit
import Foundation
import Observation
import OSLog
import SwiftData

/// Today's tasks and the single active task. All task mutations go through here.
@MainActor
@Observable
final class TaskStore {
    /// Today's tasks (after rollover), unsorted; use `openTasks` / `doneTasks`.
    private(set) var tasks: [TaskItem] = []
    /// Tasks planned for later days (e.g. added for tomorrow via URL / Claude), soonest first.
    private(set) var upcoming: [TaskItem] = []
    /// Last time the store looked at the clock. Views compute times from this so they
    /// re-render exactly when the store ticks (once per minute while a task is active).
    private(set) var currentDate: Date
    private(set) var lastError: String?

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let live: Bool
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var loadedDay: Date?
    @ObservationIgnored private let log = Logger(subsystem: "com.berke.Orbi", category: "TaskStore")

    /// The "ending soon" prompt fires when the active task's remaining time drops to this.
    static let endingSoonThreshold = 5 * 60
    /// Called once when the active task crosses `endingSoonThreshold` (set by AppEnvironment).
    @ObservationIgnored var onEndingSoon: ((TaskItem) -> Void)?
    /// Called once when the active task's estimate runs out (suggest a break).
    @ObservationIgnored var onTimeUp: ((TaskItem) -> Void)?
    /// Called when a task starts running (true) or nothing runs any more (false). Focus mode uses it.
    @ObservationIgnored var onActiveChange: ((Bool) -> Void)?
    /// The Mac went to sleep / got locked, and came back (for the "tasks waiting" nudge).
    @ObservationIgnored var onAway: (() -> Void)?
    @ObservationIgnored var onBack: (() -> Void)?
    @ObservationIgnored private var wasActive = false
    /// Remaining seconds at the previous check; a prompt fires only on a downward crossing.
    @ObservationIgnored private var lastRemaining: Int?

    /// - Parameter live: false in tests — no minute ticker, no system notifications.
    init(context: ModelContext, now: @escaping () -> Date = Date.init, calendar: Calendar = .current, live: Bool = true) {
        self.context = context
        self.now = now
        self.calendar = calendar
        self.live = live
        self.currentDate = now()
        if live { observeSystemEvents() }
        refresh()
    }

    // MARK: - Derived state

    var today: Date { calendar.startOfDay(for: currentDate) }

    var activeTask: TaskItem? { tasks.first { $0.status == .active } }

    var openTasks: [TaskItem] {
        tasks.filter { $0.status != .done }.sorted { $0.sortIndex < $1.sortIndex }
    }

    var doneTasks: [TaskItem] {
        tasks.filter { $0.status == .done }
            .sorted { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) }
    }

    func elapsedSeconds(_ task: TaskItem) -> Int {
        var total = task.spentSeconds
        if task.status == .active, let startedAt = task.startedAt {
            total += max(0, Int(currentDate.timeIntervalSince(startedAt)))
        }
        return total
    }

    /// Estimate minus elapsed (negative when over). nil when there's no estimate.
    func remainingSeconds(_ task: TaskItem) -> Int? {
        task.estimatedMinutes.map { $0 * 60 - elapsedSeconds(task) }
    }

    // MARK: - Loading

    /// Rolls unfinished tasks from earlier days into today, then reloads today's tasks.
    func refresh() {
        currentDate = now()
        let today = self.today
        do {
            try rollOver(into: today)
            let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.plannedDate == today })
            tasks = try context.fetch(descriptor)
            upcoming = try context.fetch(FetchDescriptor<TaskItem>(
                predicate: #Predicate { $0.plannedDate > today },
                sortBy: [SortDescriptor(\.plannedDate), SortDescriptor(\.sortIndex)]))
            loadedDay = today
            enforceSingleActive()
        } catch {
            report(error, "Loading tasks")
        }
        checkEndingSoon()
        updateTicker()
    }

    private func rollOver(into today: Date) throws {
        let descriptor = FetchDescriptor<TaskItem>(
            predicate: #Predicate { $0.plannedDate < today },
            sortBy: [SortDescriptor(\.plannedDate), SortDescriptor(\.sortIndex)]
        )
        // Status is filtered in memory: enum comparisons in #Predicate are unreliable in SwiftData.
        let stale = try context.fetch(descriptor).filter { $0.status != .done }
        guard !stale.isEmpty else { return }

        let todays = try context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.plannedDate == today }))
        var next = (todays.map(\.sortIndex).max() ?? -1) + 1
        for task in stale {
            task.plannedDate = today
            task.sortIndex = next
            next += 1
        }
        try context.save()
        log.info("Rolled \(stale.count) unfinished task(s) into today")
    }

    /// Repairs data that violates the single-active rule (e.g. edited by another process).
    private func enforceSingleActive() {
        let actives = tasks.filter { $0.status == .active }
            .sorted { ($0.startedAt ?? .distantPast) > ($1.startedAt ?? .distantPast) }
        guard actives.count > 1 else { return }
        for task in actives.dropFirst() { bankAndStop(task, as: .todo) }
        save()
    }

    // MARK: - Actions

    /// Adds a task for today, or for `day` (any date in that day) if given.
    @discardableResult
    func add(title: String, estimatedMinutes: Int? = nil, on day: Date? = nil, project: String? = nil) -> TaskItem? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        refreshIfDayChanged()
        tick()
        let estimate = estimatedMinutes.flatMap { $0 > 0 ? $0 : nil }
        let planned = max(calendar.startOfDay(for: day ?? currentDate), today)

        if planned == today {
            let task = TaskItem(title: trimmed, estimatedMinutes: estimate, plannedDate: today,
                                sortIndex: nextSortIndex(), createdAt: currentDate)
            task.project = Self.cleanProject(project)
            context.insert(task)
            tasks.append(task)
            save()
            return task
        }

        let sameDay = upcoming.filter { $0.plannedDate == planned }
        let task = TaskItem(title: trimmed, estimatedMinutes: estimate, plannedDate: planned,
                            sortIndex: (sameDay.map(\.sortIndex).max() ?? -1) + 1, createdAt: currentDate)
        task.project = Self.cleanProject(project)
        context.insert(task)
        save()
        refresh()
        return task
    }

    /// Adds from quick-add text, e.g. "Write docs 25m".
    @discardableResult
    func add(input: String) -> TaskItem? {
        guard let parsed = TaskInputParser.parse(input) else { return nil }
        return add(title: parsed.title, estimatedMinutes: parsed.estimatedMinutes, project: parsed.project)
    }

    /// Links a task to an agent project (nil unlinks).
    func setProject(_ task: TaskItem, _ project: String?) {
        task.project = Self.cleanProject(project)
        save()
    }

    /// An agent started a turn in `project`: if nothing is running, start today's first open
    /// task linked to it. Returns the task it started.
    @discardableResult
    func startLinked(project: String) -> TaskItem? {
        refreshIfDayChanged()
        guard activeTask == nil,
              let task = openTasks.first(where: { $0.status == .todo && Self.sameProject($0.project, project) })
        else { return nil }
        start(task)
        return task
    }

    /// Project names compare like folder names on macOS: case-insensitive.
    static func sameProject(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return false }
        return a.caseInsensitiveCompare(b) == .orderedSame
    }

    private static func cleanProject(_ project: String?) -> String? {
        project?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty.map { String($0.prefix(120)) }
    }

    /// For the "tasks waiting" nudge: nil while a task runs or when nothing is waiting.
    func waitingSummary() -> TaskSummary? {
        refresh()
        guard activeTask == nil else { return nil }
        let todo = openTasks.filter { $0.status == .todo }
        guard !todo.isEmpty else { return nil }
        return TaskSummary(waiting: todo.count, doneToday: doneTasks.count, titles: todo.prefix(3).map(\.title))
    }

    /// Tasks completed since `start` (any day), for the weekly summary.
    func doneCount(since start: Date) -> Int {
        let past = Date.distantPast
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { ($0.completedAt ?? past) >= start })
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    /// Makes `task` the active one; any other active task is paused back to `.todo`.
    func start(_ task: TaskItem) {
        guard task.status == .todo else { return }
        tick()
        if let current = activeTask { bankAndStop(current, as: .todo) }
        task.status = .active
        task.startedAt = currentDate
        resetEndingSoonBaseline()
        save()
        updateTicker()
    }

    func pause(_ task: TaskItem) {
        guard task.status == .active else { return }
        tick()
        bankAndStop(task, as: .todo)
        save()
        updateTicker()
    }

    func toggle(_ task: TaskItem) {
        task.status == .active ? pause(task) : start(task)
    }

    func complete(_ task: TaskItem) {
        guard task.status != .done else { return }
        tick()
        bankAndStop(task, as: .done)
        task.completedAt = currentDate
        save()
        updateTicker()
    }

    func reopen(_ task: TaskItem) {
        guard task.status == .done else { return }
        tick()
        task.status = .todo
        task.completedAt = nil
        task.sortIndex = nextSortIndex()
        save()
    }

    /// Moves a today task to the end of tomorrow's list (pausing it if it runs).
    func moveToTomorrow(_ task: TaskItem) {
        guard task.status != .done, let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) else { return }
        tick()
        if task.status == .active { bankAndStop(task, as: .todo) }
        let sameDay = upcoming.filter { $0.plannedDate == tomorrow }
        task.plannedDate = tomorrow
        task.sortIndex = (sameDay.map(\.sortIndex).max() ?? -1) + 1
        save()
        refresh()
    }

    /// Tasks the last "Fit to today" moved, with their old order, for Undo. Cleared by the next fit / undo.
    private(set) var lastFit: [(task: TaskItem, sortIndex: Int)] = []

    /// Moves the first todo task titled `title` (case-insensitive) to tomorrow.
    @discardableResult
    func moveToTomorrow(title: String) -> Bool {
        let key = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let task = openTasks.first(where: { $0.status == .todo && $0.title.lowercased() == key }) else { return false }
        moveToTomorrow(task)
        return true
    }

    /// "Fit to today": keeps tasks in list order while their remaining estimates fit in
    /// `leftSeconds`, moves the rest to tomorrow (the running task always stays). Returns how many moved.
    @discardableResult
    func fitToToday(leftSeconds: Int) -> Int {
        let open = openTasks
        let indices = Self.overflow(remaining: open.map { max(0, remainingSeconds($0) ?? 0) },
                                    active: open.map { $0.status == .active }, leftSeconds: leftSeconds)
        let moving = indices.map { open[$0] }
        lastFit = moving.map { ($0, $0.sortIndex) }
        for task in moving { moveToTomorrow(task) }
        return moving.count
    }

    /// Puts the tasks the last fit moved back on today, in their old places.
    func undoFit() {
        let fit = lastFit
        lastFit = []
        guard !fit.isEmpty else { return }
        for (task, sortIndex) in fit where task.status != .done {
            task.plannedDate = today
            task.sortIndex = sortIndex
        }
        save()
        refresh()
    }

    /// Indices to move: the active task is counted first and never moved; then, in order, a task
    /// that no longer fits and everything after it.
    nonisolated static func overflow(remaining: [Int], active: [Bool], leftSeconds: Int) -> [Int] {
        var used = zip(remaining, active).filter(\.1).map(\.0).reduce(0, +)
        var cut = false
        var result: [Int] = []
        for (i, seconds) in remaining.enumerated() where !active[i] {
            if !cut && used + seconds <= leftSeconds { used += seconds } else { cut = true; result.append(i) }
        }
        return result
    }

    // MARK: - Planned vs. time left

    /// Estimated work still left today: each open task's estimate minus time already spent.
    /// Tasks without an estimate count as 0.
    var plannedSeconds: Int {
        openTasks.reduce(0) { sum, task in sum + max(0, remainingSeconds(task) ?? 0) }
    }

    /// "Planned 9h 35m, 4h left": non-nil only when today's estimates don't fit in the rest of
    /// the workday. Before the workday the whole day counts; after it (or on a day off) it stays quiet.
    nonisolated static func overplan(plannedSeconds: Int, now: Date, work: ReminderSettings,
                                     calendar: Calendar) -> (plannedMinutes: Int, leftMinutes: Int)? {
        guard let window = ReminderScheduler.workingWindow(on: calendar.startOfDay(for: now), settings: work,
                                                           calendar: calendar),
              now < window.end else { return nil }
        let left = Int(window.end.timeIntervalSince(max(now, window.start)))
        guard plannedSeconds > left else { return nil }
        return (DurationText.ceilMinutes(plannedSeconds), DurationText.floorMinutes(left))
    }

    /// Starts the first `.todo` task of today. Returns false if there is none.
    @discardableResult
    func startNext() -> Bool {
        refreshIfDayChanged()
        guard let next = openTasks.first(where: { $0.status == .todo }) else { return false }
        start(next)
        return true
    }

    /// Completes the active task. Returns false if nothing is active.
    @discardableResult
    func completeActive() -> Bool {
        refreshIfDayChanged()
        guard let active = activeTask else { return false }
        complete(active)
        return true
    }

    func delete(_ task: TaskItem) {
        tasks.removeAll { $0.id == task.id }
        context.delete(task)
        save()
        updateTicker()
    }

    func setEstimate(_ task: TaskItem, minutes: Int?) {
        task.estimatedMinutes = minutes.flatMap { $0 > 0 ? $0 : nil }
        tick()
        resetEndingSoonBaseline()
        save()
        updateTicker()
    }

    /// Adds time to a task's estimate. Without an estimate, extends from the time spent so far.
    func extend(_ task: TaskItem, byMinutes minutes: Int) {
        guard minutes > 0 else { return }
        tick()
        let base = task.estimatedMinutes ?? DurationText.ceilMinutes(elapsedSeconds(task))
        setEstimate(task, minutes: base + minutes)
    }

    func rename(_ task: TaskItem, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        task.title = trimmed
        save()
    }

    /// Reorders open tasks (indices are into `openTasks`).
    /// Replaces a not-started task of today by smaller steps, in its place in the list, with
    /// its project. Time already spent on it is dropped with it. False if there's no such task.
    @discardableResult
    func split(_ task: TaskItem, into steps: [TaskStep]) -> Bool {
        guard task.status == .todo, task.plannedDate == today, !steps.isEmpty else { return false }
        var ordered = openTasks
        guard let index = ordered.firstIndex(where: { $0.id == task.id }) else { return false }
        let parts = steps.map { step in
            let item = TaskItem(title: step.title, estimatedMinutes: step.minutes.flatMap { $0 > 0 ? $0 : nil },
                                plannedDate: today, sortIndex: 0, createdAt: task.createdAt)
            item.project = task.project
            return item
        }
        ordered.replaceSubrange(index...index, with: parts)
        for (i, item) in ordered.enumerated() { item.sortIndex = i }
        for item in parts { context.insert(item); tasks.append(item) }
        tasks.removeAll { $0.id == task.id }
        context.delete(task)
        save()
        return true
    }

    /// By exact title (case-insensitive), for Claude / URLs.
    func split(title: String, into steps: [TaskStep]) -> Bool {
        let key = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let task = openTasks.first(where: { $0.status == .todo && $0.title.lowercased() == key }) else { return false }
        return split(task, into: steps)
    }

    /// Whole days a task has been on your list (since the day it was added), for "4d" badges.
    func daysOnList(_ task: TaskItem) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: task.createdAt), to: today).day ?? 0
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var ordered = openTasks
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, task) in ordered.enumerated() { task.sortIndex = index }
        save()
    }

    // MARK: - Helpers

    /// Fires `onEndingSoon` when the active task's remaining time crosses the threshold
    /// downward. Starting a task, or changing its estimate, only sets the baseline, so a
    /// task started with ≤ 5m left never prompts immediately.
    private func checkEndingSoon() {
        guard let active = activeTask, let remaining = remainingSeconds(active) else {
            lastRemaining = nil
            return
        }
        defer { lastRemaining = remaining }
        guard let last = lastRemaining else { return }
        if last > 0, remaining <= 0 {
            onTimeUp?(active)          // takes precedence if both were crossed (e.g. after sleep)
        } else if last > Self.endingSoonThreshold, remaining <= Self.endingSoonThreshold {
            onEndingSoon?(active)
        }
    }

    private func resetEndingSoonBaseline() {
        lastRemaining = activeTask.flatMap(remainingSeconds)
    }

    private func bankAndStop(_ task: TaskItem, as status: TaskStatus) {
        if task.status == .active, let startedAt = task.startedAt {
            task.spentSeconds += max(0, Int(currentDate.timeIntervalSince(startedAt)))
        }
        task.startedAt = nil
        task.status = status
    }

    private func nextSortIndex() -> Int {
        (tasks.map(\.sortIndex).max() ?? -1) + 1
    }

    private func tick() {
        currentDate = now()
    }

    private func refreshIfDayChanged() {
        if calendar.startOfDay(for: now()) != loadedDay { refresh() }
    }

    private func save() {
        do {
            try context.save()
            lastError = nil
        } catch {
            report(error, "Saving tasks")
        }
        let isActive = activeTask != nil
        if isActive != wasActive {
            wasActive = isActive
            onActiveChange?(isActive)
        }
    }

    private func report(_ error: Error, _ action: String) {
        log.error("\(action, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        lastError = "\(action) failed: \(error.localizedDescription)"
    }

    // MARK: - Minute ticker (only while a task is active)

    private func updateTicker() {
        ticker?.invalidate()
        ticker = nil
        guard live, let active = activeTask else { return }

        // Fire on the next whole-minute boundary of the task's elapsed time, then every 60s,
        // so the displayed minute flips exactly when it should.
        let elapsed = elapsedSeconds(active)
        let firstFire = now().addingTimeInterval(TimeInterval(60 - elapsed % 60))
        let timer = Timer(fire: firstFire, interval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.minuteTick() }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func minuteTick() {
        if calendar.startOfDay(for: now()) != loadedDay {
            refresh()
        } else {
            tick()
            checkEndingSoon()
        }
    }

    // MARK: - Sleep

    /// The Mac is going to sleep or the screen got locked: bank the active task's time so far.
    /// The task stays active, but time away (lunch, a task left running overnight) isn't work.
    func systemWillSleep() {
        onAway?()
        guard let active = activeTask, let startedAt = active.startedAt else { return }
        tick()
        active.spentSeconds += max(0, Int(currentDate.timeIntervalSince(startedAt)))
        active.startedAt = nil
        save()
    }

    /// Back from sleep / unlocked: the active task's clock resumes from now.
    func systemDidWake() {
        defer { onBack?() }
        tick()
        if let active = activeTask, active.startedAt == nil {
            active.startedAt = currentDate
            resetEndingSoonBaseline()
            save()
        }
        refresh()
    }

    private func observeSystemEvents() {
        let refresh: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main, using: refresh))
        let workspace = NSWorkspace.shared.notificationCenter
        // Delivered on the main queue and handled synchronously, before the Mac sleeps.
        observers.append(workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemWillSleep() }
        })
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemDidWake() }
        })
        let distributed = DistributedNotificationCenter.default()
        observers.append(distributed.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil,
                                                 queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemWillSleep() }
        })
        observers.append(distributed.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil,
                                                 queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemDidWake() }
        })
    }
}
