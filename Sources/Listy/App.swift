import SwiftUI
import AppKit
import Combine

@main
struct ListyApp: App {
    @StateObject private var store: ConfigStore
    @StateObject private var google: GoogleAuth
    @StateObject private var apple: AppleCalendarService
    @StateObject private var session: CanvasSession
    @StateObject private var library: LibraryStore
    @StateObject private var engine: SyncEngine
    @StateObject private var completions: CompletionStore
    @StateObject private var cook: CookTimer
    @StateObject private var kitchen: Kitchen
    @StateObject private var notes: NotesStore
    @StateObject private var downloader: PrepDownloader
    /// Who may open Listy: nothing loads until a tester's invite is in, or the admin has signed in.
    @StateObject private var gate: AccessGate
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let noteWindows: NoteWindows
    /// Task notes (sticky notes or order tickets) on the desktop.
    private let deskWindows: DeskWindows
    /// The receipt printer on the desktop, and the receipts torn off it.
    private let printerWindows: PrinterWindows
    private let demo: Bool

    init() {
        // Hidden check used before each release: runs the app's logic inside the real program and quits.
        // It opens no windows and changes nothing on the Mac.
        if CommandLine.arguments.contains("--self-test") {
            exit(SelfTest.run())
        }
        let demo = Demo.isOn
        self.demo = demo
        if demo { Storage.demoFolder = Demo.prepareFolder() } else { LegacyMigration.run() }

        let s = demo ? ConfigStore(demo: true, initial: Demo.config) : ConfigStore()
        let g = GoogleAuth(config: s)
        let a = AppleCalendarService()
        let cs = CanvasSession(store: s, demo: demo)
        let lib = LibraryStore()
        let e = SyncEngine(config: s, google: g, apple: a, session: cs, library: lib, demo: demo)
        let done = CompletionStore(demo: demo)
        e.completions = done
        done.onChange = { [weak e] in e?.publish() }
        let ck = CookTimer(minutes: s.config.cookMinutes)
        ck.completions = done
        let k = Kitchen(engine: e, completions: done, store: s)
        let n = NotesStore()
        let dl = PrepDownloader()
        // (`--demo-sign-in` shows the sign-in screens, for screenshots.)
        let gt = AccessGate(bypass: demo && Demo.argument("--demo-sign-in") == nil, defaults: demo ? Demo.defaults : .standard)

        if demo {
            let cal = s.calendar
            let now = Date()
            lib.load(courses: Demo.library(now: now), undated: [])
            e.loadDemo(dated: Demo.dated(cal: cal), undated: Demo.undated(now: now))
            e.loadDemoBoard(Demo.board(cal: cal, now: now))
            done.loadDemoSpike(Demo.spike(now: now))
            // A couple of tasks already served this week, so the counts look lived-in.
            for g in e.groups.filter({ $0.title.hasPrefix("Peer") }) { done.toggle(g, cal: cal) }
            if let first = e.groups.first(where: { $0.title.hasPrefix("Quiz 4") }) { done.addStep(first, "Re-read chapter 5") }
            if CommandLine.arguments.contains("--demo-notes") {
                n.update(n.notes[1].id) { $0.onDesktop = true }
            }
            if CommandLine.arguments.contains("--demo-finishes") {
                // Screenshots of the newer looks: frosted glass with a sticker, and a gradient with a border.
                n.update(n.notes[0].id) { $0.style.finish = .glass; $0.style.sticker = "📌"; $0.style.bullet = .circle }
                n.update(n.notes[1].id) { $0.style.finish = .gradient; $0.style.border = true; $0.style.align = .center }
            }
            k.recompute()
            if let page = Demo.argument("--demo-page") { Demo.defaults.set(page, forKey: "page") }
            if let tab = Demo.argument("--demo-settings") { Demo.defaults.set(tab, forKey: "settingsTab") }
            if let i = Demo.argument("--demo-note").flatMap(Int.init), n.notes.indices.contains(i) { n.selected = n.notes[i].id }
            if CommandLine.arguments.contains("--demo-cook") { ck.open(for: k.next) }
            Demo.defaults.set(k.exams.first?.taskKey ?? "", forKey: "prepSelection")
        }

        // Made after the demo's sample tasks are marked done, so they don't print.
        let rs = ReceiptStore(demo: demo)
        if demo && CommandLine.arguments.contains("--demo-receipt") { rs.demoFill() }

        _store = StateObject(wrappedValue: s)
        _google = StateObject(wrappedValue: g)
        _apple = StateObject(wrappedValue: a)
        _session = StateObject(wrappedValue: cs)
        _library = StateObject(wrappedValue: lib)
        _engine = StateObject(wrappedValue: e)
        _completions = StateObject(wrappedValue: done)
        _cook = StateObject(wrappedValue: ck)
        _kitchen = StateObject(wrappedValue: k)
        _notes = StateObject(wrappedValue: n)
        _downloader = StateObject(wrappedValue: dl)
        _gate = StateObject(wrappedValue: gt)

        // Sticky notes get the same data as the main window.
        noteWindows = NoteWindows(notes: n, store: s) { view in
            AnyView(view
                .environmentObject(s)
                .environmentObject(k)
                .environmentObject(n)
                .environmentObject(ck)
                .environmentObject(done)
                .environmentObject(e))
        }
        deskWindows = DeskWindows(engine: e, completions: done, store: s, kitchen: k) { view in
            AnyView(view
                .environmentObject(s)
                .environmentObject(k)
                .environmentObject(n)
                .environmentObject(ck)
                .environmentObject(done)
                .environmentObject(e))
        }
        printerWindows = PrinterWindows(store: s, receipts: rs) { view in
            AnyView(view
                .environmentObject(s)
                .environmentObject(rs)
                .environmentObject(done))
        }
        // Desktop notes show your tasks, so they wait until someone's signed in, and go away when they sign out.
        gt.onOpen = { [noteWindows, deskWindows, printerWindows] in
            noteWindows.start()
            deskWindows.start()
            printerWindows.start()
        }
        gt.onClose = { [noteWindows, deskWindows, printerWindows] in
            noteWindows.stop()
            deskWindows.stop()
            printerWindows.stop()
            DeskUndo.shared.close()
        }
        gt.start()

        // Siri, Shortcuts, notification taps and sticky notes reach the app through this.
        AppModel.shared.engine = e
        AppModel.shared.completions = done
        AppModel.shared.store = s
        AppModel.shared.cook = ck
        AppModel.shared.notes = n
        AppModel.shared.receipts = rs
        // Exam Prep: after each AnimoSpace read, get the packs for quizzes and exams in their review window ready.
        AppModel.shared.autoPrepWatch = lib.$updated
            .dropFirst()
            .compactMap { $0 }
            .debounce(for: .seconds(2), scheduler: RunLoop.main)
            .sink { _ in
                Task { @MainActor [weak k, weak e] in
                    guard let k, let e else { return }
                    let mail = e.groups.flatMap { $0.entries }.filter { $0.source == .gmail }
                    await AutoPrep.run(exams: k.exams, library: lib, session: cs, downloader: dl, store: s, mail: mail)
                }
            }
    }

