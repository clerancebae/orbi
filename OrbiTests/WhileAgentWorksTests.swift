import Foundation
import Testing
@testable import Orbi

@MainActor
struct WhileAgentWorksTests {
    @Test func picksShortestSmallTask() {
        let todo: [(title: String, minutes: Int?)] = [("Long", 90), ("No estimate", nil), ("B", 20), ("A", 10), ("A2", 10)]
        #expect(WhileAgentWorks.pick(todo) == .init(index: 3, title: "A", minutes: 10))
        #expect(WhileAgentWorks.pick([("Long", 45), ("None", nil)]) == nil)
    }

    @Test func suggestsOncePerTurnAndHalfHour() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        var clock = t0
        var running = [RunningAgent(session: "claude-1", agent: "Claude", project: "Orbi", app: nil, startedAt: t0)]
        var active = false
        var armed: Date?
        var posts: [String] = []
        let s = WhileAgentWorks(enabled: { true }, running: { running }, hasActiveTask: { active },
                                todo: { [("Share guide", 10)] },
                                post: { agent, pick in posts.append("\(agent.session):\(pick.title)") },
                                now: { clock }, armTimer: { armed = $0 })
        s.agentsChanged()
        #expect(armed == t0.addingTimeInterval(120))
        clock = armed!; s.fire()
        #expect(posts == ["claude-1:Share guide"])
        #expect(armed == nil)  // this turn is done
        // New turn 5 min later: waits for the 30 min gap.
        running = [RunningAgent(session: "claude-1", agent: "Claude", project: "Orbi", app: nil,
                                startedAt: t0.addingTimeInterval(600))]
        s.agentsChanged()  // claude-1 is still "live" → counted as suggested
        running = []; s.agentsChanged()
        running = [RunningAgent(session: "claude-1", agent: "Claude", project: "Orbi", app: nil,
                                startedAt: t0.addingTimeInterval(600))]
        s.agentsChanged()
        #expect(armed == t0.addingTimeInterval(120 + 30 * 60))
        // A task running → nothing shown.
        active = true
        clock = armed!; s.fire()
        #expect(posts.count == 1)
    }

    @Test func delegationMessageNamesTask() {
        let text = AgentLogStore.delegationMessage(title: "Look at top team code", project: "chagas")
        #expect(text.contains("\"Look at top team code\" (project: chagas)"))
        #expect(text.contains("subagent"))
    }
}

struct LimitPlanTests {
    @Test func shortestFirstNoEstimateLast() {
        let todo: [(title: String, minutes: Int?)] = [("None", nil), ("Long", 90), ("B", 20), ("A", 20), ("Short", 5)]
        #expect(LimitPlanBubble.suggestions(todo) == ["Short", "B", "A"])
        #expect(LimitPlanBubble.suggestions([("None", nil)]) == ["None"])
    }
}
