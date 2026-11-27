import Foundation
import Testing
@testable import Orbi

struct DailyReportTests {
    @Test func standupNote() {
        var stats = AgentDayStats()
        stats.seconds = 7860; stats.turns = 58
        stats.projects = ["web", "Orbi", "amblyopia"]
        stats.projectSeconds = ["Orbi": 2700, "amblyopia": 4200]
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Istanbul")!  // valid fixed identifier
        let date = cal.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 18))!
        let input = DailyReport.Input(
            date: date, stats: stats,
            finished: [("Orbi", "**Done.** Added the bubble. More text here."), ("Orbi", "older"),
                       ("amblyopia", "## All 760 tests pass\nDetails")],
            done: ["Write docs"], next: ["Share guide", "OSF"])
        let text = DailyReport.text(input, calendar: cal, locale: Locale(identifier: "en_US"))
        let lines = text.components(separatedBy: "\n")
        #expect(lines.count == 7)
        #expect(lines[1] == "Agents: 2h 11m · 58 turns")
        #expect(lines[2] == "• amblyopia (1h 10m): All 760 tests pass")
        #expect(lines[3] == "• Orbi (45m): Done. Added the bubble. More text here.")
        #expect(lines[4] == "• web")
        #expect(lines[5] == "Done: Write docs")
        #expect(lines[6] == "Next: Share guide, OSF")
    }

    @Test func emptyDay() {
        let text = DailyReport.text(.init(date: .now, stats: AgentDayStats(), finished: [], done: [], next: []))
        #expect(text.hasSuffix("Nothing logged yet."))
    }
}
