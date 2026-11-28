import Foundation

/// Today as a short standup note, copied from the panel:
///
///     Thu 27 Nov
///     Agents: 2h 11m · 58 turns
///     • Orbi (45m): Added the tasks-waiting bubble…
///     Done: Write docs, Review PR
///     Next: Share the guide, OSF pre-registration
enum DailyReport {
    struct Input: Sendable {
        var date: Date
        var stats: AgentDayStats
        /// Today's finished turns, newest first: (project, the agent's last message).
        var finished: [(project: String, message: String)]
        var done: [String]
        var next: [String]
    }

    static func text(_ input: Input, calendar: Calendar = .current, locale: Locale = .current) -> String {
        var lines: [String] = [input.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale))]
        let s = input.stats
        if s.turns > 0 {
            var head = String(localized: "Agents: ")
            if s.seconds >= 60 { head += DurationText.minutes(DurationText.floorMinutes(s.seconds)) + " · " }
            head += s.turns == 1 ? String(localized: "1 turn") : String(localized: "\(s.turns) turns")
            lines.append(head)
            // Most agent time first; projects without timing keep their order at the end.
            let seconds = s.projectSeconds ?? [:]
            let projects = s.projects.enumerated()
                .sorted { (-(seconds[$0.element] ?? 0), $0.offset) < (-(seconds[$1.element] ?? 0), $1.offset) }
                .map(\.element)
            for project in projects {
                var line = "• \(project)"
                if let sec = seconds[project], sec >= 60 { line += " (\(DurationText.minutes(sec / 60)))" }
                if let last = input.finished.first(where: { $0.project == project })?.message, let gist = gist(last) {
                    line += ": " + gist
                }
                lines.append(line)
            }
        }
        if !input.done.isEmpty { lines.append(String(localized: "Done: ") + input.done.joined(separator: ", ")) }
        if !input.next.isEmpty { lines.append(String(localized: "Next: ") + input.next.joined(separator: ", ")) }
        if lines.count == 1 { lines.append(String(localized: "Nothing logged yet.")) }
        return lines.joined(separator: "\n")
    }

    /// First sentence(s) of a message's first line, without Markdown, at most ~110 characters.
    static func gist(_ message: String) -> String? {
        let plain = message.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        guard let firstLine = plain.split(whereSeparator: \.isNewline)
            .map({ $0.trimmingCharacters(in: CharacterSet(charactersIn: "#-* ").union(.whitespaces)) })
            .first(where: { !$0.isEmpty }) else { return nil }
        // Whole sentences until it says something: "Done." alone doesn't.
        var sentence = ""
        var rest = Substring(firstLine)
        while sentence.count < 40, !rest.isEmpty {
            if let end = rest.range(of: ". ") {
                sentence += (sentence.isEmpty ? "" : " ") + rest[..<end.lowerBound] + "."
                rest = rest[end.upperBound...]
            } else {
                sentence += (sentence.isEmpty ? "" : " ") + rest
                rest = ""
            }
        }
        return sentence.count > 110 ? String(sentence.prefix(109)) + "…" : sentence
    }
}
