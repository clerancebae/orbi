import Foundation

/// "Claude is working on Orbi · meanwhile: Share the team guide (10m)". When an agent turn has
/// run for a couple of minutes and you have no task running, suggest a short task from today's
/// list, or hand it to the agent. At most one suggestion per half hour. One one-shot timer.
@MainActor
final class WhileAgentWorks {
    struct Pick: Equatable, Sendable {
        let index: Int
        let title: String
        let minutes: Int
    }

    /// The turn must have run this long (short turns end before you could switch).
    nonisolated static let afterRunning: TimeInterval = 2 * 60
    nonisolated static let minGap: TimeInterval = 30 * 60
    /// "Meanwhile" means short: the longest estimate that's suggested.
    nonisolated static let maxMinutes = 30

    private let enabled: () -> Bool
    private let running: () -> [RunningAgent]
    private let hasActiveTask: () -> Bool
    private let todo: () -> [(title: String, minutes: Int?)]
    private let post: (RunningAgent, Pick) -> Void
    private let now: () -> Date
    private let armOverride: ((Date?) -> Void)?
    private let timer = OneShotTimer(tolerance: 15)
    private(set) var lastSuggested: Date?
    /// Sessions already suggested for during their current turn.
    private var suggestedSessions: Set<String> = []

    init(enabled: @escaping () -> Bool,
         running: @escaping () -> [RunningAgent],
         hasActiveTask: @escaping () -> Bool,
         todo: @escaping () -> [(title: String, minutes: Int?)],
         post: @escaping (RunningAgent, Pick) -> Void,
         now: @escaping () -> Date = Date.init,
         armTimer: ((Date?) -> Void)? = nil) {
        self.enabled = enabled
        self.running = running
        self.hasActiveTask = hasActiveTask
        self.todo = todo
        self.post = post
        self.now = now
        self.armOverride = armTimer
    }

    /// A turn started or ended somewhere: re-plan the one timer.
    func agentsChanged() {
        let live = Set(running().map(\.session))
        suggestedSessions.formIntersection(live)
        let due = enabled() ? running().filter { !suggestedSessions.contains($0.session) }
            .map { $0.startedAt.addingTimeInterval(Self.afterRunning) }.min() : nil
        let at = due.map { max($0, lastSuggested.map { $0.addingTimeInterval(Self.minGap) } ?? $0) }
        if let armOverride { armOverride(at) } else { timer.schedule(at: at) { [weak self] in self?.fire() } }
    }

    func fire() {
        let current = now()
        defer { agentsChanged() }
        guard enabled(), !hasActiveTask() else { return }
        if let lastSuggested, current.timeIntervalSince(lastSuggested) < Self.minGap - 1 { return }
        guard let agent = running()
            .filter({ !suggestedSessions.contains($0.session)
                && current.timeIntervalSince($0.startedAt) >= Self.afterRunning - 1 })
            .min(by: { $0.startedAt < $1.startedAt }) else { return }
        // Counted for this turn even if nothing fits, so it doesn't re-check every minute.
        suggestedSessions.insert(agent.session)
        guard let pick = Self.pick(todo()) else { return }
        lastSuggested = current
        post(agent, pick)
    }

    /// The shortest estimated task of at most `maxMinutes` (list order breaks ties).
    nonisolated static func pick(_ todo: [(title: String, minutes: Int?)]) -> Pick? {
        todo.enumerated()
            .compactMap { i, t in t.minutes.flatMap { $0 > 0 && $0 <= maxMinutes ? Pick(index: i, title: t.title, minutes: $0) : nil } }
            .min { ($0.minutes, $0.index) < ($1.minutes, $1.index) }
    }
}
