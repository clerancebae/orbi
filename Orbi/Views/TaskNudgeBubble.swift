import SwiftUI

/// "🎯 14 tasks waiting · Nothing started today", the first few tasks, each with start /
/// move to tomorrow / delete, so a pile-up can be cleared right from the bubble.
@MainActor
final class TaskNudgeBubble {
    static let key = "tasks"
    private let presenter: BubblePresenter
    private let store: TaskStore
    private let settings: AppSettings

    init(presenter: BubblePresenter, store: TaskStore, settings: AppSettings) {
        self.presenter = presenter
        self.store = store
        self.settings = settings
    }

    func show(_ summary: TaskSummary) {
        let store = self.store, settings = self.settings
        presenter.show(key: Self.key, sound: "Tink") { close in
            TaskNudgeView(store: store, settings: settings, close: close)
        }
    }
}

/// Reads the store live, so moving or deleting a task updates the list in place.
private struct TaskNudgeView: View {
    let store: TaskStore
    let settings: AppSettings
    let close: () -> Void

    private static let shown = 3

    var body: some View {
        let todo = store.openTasks.filter { $0.status == .todo }
        let done = store.doneTasks.count
        VStack(alignment: .leading, spacing: 10) {
            BubbleHeader(title: todo.isEmpty ? String(localized: "🎯 All cleared")
                                             : todo.count == 1 ? String(localized: "🎯 1 task waiting")
                                             : String(localized: "🎯 \(todo.count) tasks waiting"),
                         close: close)
            Text(done == 0 ? "Nothing done today yet." : "\(done) done today.")
                .font(.callout)
                .foregroundStyle(.secondary)
            if let over = TaskStore.overplan(plannedSeconds: store.plannedSeconds, now: .now,
                                             work: settings.reminderSettings, calendar: .current) {
                OverplanWarning(planned: over.plannedMinutes, left: over.leftMinutes) {
                    store.fitToToday(leftSeconds: over.leftMinutes * 60)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(todo.prefix(Self.shown)) { task in
                    row(task)
                }
                if todo.count > Self.shown {
                    Text("+\(todo.count - Self.shown) more").font(.caption).foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            HStack {
                Button("Later", action: close)
                Spacer()
                if !todo.isEmpty {
                    Button("Start first") {
                        _ = store.startNext()
                        close()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func row(_ task: TaskItem) -> some View {
        HStack(spacing: 8) {
            Button {
                store.start(task)
                close()
            } label: {
                Label(task.title, systemImage: "play.circle").lineLimit(1)
            }
            .help("Start this task")
            Spacer(minLength: 4)
            if let minutes = task.estimatedMinutes {
                Text(DurationText.minutes(minutes)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Button { store.moveToTomorrow(task) } label: { Image(systemName: "arrow.uturn.forward") }
                .help("Move to tomorrow")
            Button { store.delete(task) } label: { Image(systemName: "trash") }
                .help("Delete")
        }
        .buttonStyle(.plain)
    }
}
