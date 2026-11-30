import Foundation
import SwiftData
import Testing
@testable import Orbi

/// Agent wait time, split tasks, and replies that go through the terminal.
@MainActor
struct FocusFeaturesTests {
    // MARK: - Waiting for you

    @Test func finishedTurnCountsUntilTheNextPrompt() {
        let clock = TestClock(Date(timeIntervalSince1970: 1_795_000_000))
        let store = AgentLogStore(fileURL: nil, now: { clock.now })
        store.start(AgentContext(session: "claude-a", agent: "Claude", project: "api", app: "com.apple.Terminal"))
        clock.advance(minutes: 5)
        store.finishTurn(AgentContext(session: "claude-a"))
        // The project and app carry over from the running session.
        #expect(store.idle.map(\.project) == ["api"])
        #expect(store.idle.first?.app == "com.apple.Terminal")
        clock.advance(minutes: 12)
        store.start(AgentContext(session: "claude-a"))
        #expect(store.idle.isEmpty)
        #expect(store.today.waitSeconds == 12 * 60)
    }

    @Test func doneAndLongBreaksDontCount() {
        let clock = TestClock(Date(timeIntervalSince1970: 1_795_000_000))
        let store = AgentLogStore(fileURL: nil, now: { clock.now })
        store.finishTurn(AgentContext(session: "a"))
        clock.advance(minutes: 10)
        store.dropIdle(session: "a")  // Done on its bubble
        store.start(AgentContext(session: "a"))
        store.finishTurn(AgentContext(session: "b"))
        clock.advance(minutes: 150)  // away longer than maxCountedWait
        store.start(AgentContext(session: "b"))
        #expect(store.today.waitSeconds == nil)
    }

    @Test func permissionWaitCountsUntilAnswered() {
        let clock = TestClock(Date(timeIntervalSince1970: 1_795_000_000))
        let store = AgentLogStore(fileURL: nil, now: { clock.now })
        store.add(AgentEvent(id: "p", date: clock.now, kind: .permission, title: "t"))
        store.askOpened("p", permission: true)
        clock.advance(minutes: 3)
        store.setOutcome(id: "p", .allowed)
        store.setOutcome(id: "p", .elsewhere)  // the hook's cancel afterwards adds nothing
        #expect(store.today.waitSeconds == 180)
        var week = AgentDayStats()
        week.add(store.today)
        week.add(store.today)
        #expect(week.waitSeconds == 360)
    }

    @Test func idleIsLongestWaitingFirstAndOncePerSession() {
        let clock = TestClock(Date(timeIntervalSince1970: 1_795_000_000))
        let store = AgentLogStore(fileURL: nil, now: { clock.now })
        store.finishTurn(AgentContext(session: "a"))
        clock.advance(minutes: 1)
        store.finishTurn(AgentContext(session: "b"))
        clock.advance(minutes: 1)
        store.finishTurn(AgentContext(session: "a"))  // a's newer turn: back of the line
        #expect(store.idle.map(\.session) == ["b", "a"])
    }

    // MARK: - Held replies

    @Test func heldCountClearsItsTime() {
        let store = AgentLogStore(fileURL: nil)
        let when = Date(timeIntervalSince1970: 1_795_000_000)
        store.setHeld(count: 2, until: when)
        #expect(store.heldReplies == 2 && store.heldUntil == when)
        store.setHeld(count: 0, until: when)
        #expect(store.heldUntil == nil)
    }

    // MARK: - Split

    func makeTaskStore(_ clock: TestClock) -> (TaskStore, Calendar) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Istanbul")!  // fixed, valid identifier
        let store = TaskStore(context: AppEnvironment.makeInMemoryContainer().mainContext,
                              now: { clock.now }, calendar: cal, live: false)
        return (store, cal)
    }

    @Test func splitReplacesTheTaskInPlace() throws {
        let clock = TestClock(Date(timeIntervalSince1970: 1_795_000_000))
        let (store, _) = makeTaskStore(clock)
        _ = store.add(title: "First")
        let big = try #require(store.add(title: "Big one", estimatedMinutes: 180, project: "api"))
        _ = store.add(title: "Last")
        #expect(store.split(title: "big ONE", into: [TaskStep(title: "Outline", minutes: 25),
                                                    TaskStep(title: "Draft", minutes: nil)]))
        #expect(store.openTasks.map(\.title) == ["First", "Outline", "Draft", "Last"])
        #expect(store.openTasks[1].project == "api" && store.openTasks[1].estimatedMinutes == 25)
        #expect(store.openTasks[2].estimatedMinutes == nil)
        #expect(!store.openTasks.contains { $0.id == big.id })
        // Running or missing tasks aren't split.
        store.start(store.openTasks[0])
        #expect(!store.split(store.openTasks[0], into: [TaskStep(title: "x"), TaskStep(title: "y")]))
        #expect(!store.split(title: "Nope", into: [TaskStep(title: "x"), TaskStep(title: "y")]))
    }

    @Test func daysOnList() throws {
        let clock = TestClock(Date(timeIntervalSince1970: 1_795_000_000))
        let (store, _) = makeTaskStore(clock)
        let task = try #require(store.add(title: "Old"))
        #expect(store.daysOnList(task) == 0)
        clock.advance(minutes: 3 * 24 * 60)
        store.refresh()
        #expect(store.daysOnList(task) == 3)
    }

    @Test func splitRoute() throws {
        let url = URL(string: "orbi://task/split?title=Big%20one&steps=Outline%7C25%0ADraft%0A%20%0AReview%7C10")!
        #expect(try URLRouter.parse(url).get() == .taskSplit(title: "Big one", steps: [
            TaskStep(title: "Outline", minutes: 25), TaskStep(title: "Draft"), TaskStep(title: "Review", minutes: 10)]))
        for bad in ["orbi://task/split?title=A&steps=Only%20one",
                    "orbi://task/split?title=A&steps=x%7C0%0Ay",
                    "orbi://task/split?steps=x%0Ay"] {
            #expect((try? URLRouter.parse(URL(string: bad)!).get()) == nil, "\(bad)")
        }
    }

    // MARK: - Terminal replies

    @Test func riskyStepRepliesGoThroughTheTerminal() {
        let msg = "Ready to ship.\n\"Push et\" dersen gönderirim. Push edeyim mi?"
        let replies = QuickReplies.suggest(lastMessage: msg, presets: [], turkish: true)
        #expect(replies.prefix(3) == ["Push et", "Evet.", "Hayır."])
        #expect(QuickReplies.terminalReplies(lastMessage: msg, among: replies) == ["Push et", "Evet."])
        // Not risky: everything goes straight back.
        let calm = "Tests pass. Devam edeyim mi?"
        #expect(QuickReplies.terminalReplies(lastMessage: calm, among: QuickReplies.suggest(lastMessage: calm, presets: [], turkish: true)).isEmpty)
    }
}
