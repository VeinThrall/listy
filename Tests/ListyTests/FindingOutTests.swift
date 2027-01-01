import AppKit
import Combine
import SwiftUI
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Finding out, not to keep: which cards make SwiftUI and Listy change their window in turns.
    @MainActor
    struct FindingOutTests {
        struct Dice: RandomNumberGenerator {
            var state: UInt64
            mutating func next() -> UInt64 {
                state &+= 0x9E3779B97F4A7C15
                var z = state
                z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
                z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
                return z ^ (z >> 31)
            }
        }

        @Test(arguments: [1, 2, 3]) func testRandomCards(seed: Int) async throws {
            var dice = Dice(state: UInt64(seed))
            let hunt = DeskHuntTests()
            let desk = try DeskHuntTests.Desk(.off, tasks: (1...3).map { hunt.task(Array(repeating: "My task \($0)", count: $0 * 6).joined(separator: " ")) })
            defer { desk.clear() }
            let app = AppModel.shared
            let was = (app.engine, app.completions, app.store, app.cook)
            defer { (app.engine, app.completions, app.store, app.cook) = was }
            (app.engine, app.completions, app.store, app.cook) = (desk.engine, desk.done, desk.store, desk.cook)
            let details = ["School calendar", "Economics and market structures, section B12, second term of the school year 2026 to 2027", String(repeating: "A very long name of a calendar ", count: 5)]
            desk.engine.loadDemo(dated: (1...5).map { n in
                var e = SourceEntry(id: "x\(n)", source: .apple, title: Array(repeating: "Discussion: Market structures", count: n).joined(separator: ", "), start: Date().addingTimeInterval(Double(n) * 50_000))
                e.course = "FDNECON"; e.kind = "Discussion"; e.detail = details[n % 3]
                if n % 2 == 0 { e.note = Array(repeating: "Read chapters 5 and 6 and bring a calculator.", count: n).joined(separator: " ") }
                return e
            })
            desk.kitchen.recompute()
            await hunt.wait(0.3)
            TaskCard.shared.start(wrap: { desk.wrap($0) })
            defer { TaskCard.shared.stop() }
            let screen = DeskWindows.screen
            let words = "Print two copies, bring the consent forms and ask Ana for the numbers of last year. "
            var worst: [(Int, String)] = [], tallOnes = 0
            func change(_ g: DeadlineGroup, _ what: inout [String]) {
                switch Int.random(in: 0..<8, using: &dice) {
                case 0, 1: desk.done.addStep(g, "Part of the report"); what.append("step")
                case 2: desk.done.setNote(g, String(repeating: words, count: Int.random(in: 0...6, using: &dice))); what.append("note")
                case 3: app.focus(on: g); what.append("timer")
                case 4: desk.cook.reset(); what.append("no timer")
                case 5: desk.store.config.railLook = RailLook.allCases.randomElement(using: &dice)!; what.append("look \(desk.store.config.railLook)")
                case 6: desk.done.toggle(g, cal: desk.store.calendar); what.append("done")
                default: what.append("-")
                }
            }
            for n in 1...150 {
                let all = desk.engine.groups
                let g = all.randomElement(using: &dice)!
                var what: [String] = []
                for _ in 0..<Int.random(in: 0...9, using: &dice) { change(g, &what) }
                if desk.done.steps(g).count > 22 { for s in desk.done.steps(g).dropFirst(8) { desk.done.removeStep(g, s.id) } }
                if desk.done.isDone(g), Bool.random(using: &dice) { desk.done.undo(g.taskKey) }
                let at = NSPoint(x: CGFloat.random(in: screen.minX...screen.maxX, using: &dice), y: CGFloat.random(in: screen.minY...screen.maxY, using: &dice))
                let words = "card \(seed).\(n) “\(g.title.prefix(30))” \(desk.store.config.railLook) steps \(desk.done.steps(g).count) note \(desk.done.note(g)?.count ?? 0) timer \(desk.cook.ticketKey == g.taskKey) at \(at) \(what.suffix(3))"
                print(words)
                TaskCard.shared.open(g.taskKey, at: at)
                guard let w = NSApp.windows.first(where: { $0 is CardPanel && $0.isVisible }) else { continue }
                var sizes: [String] = ["\(Int(w.frame.width))x\(Int(w.frame.height))"]
                let watch = NotificationCenter.default.publisher(for: NSWindow.didResizeNotification, object: w).sink { _ in sizes.append("\(Int(w.frame.width))x\(Int(w.frame.height))") }
                var later: [String] = []
                await hunt.wait(Double.random(in: 0.02...0.4, using: &dice))
                change(g, &later)
                await hunt.wait(Double.random(in: 0.02...0.3, using: &dice))
                change(g, &later)
                await hunt.wait(0.25)
                watch.cancel()
                if sizes.count > 1 { tallOnes += 1 }
                if sizes.count > 2 || sizes.last?.hasPrefix("364x") != true { worst.append((sizes.count, "\(words) then \(later): \(sizes.count) sizes \(sizes.prefix(12).joined(separator: " "))")) }
            }
            worst.sort { $0.0 > $1.0 }
            Issue.record("seed \(seed): \(tallOnes) of 150 changed size, \(worst.count) more than once")
            for (_, line) in worst.prefix(14) { Issue.record(Comment(rawValue: line)) }
        }
    }
}
