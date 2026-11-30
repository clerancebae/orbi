import SwiftUI

struct TodaySection: View {
    @Environment(TaskStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @State private var newTask = ""
    @FocusState private var addFieldFocused: Bool

    private let rowHeight: CGFloat = 28

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header

            TextField("Add task — e.g. “Write docs 25m”", text: $newTask)
                .textFieldStyle(.roundedBorder)
                .focused($addFieldFocused)
                .onSubmit(addTask)

            if let over = TaskStore.overplan(plannedSeconds: store.plannedSeconds, now: .now,
                                             work: settings.reminderSettings, calendar: .current) {
                OverplanWarning(planned: over.plannedMinutes, left: over.leftMinutes) {
                    store.fitToToday(leftSeconds: over.leftMinutes * 60)
                }
            } else if !store.lastFit.isEmpty {
                HStack(spacing: 6) {
                    Label("Moved \(store.lastFit.count) to tomorrow", systemImage: "arrow.uturn.forward")
                        .foregroundStyle(.secondary)
                    Button("Undo") { store.undoFit() }.buttonStyle(.link)
                }
                .font(.caption)
            }

            if store.tasks.isEmpty {
                Text("Nothing planned yet.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                list
            }

            if let error = store.lastError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private var header: some View {
        HStack {
            Label("Today", systemImage: "checklist").font(.subheadline.weight(.semibold))
            if settings.focusMode && store.activeTask != nil {
                Image(systemName: "moon.fill")
                    .font(.caption).foregroundStyle(.secondary)
                    .help("Focus: water and read-later reminders wait until this task is paused or done")
            }
            Spacer()
            if !store.tasks.isEmpty {
                Text("\(store.doneTasks.count)/\(store.tasks.count) done")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }

    private var list: some View {
        List {
            ForEach(store.openTasks) { task in
                TaskRow(task: task)
            }
            .onMove { store.move(fromOffsets: $0, toOffset: $1) }

            ForEach(store.doneTasks) { task in
                TaskRow(task: task)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, rowHeight)
        .frame(height: min(CGFloat(store.tasks.count) * rowHeight + 4, 300))
    }

    private func addTask() {
        if store.add(input: newTask) != nil { newTask = "" }
        addFieldFocused = true
    }
}

/// "Planned 9h 35m, only 4h left today": today's estimates don't fit in the workday.
struct OverplanWarning: View {
    let planned: Int
    let left: Int
    /// "Fit to today": moves what doesn't fit (from the end of the list) to tomorrow.
    var fit: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 6) {
            Label("Planned \(DurationText.minutes(planned)), only \(DurationText.minutes(left)) left today",
                  systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .help("Move some tasks to tomorrow (right-click → Move to Tomorrow) or delete them.")
            if let fit {
                Spacer(minLength: 4)
                Button("Fit to today", action: fit)
                    .buttonStyle(.link)
                    .help("Keep tasks in list order while they fit; move the rest to tomorrow. You can undo it.")
            }
        }
        .font(.caption)
    }
}

private struct TaskRow: View {
    @Environment(TaskStore.self) private var store
    @Environment(AgentLogStore.self) private var agents
    let task: TaskItem

    @State private var isEditing = false
    @State private var draftTitle = ""

    private static let estimatePresets = [10, 15, 25, 45, 60, 90]

    var body: some View {
        HStack(spacing: 8) {
            leadingButton

            if isEditing {
                TextField("Title", text: $draftTitle)
                    .textFieldStyle(.plain)
                    .onSubmit(commitRename)
                    .onExitCommand { isEditing = false }
            } else {
                Text(task.title)
                    .lineLimit(1)
                    .strikethrough(task.status == .done)
                    .foregroundStyle(task.status == .done ? .secondary : .primary)
                    .fontWeight(task.status == .active ? .semibold : .regular)
                    .onTapGesture(count: 2, perform: beginRename)
            }

            if let project = task.project {
                Text("#\(project)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .help(agentHelp(project))
            }

            if task.status == .todo {
                let days = store.daysOnList(task)
                if days >= 2 {
                    Text("\(days)d")
                        .font(.caption).monospacedDigit()
                        .foregroundStyle(days >= 5 ? .orange : .secondary)
                        .help("On your list for \(days) days. Too big? Right-click → Split with Claude.")
                }
            }

            Spacer(minLength: 4)

            Text(timeText)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(isOver ? .orange : .secondary)

            if task.status != .done {
                Button { store.complete(task) } label: {
                    Image(systemName: "checkmark.circle")
                }
                .buttonStyle(.borderless)
                .help("Complete")
            }
        }
        .contextMenu { menu }
        .swipeActions {
            Button("Delete", role: .destructive) { store.delete(task) }
        }
    }

    @ViewBuilder
    private var leadingButton: some View {
        switch task.status {
        case .done:
            Button { store.reopen(task) } label: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
            .buttonStyle(.borderless).help("Reopen")
        case .active:
            Button { store.pause(task) } label: {
                Image(systemName: "pause.circle.fill").foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.borderless).help("Pause")
        case .todo:
            Button { store.start(task) } label: {
                Image(systemName: "play.circle")
            }
            .buttonStyle(.borderless).help("Start")
        }
    }

    @ViewBuilder
    private var menu: some View {
        switch task.status {
        case .todo: Button("Start") { store.start(task) }
        case .active: Button("Pause") { store.pause(task) }
        case .done: Button("Reopen") { store.reopen(task) }
        }
        if task.status != .done {
            Button("Complete") { store.complete(task) }
        }
        if task.status != .done {
            Button("Move to Tomorrow") { store.moveToTomorrow(task) }
            if !agents.queueableSessions.isEmpty {
                Menu("Give to Claude") {
                    ForEach(agents.queueableSessions) { session in
                        Button(session.project ?? session.agent) {
                            agents.appendQueue(AgentLogStore.delegationMessage(title: task.title, project: task.project),
                                               session: session.session)
                        }
                    }
                }
                .help("Queued: when that turn ends, Claude hands this task to a subagent")
            }
        }
        if task.status == .todo { splitMenu }
        Button("Rename") { beginRename() }
        Menu("Project") {
            ForEach(agents.knownProjects, id: \.self) { project in
                Button {
                    store.setProject(task, project)
                } label: {
                    if TaskStore.sameProject(task.project, project) { Label(project, systemImage: "checkmark") } else { Text(project) }
                }
            }
            if agents.knownProjects.isEmpty {
                Text("Type #project when adding a task")
            }
            Divider()
            Button("No project") { store.setProject(task, nil) }
        }
        Menu("Estimate") {
            ForEach(Self.estimatePresets, id: \.self) { minutes in
                Button(DurationText.minutes(minutes)) { store.setEstimate(task, minutes: minutes) }
            }
            Divider()
            Button("No estimate") { store.setEstimate(task, minutes: nil) }
        }
        Divider()
        Button("Delete", role: .destructive) { store.delete(task) }
    }

    /// Claude splits the task into ~25 min steps and puts them in its place (MCP `split_task`).
    /// A running Claude session gets it when its turn ends; otherwise it's copied for you to paste.
    @ViewBuilder
    private var splitMenu: some View {
        let message = AgentLogStore.splitMessage(title: task.title, minutes: task.estimatedMinutes, project: task.project)
        let copy = { TerminalHandoff.send(message, app: agents.lastAgentApp) }
        if agents.queueableSessions.isEmpty {
            Button("Split with Claude") { copy() }
                .help("Copies the request and opens the terminal: paste it into Claude")
        } else {
            Menu("Split with Claude") {
                ForEach(agents.queueableSessions) { session in
                    Button(session.project ?? session.agent) { agents.appendQueue(message, session: session.session) }
                }
                Divider()
                Button("Copy and open terminal") { copy() }
            }
            .help("Queued: when that turn ends, Claude splits this task and puts the steps in your list")
        }
    }

    /// "When an agent starts in api, this task starts. Agent today: 25m".
    private func agentHelp(_ project: String) -> String {
        var text = String(localized: "When an agent starts working in \(project) and nothing is running, this task starts.")
        let seconds = (agents.today.projectSeconds ?? [:])
            .filter { TaskStore.sameProject($0.key, project) }.values.reduce(0, +)
        if seconds >= 60 { text += String(localized: " Agent time today: \(DurationText.minutes(DurationText.floorMinutes(seconds))).") }
        return text
    }

    private var isOver: Bool {
        task.status == .active && (store.remainingSeconds(task) ?? 0) < 0
    }

    private var timeText: String {
        let elapsed = store.elapsedSeconds(task)
        switch task.status {
        case .active:
            guard let remaining = store.remainingSeconds(task) else {
                return DurationText.minutes(DurationText.floorMinutes(elapsed))
            }
            return remaining >= 0
                ? String(localized: "\(DurationText.minutes(DurationText.ceilMinutes(remaining))) left")
                : String(localized: "\(DurationText.minutes(DurationText.ceilMinutes(-remaining))) over")
        case .todo:
            if elapsed >= 60, let estimate = task.estimatedMinutes {
                return "\(DurationText.minutes(DurationText.floorMinutes(elapsed)))/\(DurationText.minutes(estimate))"
            }
            if elapsed >= 60 { return DurationText.minutes(DurationText.floorMinutes(elapsed)) }
            return task.estimatedMinutes.map(DurationText.minutes) ?? ""
        case .done:
            return elapsed >= 60 ? DurationText.minutes(DurationText.floorMinutes(elapsed)) : ""
        }
    }

    private func beginRename() {
        guard task.status != .done else { return }
        draftTitle = task.title
        isEditing = true
    }

    private func commitRename() {
        store.rename(task, to: draftTitle)
        isEditing = false
    }
}
