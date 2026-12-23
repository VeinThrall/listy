import SwiftUI
import AppKit
import Combine

/// Everything Listy keeps track of, made once when it opens. Each view watches only the parts it shows, so a ticking
/// timer or a sync redraws what it changes and nothing else.
@MainActor
struct Parts {
    let store: ConfigStore
    let google: GoogleAuth
    let apple: AppleCalendarService
    let session: CanvasSession
    let library: LibraryStore
    let engine: SyncEngine
    let completions: CompletionStore
    let cook: CookTimer
    let kitchen: Kitchen
    let notes: NotesStore
    let downloader: PrepDownloader
    let receipts: ReceiptStore
    /// Who may open Listy: nothing loads until a tester's invite is in, or the admin has signed in.
    let gate: AccessGate

    /// Gives a window all of them.
    func reach<V: View>(_ view: V) -> some View {
        view
            .modifier(RailLookHere())
            .environmentObject(store)
            .environmentObject(google)
            .environmentObject(apple)
            .environmentObject(session)
            .environmentObject(library)
            .environmentObject(engine)
            .environmentObject(completions)
            .environmentObject(cook)
            .environmentObject(kitchen)
            .environmentObject(notes)
            .environmentObject(downloader)
            .environmentObject(receipts)
            .environmentObject(gate)
    }
}

@main
struct ListyApp: App {
    private let parts: Parts
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let noteWindows: NoteWindows
    /// Your tasks on the desktop: sticky notes, the rail and the spike.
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
        Grain.warmUp()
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

        let parts = Parts(store: s, google: g, apple: a, session: cs, library: lib, engine: e, completions: done, cook: ck,
                          kitchen: k, notes: n, downloader: dl, receipts: rs, gate: gt)
        self.parts = parts

        // The desktop's windows get the same parts as the main window.
        let wrap: (AnyView) -> AnyView = { AnyView(parts.reach($0.modifier(SchoolPaper()))) }
        noteWindows = NoteWindows(notes: n, store: s, wrap: wrap)
        deskWindows = DeskWindows(engine: e, completions: done, store: s, kitchen: k, wrap: wrap)
        printerWindows = PrinterWindows(store: s, receipts: rs, wrap: wrap)
        // Your paper shows your tasks, so it waits until someone's signed in, and goes away when they sign out. So do the card
        // of one task, the shortcut that brings the paper forward, and the timer.
        gt.onOpen = { [noteWindows, deskWindows, printerWindows] in
            noteWindows.start()
            deskWindows.start()
            printerWindows.start()
            TaskCard.shared.start(wrap: wrap)
            Peek.shared.start(store: s, kitchen: k, wrap: wrap)
            LoginItem.start(s)
        }
        gt.onClose = { [noteWindows, deskWindows, printerWindows] in
            Peek.shared.stop()
            TaskCard.shared.stop()
            noteWindows.stop()
            deskWindows.stop()
            printerWindows.stop()
            DeskUndo.shared.close()
            ck.putAway()
        }
        // Locked, Listy reads nothing and says nothing about your tasks: no syncing, no notices, nothing on the widgets.
        gt.onLocked = { [weak e, weak gt] in
            Task { @MainActor in
                guard gt?.isOpen == false else { return }
                e?.stop()
            }
        }
        gt.start()

        // Release checks: the menu bar's panel, or a task's card in all its states, light and dark, on the desktop.
        if demo && CommandLine.arguments.contains("--demo-panel-sheet") {
            runAfter(2.5) { BurnFrames.present(AnyView(parts.reach(MenuBarFrames())), title: "Listy menu bar sheet", event: "menu bar sheet shown") }
        }
        if demo && CommandLine.arguments.contains("--demo-card-sheet") {
            runAfter(2.5) { BurnFrames.present(AnyView(parts.reach(CardFrames())), title: "Listy card sheet", event: "card sheet shown") }
        }

