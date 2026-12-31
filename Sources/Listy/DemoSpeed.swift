import AppKit
import SwiftUI

/// What Listy carries for somebody who has used it for a year (`--demo-year`): six classes, a year of small tasks of their
/// own (nearly all of them done), and a few that repeat.
enum DemoYear {
    static var isOn: Bool { Demo.isOn && CommandLine.arguments.contains("--demo-year") }

    /// What a calendar has for the weeks that Listy reads.
    static func dated(cal: Calendar, now: Date = Date()) -> [SourceEntry] {
        guard isOn else { return [] }
        var out: [SourceEntry] = []
        for week in -2..<5 {
            for (c, course) in ["FDNACCT", "FDNECON", "FDNBUSM", "FDNMANP", "NSTP101", "GEETHIC"].enumerated() {
                func add(_ id: String, _ title: String, _ kind: String, _ day: Int, _ hour: Int, note: String? = nil) {
                    out.append(Demo.entry("year-\(id)-\(week)-\(c)", title, course, kind,
                                          Demo.at(Double(week * 7 + day), hour: hour, cal: cal, now: now), note: note))
                }
                for day in [0, 2, 4] { add("class\(day)", "\(course) class", "Event", day + c % 2, 8 + c) }
                add("set", "Problem set \(week + 10)", "Assignment", 1 + c % 5, 23)
                add("log", "Reading log \(week + 10)", "Assignment", 3 + c % 3, 21, note: "Two pages about chapter \(week + 5).")
                if (week + c) % 2 == 0 { add("quiz", "Quiz \(week + 6)", "Quiz", 5, 13, note: "It covers chapters \(week + 4) and \(week + 5).") }
            }
        }
        return out
    }

    /// Tasks you typed in yourself over the year.
    static func own(cal: Calendar, now: Date = Date()) -> [ManualTask] {
        guard isOn else { return [] }
        let words = ["Print the handouts", "Reply to the group", "Return the library book", "Pay the lab fee", "Buy bond paper", "Call home"]
        var out = (0..<300).map { i in
            var t = ManualTask(id: "manual:year-\(i)", due: Demo.at(Double(4 - i), hour: 9 + i % 12, cal: cal, now: now))
            t.title = "\(words[i % words.count]) \(i / words.count + 1)"
            t.kind = "To-do"
            return t
        }
        for (i, rule) in [RepeatRule.daily, .daily, .daily, .weekly, .weekly, .weekly].enumerated() {
            var t = ManualTask(id: "manual:again-\(i)", due: Demo.at(Double(-300 + i), hour: 7 + i * 2, cal: cal, now: now))
            t.title = ["Water the plants", "Review flashcards", "Read ten pages", "Laundry", "Clean the desk", "Plan the week"][i]
            t.kind = "To-do"
            t.repeatRule = rule
            out.append(t)
        }
        return out
    }

    /// All but the last few of those are done, and so are most dates of the ones that repeat. Saved before anything's read.
    static func fill(cal: Calendar, now: Date = Date()) {
        guard isOn else { return }
        let entries = own(cal: cal, now: now).flatMap { $0.entries(stations: StationDef.defaults, until: now, cal: cal) }
        let done = entries.filter { $0.start < now.addingTimeInterval(-86_400) }.map {
            CompletedTask(id: $0.id, title: $0.title, course: nil, due: $0.start, completedAt: $0.start)
        }
        Storage.save(done, to: "completed.json")
    }
}

/// `--demo-speed pages,scroll`: uses Listy the way a person would, and notes how long the main thread was busy with each thing.
/// Over 16 ms a frame comes late; over 100 ms you feel it. (Sample data only. The script is scripts/speed.sh.)
@MainActor
enum DemoSpeed {
    static let parts: [String] = Demo.isOn ? (Demo.argument("--demo-speed") ?? "").split(separator: ",").map(String.init) : []
    /// How often each thing is done (`--demo-speed-times 5`).
    private static let times = Demo.argument("--demo-speed-times").flatMap(Int.init) ?? 2

