import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LoginItemService.self) private var loginItems
    @Environment(CalendarService.self) private var calendar
    @Environment(NotificationService.self) private var notifications
    @Environment(ReminderScheduler.self) private var reminders
    @Environment(AgentConnections.self) private var agents
    @State private var copied: String?

    private static let intervals = [20, 30, 45, 60, 90, 120]

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("AI agents") {
                ForEach(agents.availableAgents) { kind in
                    LabeledContent(kind.displayName) {
                        HStack(spacing: 8) {
                            Text(statusText(kind)).foregroundStyle(.secondary)
                            switch agents.status(kind) {
                            case .connected:
                                Button("Disconnect") { agents.disconnect(kind) }
                            case .outdated:
                                Button("Update") { agents.connect(kind) }
                            case .notConnected:
                                Button("Connect") { agents.connect(kind) }.buttonStyle(.borderedProminent)
                            }
                        }
                    }
                }
                Toggle("Reply from the “finished” bubble", isOn: $settings.agentReplies)
                    .help("Off: a plain “finished” bubble instead of one with a reply field")
                if settings.agentReplies {
                    TextField("Quick replies", text: $settings.quickReplies,
                              prompt: Text("One per line. Empty: Continue / Commit it / Run the tests / Shorter"),
                              axis: .vertical)
                        .lineLimit(2...6)
                    Text("One-tap buttons in the “finished” bubble. The step the agent suggests (say “push it”) comes first; Yes / No (or 1 / 2 / 3) are added when it ends with a question. In Orbi's language; the agent understands either.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Keyboard shortcuts for agent bubbles", isOn: $settings.bubbleHotkeys)
                    .help("Only while a bubble is open")
                Text("From any app: ⌥⌘Y allows, ⌥⌘N denies, ⌥⌘R jumps into the reply field. The keys are taken only while such a bubble is open.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Warn when a Claude plan limit passes 80% and 95%", isOn: $settings.limitWarnings)
                Text("Adds Orbi's hooks to the agent's settings.json (your own hooks stay; a backup is kept): permission and reply bubbles, the orbit in the menu bar, the Agents list.")
                    .font(.caption).foregroundStyle(.secondary)
                if agents.availableAgents.contains(.codex) || agents.availableAgents.contains(.opencode) {
                    Text("Codex and OpenCode: running and finished turns only (no permission or reply bubbles). Codex also gets `codex_hooks = true` in ~/.codex/config.toml; OpenCode gets a small plugin.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let error = agents.lastError {
                    Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                }
                LabeledContent("Let Claude see your day (MCP)") {
                    HStack(spacing: 8) {
                        if let command = agents.claudeMCPCommand {
                            Button(copied == "cli" ? "Copied ✓" : "Copy Claude Code command") { copy(command, as: "cli") }
                        }
                        if let json = agents.mcpJSON {
                            Button(copied == "json" ? "Copied ✓" : "Copy JSON") { copy(json, as: "json") }
                                .help("For Claude Desktop, Cursor and other MCP clients")
                        }
                    }
                }
            }

            Section("Tasks") {
                Toggle("Remind me about tasks I haven't started", isOn: $settings.taskNudgeEnabled)
                Picker("Every", selection: $settings.taskNudgeHours) {
                    ForEach([2, 3, 4, 5, 6, 8], id: \.self) { Text("\($0) hours").tag($0) }
                }
                .disabled(!settings.taskNudgeEnabled)
                Text("When you open your Mac and every few hours during working hours, only if no task is running.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Suggest a short task while an agent works", isOn: $settings.suggestWhileAgentsWork)
                Text("After 2 minutes of an agent turn, if no task is running. Start it, or give it to Claude (a subagent does it when the turn ends). At most every 30 minutes.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Focus") {
                Toggle("Quiet while a task runs", isOn: $settings.focusMode)
                Text("Water and read-later reminders wait until the task is paused or done.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Batch agent replies while a task runs", isOn: $settings.holdAgentReplies)
                if settings.holdAgentReplies {
                    Picker("Show them every", selection: $settings.holdMinutes) {
                        ForEach([10, 15, 20, 30], id: \.self) { Text("\($0) min").tag($0) }
                    }
                }
                Text("An agent's “finished” bubble waits and shows together with the others, or as soon as the task is paused or done. The menu bar icon still turns blue. Permission requests always show at once.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Panel") {
                Toggle("Water (panel, menu bar and reminders)", isOn: $settings.showWater)
                Toggle("Read later (panel and daily reminder)", isOn: $settings.showReading)
                Text("Turn these off if you only want Orbi for your AI agents.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if settings.showWater {
                Section("Water") {
                    Stepper("Daily goal: \(settings.waterGoal) glasses", value: $settings.waterGoal, in: 1...20)
                    Stepper("Glass size: \(settings.glassSizeMl) ml", value: $settings.glassSizeMl, in: 100...1000, step: 50)
                }

                Section("Water & break reminders") {
                    Toggle("Remind me", isOn: $settings.remindersEnabled)
                    Picker("Every", selection: $settings.reminderIntervalMinutes) {
                        ForEach(Self.intervals, id: \.self) { Text("\($0) minutes").tag($0) }
                    }
                    DatePicker("Workday starts", selection: time(\.workStartMinutes), displayedComponents: .hourAndMinute)
                    DatePicker("Workday ends", selection: time(\.workEndMinutes), displayedComponents: .hourAndMinute)
                    Toggle("Also on weekends", isOn: $settings.includeWeekends)
                    if settings.workEndMinutes <= settings.workStartMinutes {
                        Label("The workday must end after it starts.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                    Text("Reminders only come during working hours and wait until a calendar event is over.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            if settings.showReading {
                Section("Read later") {
                    Toggle("Daily reminder", isOn: $settings.readingNudgeEnabled)
                    DatePicker("At", selection: time(\.readingNudgeMinutes), displayedComponents: .hourAndMinute)
                        .disabled(!settings.readingNudgeEnabled)
                    Text("At most once a day, only if something is waiting.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Permissions") {
                LabeledContent("Calendar", value: calendarStatus)
                LabeledContent("Notifications", value: notificationStatus)
                if notifications.authorization == .denied {
                    Button("Open Notification Settings…") { notifications.openSystemSettings() }
                }
            }

            Section("General") {
                Picker("Language", selection: $settings.appLanguage) {
                    Text(verbatim: "English").tag(AppLanguage.english)
                    Text(verbatim: "Türkçe").tag(AppLanguage.turkish)
                    Text("Same as macOS").tag(AppLanguage.system)
                }
                if let launched = AppLanguage.atLaunch, settings.appLanguage != launched {
                    HStack {
                        Text("Takes effect after a restart.").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Restart Orbi") { AppRelauncher.relaunch() }
                    }
                }
                Toggle("Launch at login", isOn: Binding(
                    get: { loginItems.isEnabled },
                    set: { loginItems.setEnabled($0) }
                ))
            }

            #if DEBUG
            Section("Debug") {
                Button("Send test reminder now") { reminders.fireNowForTesting() }
                Text("If a calendar event is happening now, this defers instead — same as the real reminder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            #endif
        }
        .formStyle(.grouped)
        // Fixed height: the grouped Form scrolls inside it. Sized to content, the window grew past the screen.
        .frame(width: 440, height: 640)
        .fixedSize(horizontal: false, vertical: true)
        .task { await notifications.refreshAuthorization() }
        .onAppear { agents.refresh() }
    }

    /// Bridges "minutes from midnight" settings to a DatePicker.
    private func time(_ keyPath: ReferenceWritableKeyPath<AppSettings, Int>) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(byAdding: .minute, value: settings[keyPath: keyPath],
                                      to: Calendar.current.startOfDay(for: .now)) ?? .now
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                settings[keyPath: keyPath] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }

    private func statusText(_ kind: AgentKind) -> String {
        switch agents.status(kind) {
        case .connected: String(localized: "Connected ✓")
        case .outdated: String(localized: "Needs update")
        case .notConnected: String(localized: "Not connected")
        }
    }

    private func copy(_ text: String, as key: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = key
    }

    private var calendarStatus: String {
        switch calendar.access {
        case .granted: String(localized: "Allowed")
        case .denied: String(localized: "Not allowed (System Settings → Privacy → Calendars)")
        case .notDetermined: String(localized: "Not asked yet")
        }
    }

    private var notificationStatus: String {
        switch notifications.authorization {
        case .allowed: String(localized: "Allowed")
        case .denied: String(localized: "Off")
        case .unknown: String(localized: "Not asked yet")
        }
    }
}
