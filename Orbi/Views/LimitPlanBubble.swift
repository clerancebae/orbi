import SwiftUI

/// "Claude 5-hour limit: 80% used" · "Resets 01:00. Meanwhile, work that doesn't need Claude:" and
/// the shortest tasks of today, each one tap to start. Replaces the plain warning notice.
@MainActor
final class LimitPlanBubble {
    static let key = "limit"
    private let presenter: BubblePresenter
    private let tasks: TaskStore

    init(presenter: BubblePresenter, tasks: TaskStore) {
        self.presenter = presenter
        self.tasks = tasks
    }

    /// Up to `count` todo tasks, shortest estimate first (no estimate last), list order on ties.
    nonisolated static func suggestions(_ todo: [(title: String, minutes: Int?)], count: Int = 3) -> [String] {
        todo.enumerated()
            .sorted { ($0.element.minutes ?? .max, $0.offset) < ($1.element.minutes ?? .max, $1.offset) }
            .prefix(count).map(\.element.title)
    }

    func show(title: String, resets: String?) {
        let tasks = self.tasks
        let todo = tasks.openTasks.filter { $0.status == .todo }
        let picks = Self.suggestions(todo.map { ($0.title, $0.estimatedMinutes) })
        let busy = tasks.activeTask != nil
        presenter.show(key: Self.key, sound: "Glass") { close in
            VStack(alignment: .leading, spacing: 8) {
                BubbleHeader(title: title, close: close)
                let lead = resets.map { String(localized: "Resets \($0).") } ?? ""
                if busy || picks.isEmpty {
                    if !lead.isEmpty { Text(lead).font(.callout).foregroundStyle(.secondary) }
                } else {
                    Text(lead.isEmpty ? "Meanwhile, work that doesn't need Claude:" : "\(lead) Meanwhile, work that doesn't need Claude:")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(picks, id: \.self) { title in
                            Button {
                                if let task = tasks.openTasks.first(where: { $0.status == .todo && $0.title == title }) {
                                    tasks.start(task)
                                }
                                close()
                            } label: {
                                Label(title, systemImage: "play.circle").lineLimit(1)
                            }
                            .buttonStyle(.plain)
                            .help("Start this task")
                        }
                    }
                    .font(.callout)
                }
            }
        }
    }
}
