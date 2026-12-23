import AppKit
import Foundation

/// `--demo`: the app with sample classes and tasks, for previews and the release checks.
/// It reads no accounts and keeps everything in a throwaway folder and a separate settings file.
enum Demo {
    static var isOn: Bool { CommandLine.arguments.contains("--demo") }

    /// The value after a flag, like `--demo-page prep`.
    static func argument(_ flag: String) -> String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// Slow motion, for looking closely at how things move (`--demo-slow 8`): 1 is as fast as always.
    static let slow: Double = isOn ? max(1, min(20, argument("--demo-slow").flatMap(Double.init) ?? 1)) : 1

    static let defaults: UserDefaults = UserDefaults(suiteName: "local.listy.demo") ?? .standard

    /// Screenshot helpers: open the New Task sheet or Settings a moment after the window appears.
    /// Demo mode only: notes what happened (for example the spike burning) in a small log the Mac checks can read.
    /// Temporary: an event with the time since Listy started.
    static func trace(_ event: String) {
        log(String(format: "%.2f ", ProcessInfo.processInfo.systemUptime - began) + event)
    }
    private static let began = ProcessInfo.processInfo.systemUptime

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

    @MainActor static func afterLaunch() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            // `--demo-wait 8`: time to get ready before anything moves.
            if let more = argument("--demo-wait").flatMap(Double.init) { try? await Task.sleep(nanoseconds: UInt64(max(0, min(60, more)) * 1_000_000_000)) }
            if CommandLine.arguments.contains("--demo-newtask") {
                NotificationCenter.default.post(name: .animoNewTask, object: nil)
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
            if argument("--demo-settings") != nil {
                let items = NSApp.mainMenu?.items.first?.submenu?.items ?? []
                log("app menu: " + items.map { "[\($0.title)|\($0.isEnabled)|\($0.action.map(NSStringFromSelector) ?? "-")]" }.joined())
                log("active \(NSApp.isActive) key \(NSApp.keyWindow?.title ?? "-") policy \(NSApp.activationPolicy().rawValue) way \(AppModel.shared.openSettings != nil)")
                if argument("--demo-settings-by") == "app" {
                    AppModel.shared.settings()
                } else if let appMenu = NSApp.mainMenu?.items.first?.submenu,
                          let i = appMenu.items.firstIndex(where: { $0.title.hasPrefix("Settings") || $0.title.hasPrefix("Preferences") }) {
                    appMenu.performActionForItem(at: i)
                }
                trace("asked for Settings")
                for wait in [0.1, 0.5, 1, 2, 4] {
                    runAfter(wait) { trace("after \(wait): in \(NSApp.keyWindow?.title ?? "-")") }
                }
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
        c.canvasEnabled = true
        c.canvasMode = .signIn
        c.appleEnabled = true
        c.overviewRange = .week
        c.notesOnDesktop = CommandLine.arguments.contains("--demo-notes")
        c.taskNotesOnDesktop = CommandLine.arguments.contains("--demo-desk")
        if let v = argument("--demo-tasks-view"), let view = TasksView(rawValue: v) { c.tasksView = view }
        if let h = argument("--demo-hide-course") { c.hiddenCourses = [h] }
        if let v = argument("--demo-desk-view"), let view = TasksView(rawValue: v) { c.deskView = view }
        if let n = argument("--demo-desk-count").flatMap(Int.init) { c.deskNoteCount = n }
        if let l = argument("--demo-rail-look"), let look = RailLook(rawValue: l) { c.railLook = look }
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
                      source: SourceKind = .canvas, allDay: Bool = false, link: String? = nil) -> SourceEntry {
        var e = SourceEntry(id: "demo:\(id)", source: source, title: title, start: start)
        e.course = course
        e.kind = kind
        e.allDay = allDay
        e.detail = source == .canvas ? "AnimoSpace" : source.label
        if let link {
            e.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/" + link)
            e.webURL = e.canvasURL
        }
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
    static func spike(now: Date) -> [SpikeSlip] {
        let titles = [("Reading log 3", "FDNECON"), ("Problem set 2", "FDNACCT"), ("Reflection paper", "NSTP101"),
                      ("Discussion post", "FDNBUSM"), ("Lab worksheet", "FDNMANP"), ("Peer review", "FDNECON"),
                      ("Case notes", "FDNMANP")]
        let n = min(titles.count, max(0, argument("--demo-spike").flatMap(Int.init) ?? 3))
        return titles.prefix(n).enumerated().map { i, t in
            SpikeSlip(id: "demo-spike-\(i)", title: t.0, course: t.1, kind: i % 2 == 0 ? "Assignment" : "Quiz",
                      at: now.addingTimeInterval(Double(i - n) * 3600), angle: [-6, 4, -2, 7, -5, 3, -8][i])
        }
    }

    static func dated(cal: Calendar) -> [SourceEntry] {
        [
            entry("1", "Reflection Journal: Week 10", "FDNECON", "Assignment", at(0, hour: 23, minute: 59, cal: cal)),
            entry("2", "Business Case Analysis", "FDNBUSM", "Assignment", at(1, hour: 23, minute: 59, cal: cal), link: "assignments/11"),
            entry("3", "Quiz 4: Ratio Analysis", "FDNACCT", "Quiz", at(2, hour: 15, cal: cal), link: "quizzes/44"),
            entry("4", "Data Privacy Notice form", "NSTP101", "Deadline", at(3, hour: 17, cal: cal), source: .gmail),
            entry("5", "Group case presentation", "FDNMANP", "Assignment", at(4, hour: 10, cal: cal)),
            entry("6", "Discussion: Market structures", "FDNECON", "Discussion", at(5, hour: 23, minute: 59, cal: cal)),
            entry("7", "Midterm Exam", "FDNMANP", "Exam", at(6, hour: 9, cal: cal)),
            entry("8", "Peer evaluation form", "FDNECON", "Assignment", at(-1, hour: 21, cal: cal)),
            entry("9", "Final Exam", "FDNACCT", "Exam", at(20, hour: 8, cal: cal)),
            entry("10", "Org general assembly", "", "Event", at(1, hour: 16, cal: cal), source: .apple),
            entry("11", "Rizal Day", "", "Holiday", at(8, hour: 0, cal: cal), source: .apple, allDay: true)
        ].map { e in
            var e = e
            if e.course == "" { e.course = nil }
            return e
        }
    }

    static func undated(now: Date) -> [SourceEntry] {
        func u(_ id: String, _ title: String, _ course: String, _ kind: String, _ source: SourceKind = .canvas) -> SourceEntry {
            var e = entry(id, title, course, kind, now, source: source)
            e.undated = true
            return e
        }
        return [
            u("u1", "Reading: Chapter 7, Market Structures", "FDNECON", "Assignment"),
            u("u2", "Practice quiz: Journal entries", "FDNACCT", "Quiz"),
            u("u3", "Career talk reflection (optional)", "NSTP101", "Assignment", .classroom)
        ]
    }

    static func library(now: Date) -> [CourseLibrary] {
        let day: TimeInterval = 86_400
        var acct = CourseLibrary(id: "1", code: "FDNACCT", name: "Fundamentals of Accountancy")
        acct.quizzes = [QuizInfo(id: "44", course: "FDNACCT", title: "Quiz 4: Ratio Analysis", due: nil, timeLimit: 45, questions: 30,
                                 attempts: 1, points: 20, details: "Coverage: Chapters 5 and 6 (liquidity, solvency and profitability ratios).\nBring a calculator.",
                                 url: URL(string: "https://dlsu.instructure.com/courses/1/quizzes/44"))]
        acct.news = [
            NewsItem(id: "n1", course: "FDNACCT", title: "Quiz 4 reminders", text: "Quiz 4 opens Friday at 3 PM and runs for 45 minutes.\nCoverage: Chapters 5 and 6, including the ratio analysis exercises from Week 9.\nThe reviewer is in the Week 10 module.",
                     posted: now.addingTimeInterval(-3 * day), url: URL(string: "https://dlsu.instructure.com/courses/1/discussion_topics/7"), from: "AnimoSpace"),
            NewsItem(id: "n2", course: "FDNACCT", title: "Week 9 recording is up", text: "The recording of Thursday's class on ratio analysis is now in the Week 9 module.",
                     posted: now.addingTimeInterval(-6 * day), url: nil, from: "AnimoSpace")
        ]
        acct.files = [
            StudyFile(id: "f1", course: "FDNACCT", name: "Quiz 4 Reviewer.pdf", module: "Week 10", apiURL: nil, directURL: nil, pageURL: nil, updated: now.addingTimeInterval(-2 * day)),
            StudyFile(id: "f2", course: "FDNACCT", name: "Chapter 5 - Ratio Analysis.pdf", module: "Week 9", apiURL: nil, directURL: nil, pageURL: nil, updated: now.addingTimeInterval(-8 * day)),
            StudyFile(id: "f3", course: "FDNACCT", name: "Lecture slides, Week 10.pptx", module: "Week 10", apiURL: nil, directURL: nil, pageURL: nil, updated: now.addingTimeInterval(-3 * day)),
            StudyFile(id: "f4", course: "FDNACCT", name: "Course syllabus.pdf", module: "Start here", apiURL: nil, directURL: nil, pageURL: nil, updated: nil)
        ]
        acct.recordings = [
            Recording(id: "r1", course: "FDNACCT", title: "Week 9 lecture: Ratio analysis", url: URL(string: "https://dlsu.zoom.us/rec/share/demo")!, kind: "Zoom recording", date: now.addingTimeInterval(-6 * day)),
            Recording(id: "r2", course: "FDNACCT", title: "Solving liquidity ratios, step by step", url: URL(string: "https://www.youtube.com/watch?v=demo")!, kind: "YouTube", date: now.addingTimeInterval(-9 * day))
        ]
        var manp = CourseLibrary(id: "2", code: "FDNMANP", name: "Fundamentals of Management")
        manp.news = [
            NewsItem(id: "n3", course: "FDNMANP", title: "Midterm exam coverage", text: "The midterm exam covers Modules 1 to 4: planning, organizing, leading and controlling.\nIt is a 60-item multiple choice exam. Review the case studies we discussed in class.",
                     posted: now.addingTimeInterval(-2 * day), url: nil, from: "AnimoSpace")
        ]
        manp.files = [
            StudyFile(id: "f5", course: "FDNMANP", name: "Midterm reviewer.pdf", module: "Module 4", apiURL: nil, directURL: nil, pageURL: nil, updated: now.addingTimeInterval(-1 * day)),
            StudyFile(id: "f6", course: "FDNMANP", name: "Module 3 - Leading.pdf", module: "Module 3", apiURL: nil, directURL: nil, pageURL: nil, updated: now.addingTimeInterval(-12 * day))
        ]
        manp.recordings = [
            Recording(id: "r3", course: "FDNMANP", title: "Module 4 lecture recording", url: URL(string: "https://dlsu-my.sharepoint.com/:v:/demo")!, kind: "Microsoft Stream", date: now.addingTimeInterval(-4 * day))
        ]
        var econ = CourseLibrary(id: "3", code: "FDNECON", name: "Fundamentals of Economics")
        econ.news = [
            NewsItem(id: "n4", course: "FDNECON", title: "Consultation hours this week", text: "I'll be online on Wednesday 1 to 3 PM for questions about the market structures discussion.",
                     posted: now.addingTimeInterval(-1 * day), url: nil, from: "AnimoSpace")
        ]
        return [acct, manp, econ]
    }
}
