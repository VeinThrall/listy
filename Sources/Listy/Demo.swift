import AppKit
import Foundation

/// `--demo`: the app with sample classes and tasks, for previews and the release checks.
/// It reads no calendars and keeps everything in a throwaway folder and a separate settings file.
enum Demo {
    static var isOn: Bool { CommandLine.arguments.contains("--demo") }

    /// The value after a flag, like `--demo-page prep`. Only with sample data: without `--demo` there are no flags.
    static func argument(_ flag: String, in args: [String] = CommandLine.arguments) -> String? {
        guard args.contains("--demo"), let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// Slow motion, for looking closely at how things move (`--demo-slow 8`): 1 is as fast as always.
    static let slow: Double = isOn ? max(1, min(20, argument("--demo-slow").flatMap(Double.init) ?? 1)) : 1

    static let defaults: UserDefaults = UserDefaults(suiteName: "local.listy.demo") ?? .standard

    /// Screenshot helpers: open the New Task sheet or Settings a moment after the window appears.
    /// Demo mode only: notes what happened (for example the spike burning) in a small log the Mac checks can read.
    static func log(_ event: String) {
        guard CommandLine.arguments.contains("--demo") else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("listy-demo-events.log")
        let line = Data((event + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(line)
            try? h.close()
        } else {
            try? line.write(to: url)
        }
    }

    static func at(_ event: String) { log(String(format: "%.3f ", ProcessInfo.processInfo.systemUptime) + event) }
    nonisolated(unsafe) static var beat = 0.0
    @MainActor static func clicks() {
        let t = Timer(timeInterval: 0.01, repeats: true) { _ in
            let now = ProcessInfo.processInfo.systemUptime
            if beat > 0, now - beat > 0.05 { at("   busy for \(Int((now - beat) * 1000)) ms") }
            beat = now
        }
        RunLoop.main.add(t, forMode: .common)
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { e in
            MainActor.assumeIsolated {
                let hit = e.window?.contentView?.hitTest(e.locationInWindow)
                at(String(format: "%@ %@ sent %.3f at %.0f,%.0f in “%@” key %@ on %@", e.type == .leftMouseDown ? "DOWN" : "UP", "\(e.clickCount)", e.timestamp,
                          e.locationInWindow.x, e.locationInWindow.y, e.window?.title ?? "none", e.window?.isKeyWindow == true ? "yes" : "no", hit.map { String(describing: type(of: $0)) } ?? "nothing"))
            }
            return e
        }
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { e in
            MainActor.assumeIsolated { at("ELSEWHERE \(e.type == .leftMouseDown ? "down" : "up") \(NSEvent.mouseLocation)") }
        }
    }

    @MainActor static func afterLaunch() {
        clicks()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            // `--demo-wait 8`: time to get ready before anything moves.
            if let more = argument("--demo-wait").flatMap(Double.init) { try? await Task.sleep(nanoseconds: UInt64(max(0, min(60, more)) * 1_000_000_000)) }
            // Screenshots of the window at another size: `--demo-size 1700x1000`.
            if let size = argument("--demo-size")?.split(separator: "x").compactMap({ Double($0) }), size.count == 2, let w = OwnWindows.shared.main {
                w.setContentSize(NSSize(width: size[0], height: size[1]))
                w.center()
            }
            if CommandLine.arguments.contains("--demo-newtask") {
                NotificationCenter.default.post(name: .listyNewTask, object: nil)
                // "More" is pressed once the sheet is there: it grows, and nothing of it is cut off.
                if CommandLine.arguments.contains("--demo-more") {
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    NotificationCenter.default.post(name: .listyDemoMore, object: nil)
                }
            }
            // Screenshots of a room opening over the page (`--demo-open-room pastry`, with `--demo-slow` to catch it halfway).
            if let look = argument("--demo-open-room").flatMap(RailLook.init(rawValue:)), let store = AppModel.shared.store {
                RoomChange.shared.go(to: look, in: store)
            }
            // Screenshots of the spike: press Done on the next ticket a few times, like a person would.
            if let n = argument("--demo-serve").flatMap(Int.init), n > 0 {
                for _ in 0..<min(n, 12) {
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    NotificationCenter.default.post(name: .listyDemoServe, object: nil)
                }
            }
            // Screenshots of the desktop: put the main window away so the task notes show.
            if CommandLine.arguments.contains("--demo-desk-only") {
                for w in NSApp.windows where !(w is NotePanel) && w.frame.width > 600 { w.orderOut(nil) }
            }
            // Screenshots of writing: the first desktop note or rail ticket opens for writing, as if clicked.
            if CommandLine.arguments.contains("--demo-write") {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                NotificationCenter.default.post(name: .listyDemoWrite, object: nil)
            }
            // Screenshots of Done: the first sticky note burns, or the first ticket on the rail flies to the spike.
            if CommandLine.arguments.contains("--demo-finish") {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                NotificationCenter.default.post(name: .listyDemoFinish, object: nil)
                // Checks of Undo: press Undo on the slip that comes up after Done, like a person would.
                if CommandLine.arguments.contains("--demo-undo") {
                    try? await Task.sleep(nanoseconds: 4_500_000_000)
                    DeskUndo.shared.undoNow()
                    log("undo pressed")
                }
            }
            // The receipt printer: PRINT, rip it off, spike it, like a person would.
            if CommandLine.arguments.contains("--demo-print") {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                AppModel.shared.receipts?.printReceipt()
            }
            if CommandLine.arguments.contains("--demo-tear") {
                // (Printing takes about two seconds.)
                try? await Task.sleep(nanoseconds: 2_700_000_000)
                PrinterWindows.shared?.demoTear()
            }
            if CommandLine.arguments.contains("--demo-spike-receipt") {
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                PrinterWindows.shared?.demoSpike()
            }
            // Release checks: every stage of a burn (or of paper being carried) at once, for one screenshot.
            if CommandLine.arguments.contains("--demo-burn-sheet") { BurnFrames.show() }
            if CommandLine.arguments.contains("--demo-burn-pile") { BurnFrames.showPile() }
            if CommandLine.arguments.contains("--demo-paper-sheet") { PaperFrames.show() }
            if CommandLine.arguments.contains("--demo-crumple-sheet") { PaperFrames.showCrumpling() }
            // Rip the receipt off and carry it around, or carry the first sticky note, with a pretend hand.
            if CommandLine.arguments.contains("--demo-carry-receipt") {
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                PrinterWindows.shared?.demoCarry()
            }
            if CommandLine.arguments.contains("--demo-carry-note") {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                NotificationCenter.default.post(name: .listyDemoCarry, object: nil)
            }
            if CommandLine.arguments.contains("--demo-stretch-rail") {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                NotificationCenter.default.post(name: .listyDemoStretch, object: nil)
            }
            if CommandLine.arguments.contains("--demo-burn-receipt") {
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                PrinterWindows.shared?.demoBurn()
            }
            if argument("--demo-settings") != nil, let appMenu = NSApp.mainMenu?.items.first?.submenu,
               let i = appMenu.items.firstIndex(where: { $0.title.hasPrefix("Settings") || $0.title.hasPrefix("Preferences") }) {
                appMenu.performActionForItem(at: i)
            }
        }
    }

    static func prepareFolder() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ListyDemo-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var config: Config {
        var c = Config()
        c.onboardingDone = !CommandLine.arguments.contains("--demo-onboarding")
        c.appleEnabled = true
        c.overviewRange = .week
        c.taskNotesOnDesktop = CommandLine.arguments.contains("--demo-desk")
        if let v = argument("--demo-tasks-view"), let view = TasksView(rawValue: v) { c.tasksView = view }
        if let v = argument("--demo-desk-view"), let view = TasksView(rawValue: v) { c.deskView = view }
        if let s = argument("--demo-notes-style"), let style = NotesStyle(rawValue: s) { c.notesStyle = style }
        if let n = argument("--demo-desk-count").flatMap(Int.init) { c.deskNoteCount = n }
        if let l = argument("--demo-rail-look"), let look = RailLook(rawValue: l) { c.railLook = look }
        if let w = argument("--demo-tape"), let way = TapeWay(rawValue: w) { c.tapeWay = way }
        c.deskPrinter = CommandLine.arguments.contains("--demo-printer")
        if let a = argument("--demo-appearance"), let mode = AppearanceMode(rawValue: a) { c.appearance = mode }
        if let sch = argument("--demo-school"), let t = SchoolTheme(rawValue: sch) { c.school = t }
        return c
    }

    static func at(_ days: Double, hour: Int, minute: Int = 0, cal: Calendar, now: Date = Date()) -> Date {
        let day = cal.date(byAdding: .day, value: Int(days), to: cal.startOfDay(for: now)) ?? now
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    static func entry(_ id: String, _ title: String, _ course: String, _ kind: String, _ start: Date,
                      allDay: Bool = false, note: String? = nil) -> SourceEntry {
        var e = SourceEntry(id: "demo:\(id)", source: .apple, title: title, start: start)
        e.course = course
        e.kind = kind
        e.allDay = allDay
        e.detail = "School calendar"
        e.note = note
        return e
    }

    /// Sticky notes on the Today board (each is a task on the rail too).
    static func board(cal: Calendar, now: Date = Date()) -> [ManualTask] {
        func note(_ id: String, _ title: String, _ text: String?, _ x: Double, _ y: Double, _ look: Int, due: Date? = nil) -> ManualTask {
            var t = ManualTask(id: "manual:demo-\(id)", due: due ?? now)
            t.title = title
            t.note = text
            t.kind = "To-do"
            t.noDueDate = due == nil
            t.board = BoardSpot(x: x, y: y, paper: BoardLayout.papers[look], tilt: BoardLayout.tilts[look])
            return t
        }
        return [
            note("waiver", "Print NSTP waiver", "Bring it to Tuesday's class", 0.11, 0.3, 0),
            note("email", "Email Ms. Reyes", "Ask what the FDNACCT quiz covers", 0.33, 0.68, 2, due: at(1, hour: 18, cal: cal, now: now)),
            note("cards", "Buy index cards", nil, 0.56, 0.3, 3),
            note("call", "Group call for FDNMANP", "Split the case study parts", 0.8, 0.64, 1, due: at(2, hour: 20, cal: cal, now: now)),
        ]
    }

    /// Done tickets already on the spike. `--demo-spike 6` puts six there, so the next Done lights the lighter.
    static func spike(now: Date, _ many: Int? = nil) -> [SpikeSlip] {
        let titles = [("Reading log 3", "FDNECON"), ("Problem set 2", "FDNACCT"), ("Reflection paper", "NSTP101"),
                      ("Discussion post", "FDNBUSM"), ("Lab worksheet", "FDNMANP"), ("Peer review", "FDNECON"),
                      ("Case notes", "FDNMANP")]
        let n = min(titles.count, max(0, many ?? argument("--demo-spike").flatMap(Int.init) ?? 3))
        return titles.prefix(n).enumerated().map { i, t in
            SpikeSlip(id: "demo-spike-\(i)", title: t.0, course: t.1, kind: i % 2 == 0 ? "Assignment" : "Quiz",
                      at: now.addingTimeInterval(Double(i - n) * 3600), angle: [-6, 4, -2, 7, -5, 3, -8][i])
        }
    }

    static func dated(cal: Calendar) -> [SourceEntry] {
        [
            entry("1", "Reflection Journal: Week 10", "FDNECON", "Assignment", at(0, hour: 23, minute: 59, cal: cal)),
            entry("2", "Business Case Analysis", "FDNBUSM", "Assignment", at(1, hour: 23, minute: 59, cal: cal)),
            entry("3", "Quiz 4: Ratio Analysis", "FDNACCT", "Quiz", at(2, hour: 15, cal: cal),
                  note: "Coverage: Chapters 5 and 6, including the ratio analysis exercises from Week 9.\nBring a calculator.\n"
                      + "[Week 9 class, ratio analysis] (https://dlsu.zoom.us/rec/share/demo)\n"
                      + "[Solving liquidity ratios, step by step] (https://www.youtube.com/watch?v=demo)"),
            entry("4", "Data Privacy Notice form", "NSTP101", "Deadline", at(3, hour: 17, cal: cal)),
            entry("5", "Group case presentation", "FDNMANP", "Assignment", at(4, hour: 10, cal: cal)),
            entry("6", "Discussion: Market structures", "FDNECON", "Discussion", at(5, hour: 23, minute: 59, cal: cal)),
            entry("7", "Midterm Exam", "FDNMANP", "Exam", at(6, hour: 9, cal: cal),
                  note: "It covers Modules 1 to 4: planning, organizing, leading and controlling.\nIt is a 60-item multiple choice exam."),
            entry("8", "Peer evaluation form", "FDNECON", "Assignment", at(-1, hour: 21, cal: cal)),
            entry("9", "Final Exam", "FDNACCT", "Exam", at(20, hour: 8, cal: cal)),
            entry("10", "Org general assembly", "", "Event", at(1, hour: 16, cal: cal)),
            entry("11", "Rizal Day", "", "Holiday", at(8, hour: 0, cal: cal), allDay: true)
        ].map { e in
            var e = e
            if e.course == "" { e.course = nil }
            return e
        }
    }
}