    var body: some Scene {
        WindowGroup("Listy", id: "main") {
            GateView(gate: gate) { RootView() }
                .environmentObject(completions)
                .environmentObject(store)
                .environmentObject(google)
                .environmentObject(apple)
                .environmentObject(engine)
                .environmentObject(cook)
                .environmentObject(kitchen)
                .environmentObject(session)
                .environmentObject(library)
                .environmentObject(notes)
                .environmentObject(downloader)
                .environmentObject(gate)
                .defaultAppStorage(demo ? Demo.defaults : .standard)
                .task(id: gate.isOpen) {
                    guard gate.isOpen else { return }
                    engine.start()
                    guard !demo else { return }
                    // Reports, exam heads-ups and the timer bell all arrive as notifications.
                    _ = await Reminders.requestPermission()
                    engine.publish()
                }
                .onOpenURL { _ in NSApp.activate() }
                // Your school's colors also tint the system controls.
                .tint(Theme.accent)
        }
        .defaultSize(width: 1220, height: 800)
        .commands {
            CommandGroup(after: .newItem) {
                Button("New Task") { NotificationCenter.default.post(name: .animoNewTask, object: nil) }
                    .keyboardShortcut("t")
                Button("Refresh") { Task { await engine.refresh() } }
                    .keyboardShortcut("r")
            }
        }

        Settings {
            GateView(gate: gate, compact: true) { SettingsView() }
                .environmentObject(completions)
                .environmentObject(store)
                .environmentObject(google)
                .environmentObject(apple)
                .environmentObject(engine)
                .environmentObject(cook)
                .environmentObject(kitchen)
                .environmentObject(session)
                .environmentObject(library)
                .environmentObject(notes)
                .environmentObject(gate)
                .defaultAppStorage(demo ? Demo.defaults : .standard)
                .tint(Theme.accent)
                .id(store.config.school)
        }

        MenuBarExtra {
            GateView(gate: gate, compact: true) { MenuBarPanel() }
                .environmentObject(completions)
                .environmentObject(store)
                .environmentObject(engine)
                .environmentObject(kitchen)
                .environmentObject(notes)
                .tint(Theme.accent)
                .id(store.config.school)
                .task(id: gate.isOpen) { if gate.isOpen { engine.start() } }
        } label: {
            MenuBarLabel()
                .environmentObject(completions)
                .environmentObject(store)
                .environmentObject(engine)
                .environmentObject(kitchen)
        }
        .menuBarExtraStyle(.window)
    }
}
