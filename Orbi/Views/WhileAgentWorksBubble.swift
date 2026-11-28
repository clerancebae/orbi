import SwiftUI

/// "⏳ Claude is working on Orbi" · "Meanwhile: Share the team guide · 10m" · Start / Give to Claude.
@MainActor
final class WhileAgentWorksBubble {
    static let key = "meanwhile"
    private let presenter: BubblePresenter
    private let tasks: TaskStore
    private let agents: AgentLogStore

    init(presenter: BubblePresenter, tasks: TaskStore, agents: AgentLogStore) {
        self.presenter = presenter
        self.tasks = tasks
        self.agents = agents
    }

    func show(agent: RunningAgent, pick: WhileAgentWorks.Pick) {
        let tasks = self.tasks, agents = self.agents
        let headline = agent.project.map { String(localized: "⏳ \(agent.agent) is working on \($0)") }
            ?? String(localized: "⏳ \(agent.agent) is working")
        // Near the 5-hour limit, handing more work to Claude would only use it up.
        let canGive = AgentLogStore.canQueue(session: agent.session) && (agents.limits?.fiveHour ?? 0) < 90
        let find = { tasks.openTasks.first { $0.status == .todo && $0.title == pick.title } }
        presenter.show(key: Self.key, sound: nil) { close in
            VStack(alignment: .leading, spacing: 10) {
                BubbleHeader(title: headline, app: agent.app, close: close)
                (Text("Meanwhile: ").foregroundStyle(.secondary) + Text(pick.title)
                    + Text(" · \(DurationText.minutes(pick.minutes))").foregroundStyle(.secondary))
                    .font(.callout)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Not now", action: close)
                    Spacer()
                    if canGive {
                        Button("Give to \(agent.agent)") {
                            if let task = find() {
                                agents.appendQueue(AgentLogStore.delegationMessage(title: task.title, project: task.project),
                                                   session: agent.session)
                            }
                            close()
                        }
                        .help("Queued: when this turn ends, \(agent.agent) hands it to a subagent")
                    }
                    Button("Start") {
                        if let task = find() { tasks.start(task) }
                        close()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}