        // Siri, Shortcuts, the notices, the menu bar and your paper reach the app through this.
        AppModel.shared.engine = e
        AppModel.shared.completions = done
        AppModel.shared.store = s
        AppModel.shared.cook = ck
        AppModel.shared.notes = n
        AppModel.shared.receipts = rs
        AppModel.shared.gate = gt
        // Exam Prep: after each AnimoSpace read, get the packs for quizzes and exams in their review window ready.
        AppModel.shared.autoPrepWatch = lib.$updated
            .dropFirst()
            .compactMap { $0 }
            .debounce(for: .seconds(2), scheduler: RunLoop.main)
            .sink { [weak k, weak e] _ in
                Task { @MainActor in
                    guard let k, let e else { return }
                    let mail = e.groups.flatMap { $0.entries }.filter { $0.source == .gmail }
                    await AutoPrep.run(exams: k.exams, library: lib, session: cs, downloader: dl, store: s, mail: mail)
                }
            }
    }

    private var defaults: UserDefaults { demo ? Demo.defaults : .standard }

    var body: some Scene {
        // One window. (Opening Listy again, a widget or a note's Details brings this one forward.)
        Window("Listy", id: "main") {
            parts.reach(MainWindow(gate: parts.gate, engine: parts.engine, demo: demo))
                .defaultAppStorage(defaults)
        }
        .defaultSize(width: 1220, height: 800)
        .commands { ListyCommands(gate: parts.gate, store: parts.store, completions: parts.completions) }

        Settings {
            parts.reach(GateView(gate: parts.gate, compact: true) { SettingsView() }.modifier(SchoolColors(redraw: true)))
                .defaultAppStorage(defaults)
                .background(WindowMark(kind: .settings))
        }

        MenuBarExtra {
            parts.reach(GateView(gate: parts.gate, compact: true) { MenuBarPanel() }.modifier(SchoolColors(redraw: true)))
        } label: {
            parts.reach(MenuBarLabel().modifier(WhenOpen(gate: parts.gate) { [engine = parts.engine] in engine.start() }))
        }
        .menuBarExtraStyle(.window)
    }
}

/// The main window: the sign-in, or every page.
private struct MainWindow: View {
    let gate: AccessGate
    let engine: SyncEngine
    let demo: Bool
    @ObservedObject private var quiet = QuietStart.shared

    var body: some View {
        Group {
            if quiet.on {
                // (macOS opens an app's window by itself, even when it starts the app at login. It closes again before you
                // see it, so nothing goes in it.)
                Color.clear.frame(minWidth: 900, minHeight: 680)
            } else {
                pages
            }
        }
        .background(WindowMark(kind: .main))
        // (A click on the widget.)
        .onOpenURL { _ in AppModel.shared.open() }
    }

    private var pages: some View {
        GateView(gate: gate) { RootView() }
            .modifier(SchoolColors())
            .modifier(WhenOpen(gate: gate) {
                engine.start()
                guard !demo else { return }
                // Reports, exam heads-ups and the timer bell all arrive as notifications.
                _ = await Reminders.requestPermission()
                engine.publish()
            })
    }
}

/// Your school's colors tint the system controls. `redraw` also draws everything again when you pick the other school.
private struct SchoolColors: ViewModifier {
    var redraw = false
    @EnvironmentObject var store: ConfigStore

    func body(content: Content) -> some View {
        content
            .tint(Theme.accent)
            .id(redraw ? store.config.school : nil)
    }
}

/// The paper on the desktop is drawn again when you pick the other school. (Its colors aren't something it watches.)
private struct SchoolPaper: ViewModifier {
    @EnvironmentObject var store: ConfigStore

    func body(content: Content) -> some View { content.id(store.config.school) }
}

/// The rail's look you picked, for every rail in this window.
private struct RailLookHere: ViewModifier {
    @EnvironmentObject var store: ConfigStore

    func body(content: Content) -> some View { content.environment(\.railLook, store.config.railLook) }
}

/// Does something once Listy is open to you: straight away, or after you've signed in.
private struct WhenOpen: ViewModifier {
    @ObservedObject var gate: AccessGate
    let work: @MainActor () async -> Void

    func body(content: Content) -> some View {
        content.task(id: gate.isOpen) { if gate.isOpen { await work() } }
    }
}
