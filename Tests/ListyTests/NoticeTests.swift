import Testing
import UserNotifications
@testable import Listy

extension ListyUnitTests {
    /// What a press on a notice does, for each of its buttons. (macOS shows the notice, and nothing can press it for a test: this
    /// is all that's Listy's own about it, up to what your tasks and the timer do then, which has tests of its own.)
    @MainActor
    struct NoticeTests {
        private let task = ["task": "a"]

        @Test func testEachButtonAnswersForItsTask() {
            #expect(Notice.answer("done", task) == .done("a"))
            #expect(Notice.answer("later", task) == .later("a"))
            #expect(Notice.answer("timer", task) == .timer("a"))
            #expect(Notice.answer("again", task) == .again("a"))
            // (The timer can be on nothing in particular. The others are always about a task.)
            #expect(Notice.answer("again", [:]) == .again(nil))
            for button in ["done", "later", "timer"] { #expect(Notice.answer(button, [:]) == .nothing, "\(button)") }
        }

        /// A click on the notice itself opens what it's about.
        @Test func testAClickOpensWhatItsAbout() {
            let click = UNNotificationDefaultActionIdentifier
            #expect(Notice.answer(click, task) == .card("a"))
            #expect(Notice.answer(click, [:]) == .window)
            #expect(Notice.answer(click, ["tab": "report"]) == .page(.report))
            #expect(Notice.answer(click, ["tab": "prep", "task": "a"]) == .prep("a"))
            #expect(Notice.answer(click, ["tab": "cook"]) == .clock)
            #expect(Notice.answer(click, ["tab": "cook", "task": "a"]) == .card("a"))
        }

        /// Closing one does nothing, and neither does a button that only another version has.
        @Test func testClosingItDoesNothing() {
            #expect(Notice.answer(UNNotificationDismissActionIdentifier, task) == .nothing)
            #expect(Notice.answer("snooze", task) == .nothing)
        }

        @Test func testEveryKindHasItsButtons() {
            #expect(Notice.buttons(Notice.task) == [.done, .later, .timer])
            #expect(Notice.buttons(Notice.taskRound) == [.done, .again])
            #expect(Notice.buttons(Notice.round) == [.again])
            #expect(Notice.buttons("another") == [])
        }

        @Test func testOnlyPlainWordsAreTaken() {
            #expect(Notice.words(["task": "a", "tab": 3, 7: "b"]) == ["task": "a"])
        }
    }
}
