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

    static let defaults: UserDefaults = UserDefaults(suiteName: "local.listy.demo") ?? .standard

    /// Screenshot helpers: open the New Task sheet or Settings a moment after the window appears.
    @MainActor static func afterLaunch() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if CommandLine.arguments.contains("--demo-newtask") {
                NotificationCenter.default.post(name: .animoNewTask, object: nil)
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
        c.canvasEnabled = true
        c.canvasMode = .signIn
        c.appleEnabled = true
        c.overviewRange = .week
        c.notesOnDesktop = CommandLine.arguments.contains("--demo-notes")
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