    private static var began: UInt64 = 0
    private static var turns: [Double] = []
    private static var opened = false
    private static var kitchen: Kitchen?
    private static var wrap: (AnyView) -> AnyView = { $0 }
    /// Only these pages (`--demo-speed-on orders,today`), or all of them.
    private static let pages: [Page] = {
        let named = (Demo.argument("--demo-speed-on") ?? "").split(separator: ",").compactMap { Page(rawValue: String($0)) }
        return named.isEmpty ? Page.allCases : named
    }()

    /// (`--demo-hold`: waits at the very start until somebody's looking, so scripts/speed.sh can see what opening takes.)
    static func hold() {
        guard Demo.isOn, CommandLine.arguments.contains("--demo-hold") else { return }
        let go = FileManager.default.temporaryDirectory.appendingPathComponent("listy-demo-go").path
        for _ in 0..<2000 where !FileManager.default.fileExists(atPath: go) { usleep(10_000) }
    }

    /// How far opening Listy has come.
    static func mark(_ name: String) {
        guard !parts.isEmpty, !opened else { return }
        Demo.log(String(format: "SPEED opening, %@: after %.0f ms, %.0f ms of processor time", name, age() * 1000, processor()))
    }

    /// From the very start: how long each turn of the main thread takes, and when the window is there.
    static func start(_ k: Kitchen, wrap: @escaping (AnyView) -> AnyView) {
        guard !parts.isEmpty else { return }
        kitchen = k
        self.wrap = wrap
        let woke = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, CFIndex.min) { _, _ in
            MainActor.assumeIsolated { began = DispatchTime.now().uptimeNanoseconds }
        }
        // (Last of all, once everything's laid out and handed over to be shown.)
        let rests = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max) { _, _ in
            MainActor.assumeIsolated { rested() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), woke, .commonModes)
        CFRunLoopAddObserver(CFRunLoopGetMain(), rests, .commonModes)
        Demo.log(String(format: "SPEED starting: everything set up after %.0f ms", age() * 1000))
        runAfter(9) { Task { await tour() } }
    }

    private static func rested() {
        if began > 0 { turns.append(Double(DispatchTime.now().uptimeNanoseconds - began) / 1_000_000) }
        began = 0
        guard !opened, OwnWindows.shared.main?.isVisible == true else { return }
        opened = true
        Demo.log(String(format: "SPEED window: there after %.0f ms, %.0f ms of processor time, longest wait %.0f ms", age() * 1000, processor(), turns.max() ?? 0))
    }

    /// Seconds since macOS started the program.
    private static func age() -> Double {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, what = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&what, 4, &info, &size, nil, 0)
        let t = info.kp_proc.p_un.__p_starttime
        return Date().timeIntervalSince1970 - Double(t.tv_sec) - Double(t.tv_usec) / 1_000_000
    }

    /// Milliseconds of processor time so far, on every thread.
    private static func processor() -> Double { Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1_000_000 }

    private static func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

    /// Does something, lets it settle, and notes what it cost.
    private static func time(_ name: String, settle: Double = 0.8, _ work: () async -> Void) async {
        turns = []
        let before = processor()
        await work()
        await wait(settle)
        let late = turns.filter { $0 > 16.7 }.count, felt = turns.filter { $0 > 100 }.count
        Demo.log(String(format: "SPEED %@: processor %.0f ms, main thread %.0f ms, longest %.0f ms, late %d, felt %d, turns %d",
                        name, processor() - before, turns.reduce(0, +), turns.max() ?? 0, late, felt, turns.count))
    }

    private static func go(_ page: Page) { Demo.defaults.set(page.rawValue, forKey: "page") }

    private static func tour() async {
        Demo.log(String(format: "SPEED settled: %.0f ms of processor time since the start", processor()))
        for part in parts {
            switch part {
            case "pages":
                for n in 1...times {
                    for p in pages {
                        if pages.count < Page.allCases.count {
                            go(p == .connections ? .report : .connections)
                            await wait(0.6)
                        }
                        await time("page \(p.rawValue) \(n)") { go(p) }
                    }
                }
            case "scroll":
                for p in pages where p != .connections {
                    go(p)
                    await wait(1)
                    guard let s = scroller() else { continue }
                    for n in 1...times { await time("scroll \(p.rawValue) \(n)", settle: 0.3) { await scroll(s) } }
                }
            case "typing": await typing()
            case "finish":
                go(.orders)
                await wait(1)
                for n in 1...times { await time("finish \(n)", settle: 2.5) { NotificationCenter.default.post(name: .listyDemoServe, object: nil) } }
            case "pick":
                go(.orders)
                await wait(1)
                for n in 1...times { await time("pick a station \(n)", settle: 1.2) { NotificationCenter.default.post(name: .listyDemoPick, object: nil) } }
            case "minute":
                for p in [Page.today, .orders, .calendar] where pages.contains(p) {
                    go(p)
                    await wait(1)
                    for n in 1...times { await time("minute \(p.rawValue) \(n)", settle: 0.4) { kitchen?.tick() } }
                }
            case "setting":
                guard let store = AppModel.shared.store else { continue }
                for p in [Page.today, .orders] where pages.contains(p) {
                    go(p)
                    await wait(1)
                    for n in 1...times { await time("setting \(p.rawValue) \(n)", settle: 2) { store.config.reminderLead = n % 2 == 0 ? .off : .hour } }
                }
            case "resize":
                guard let w = OwnWindows.shared.main else { continue }
                for p in [Page.today, .orders] where pages.contains(p) {
                    go(p)
                    await wait(1)
                    let from = w.frame
                    for _ in 1...max(1, times - 1) {
                        await time("resize \(p.rawValue)", settle: 0.4) {
                            for i in Array(1...30) + Array((0..<30).reversed()) {
                                w.setFrame(NSRect(x: from.minX, y: from.minY, width: from.width - Double(i) * 9, height: from.height - Double(i) * 3), display: true)
                                await wait(0.016)
                            }
                        }
                    }
                }
            case "rest":
                for p in [Page.today, .orders, .calendar] where pages.contains(p) {
                    go(p)
                    await wait(2)
                    await time("rest \(p.rawValue), ten seconds", settle: 10) {}
                }
            case "desk":
                await time("desk at rest, ten seconds", settle: 10) {}
                await time("desk minute", settle: 0.4) { kitchen?.tick() }
                await time("desk carry a note", settle: DemoHand.seconds + 1.5) { NotificationCenter.default.post(name: .listyDemoCarry, object: nil) }
                await time("desk pull the rail", settle: 4) { NotificationCenter.default.post(name: .listyDemoStretch, object: nil) }
                await time("desk finish a task", settle: 6) { NotificationCenter.default.post(name: .listyDemoFinish, object: nil) }
            case "pieces": await pieces()
            case "drawn":
                for p in pages + pages.prefix(1) {
                    go(p)
                    await wait(0.1)
                    drawn(p.rawValue + ", at once")
                    await wait(1.2)
                    drawn(p.rawValue + ", a second later")
                }
                go(.orders)
                for (name, what) in [("finish", Notification.Name.listyDemoServe), ("pick a station", .listyDemoPick)] {
                    await wait(1.5)
                    NotificationCenter.default.post(name: what, object: nil)
                    for n in 1...8 {
                        await wait(0.12)
                        drawn("\(name), look \(n)")
                    }
                }
            default: break
            }
        }
        Demo.log("SPEED over")
    }

    /// What twelve of each thing cost: put up, the same an hour later, in a narrower window, and taken away.
    private static func pieces() async {
        guard let kitchen, let store = AppModel.shared.store else { return }
        OwnWindows.shared.main?.orderOut(nil)
        let show = PieceShow()
        let page = PiecesPage(show: show, groups: Array(kitchen.open.prefix(12)), list: Stations.list(store.config), cal: store.calendar, fmt: Fmt(tz: store.timeZone))
        let w = NSWindow(contentRect: NSRect(x: 60, y: 40, width: 1080, height: 860), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: wrap(AnyView(page)))
        w.orderFrontRegardless()
        await wait(1.5)
        func cost(_ work: () -> Void) async -> Double {
            let before = processor()
            work()
            await wait(0.3)
            return processor() - before
        }
        for name in PieceShow.all {
            var costs: [[Double]] = [[], [], [], []], parts = (0, 0)
            for n in 0..<4 {
                costs[0].append(await cost { show.name = name })
                if n == 0, let v = w.contentView { parts = (layers(v.layer), views(v)) }
                costs[1].append(await cost { show.now += 3600 })
                costs[2].append(await cost { w.setContentSize(NSSize(width: n % 2 == 0 ? 1000 : 1080, height: 860)) })
                costs[3].append(await cost { show.name = nil })
            }
            // (The first time some of it is made ready; after that the middle of the other three.)
            let c = costs.map { $0.dropFirst().sorted()[1] }
            Demo.log(String(format: "SPEED piece %@: first %.0f ms, new %.0f, later %.0f, narrower %.0f, gone %.0f, layers %d, views %d",
                            name, costs[0][0], c[0], c[1], c[2], c[3], parts.0, parts.1))
        }
        w.orderOut(nil)
    }

    /// What macOS doesn't show as a picture but draws with its own engine, and where in the window that is (from its top left
    /// corner). Each new one of those waits until the last one has been shown: up to a tenth of a second.
    private static func drawn(_ when: String) {
        guard let engine = NSClassFromString("RBLayer"), let all = OwnWindows.shared.main?.contentView?.superview?.layer else { return }
        var places: [String] = [], kinds: [String: Int] = [:]
        func look(_ l: CALayer, _ way: [String]) {
            let kind = NSStringFromClass(type(of: l))
            kinds[kind, default: 0] += 1
            if l.isKind(of: engine) {
                let r = l.convert(l.bounds, to: all)
                places.append(String(format: "%@ at %.0f,%.0f %.0fx%.0f%@", kind, r.minX, all.bounds.height - r.maxY, r.width, r.height, l.isHidden ? " hidden" : "")
                              + " in " + way.suffix(4).joined(separator: " > "))
            }
            for s in l.sublayers ?? [] { look(s, way + [(l.delegate as? NSView).map { NSStringFromClass(type(of: $0)) } ?? kind]) }
        }
        look(all, [])
        Demo.log("SPEED drawn \(when): \(places.count) of \(kinds.values.reduce(0, +)) layers")
        for place in places.prefix(60) { Demo.log("SPEED    " + place) }
    }

    private static func layers(_ l: CALayer?) -> Int { l.map { 1 + ($0.sublayers ?? []).reduce(0) { $0 + layers($1) } } ?? 0 }
    private static func views(_ v: NSView) -> Int { 1 + v.subviews.reduce(0) { $0 + views($1) } }

    private static func typing() async {
        go(.today)
        await wait(1)
        await time("new task sheet") { NotificationCenter.default.post(name: .listyNewTask, object: nil) }
        guard let sheet = OwnWindows.shared.main?.attachedSheet, let line = sheet.firstResponder as? NSTextView else {
            Demo.log("SPEED typing: nowhere to type")
            return
        }
        await time("typing 24 letters") {
            for letter in "FDNACCT quiz friday 3pm " {
                line.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0))
                await wait(0.08)
            }
        }
        if let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: sheet.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                      isARepeat: false, keyCode: 53) { NSApp.postEvent(esc, atStart: false) }
        await wait(1)
    }

    /// The biggest thing in the window that scrolls.
    private static func scroller() -> NSScrollView? {
        var best: NSScrollView?
        func look(_ v: NSView) {
            if let s = v as? NSScrollView, let d = s.documentView, s.frame.width * s.frame.height > (best.map { $0.frame.width * $0.frame.height } ?? 0),
               d.frame.height > s.contentSize.height + 30 || d.frame.width > s.contentSize.width + 30 { best = s }
            for sub in v.subviews { look(sub) }
        }
        if let v = OwnWindows.shared.main?.contentView { look(v) }
        return best
    }

    /// To its end and back in two seconds.
    private static func scroll(_ s: NSScrollView) async {
        guard let d = s.documentView else { return }
        let far = CGPoint(x: max(0, d.frame.width - s.contentSize.width), y: max(0, d.frame.height - s.contentSize.height)), from = s.contentView.bounds.origin
        for i in 0...120 {
            let part = 1 - abs(Double(i) / 60 - 1)
            let down = far.y > 30
            s.contentView.scroll(to: CGPoint(x: down ? from.x : far.x * part, y: down ? (d.isFlipped ? far.y * part : far.y * (1 - part)) : from.y))
            s.reflectScrolledClipView(s.contentView)
            await wait(0.016)
        }
    }
}
