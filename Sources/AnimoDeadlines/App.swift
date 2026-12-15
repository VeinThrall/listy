import SwiftUI
import AppKit

@main
struct AnimoDeadlinesApp: App {
    @StateObject private var store: ConfigStore
    @StateObject private var google: GoogleAuth
    @StateObject private var apple: AppleCalendarService
    @StateObject private var engine: SyncEngine
    @StateObject private var completions: CompletionStore
    @StateObject private var cook: CookTimer
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // Hidden check used before each release: runs the app's logic inside the real program and quits.
        // It opens no windows and changes nothing on the Mac.
        if CommandLine.arguments.contains("--self-test") {
            exit(SelfTest.run())
        }
        let s = ConfigStore()
        let g = GoogleAuth(config: s)
        let a = AppleCalendarService()
        _store = StateObject(wrappedValue: s)
        _google = StateObject(wrappedValue: g)
        _apple = StateObject(wrappedValue: a)
        let e = SyncEngine(config: s, google: g, apple: a)
        let cs = CompletionStore()
        e.completions = cs
        cs.onChange = { [weak e] in e?.publish() }
        _engine = StateObject(wrappedValue: e)
        _completions = StateObject(wrappedValue: cs)
        let ck = CookTimer(minutes: s.config.cookMinutes)
        ck.completions = cs
        _cook = StateObject(wrappedValue: ck)
        // Siri, Shortcuts and notification taps reach the app through this.
        AppModel.shared.engine = e
        AppModel.shared.completions = cs
        AppModel.shared.store = s
        AppModel.shared.cook = ck
    }

    var body: some Scene {
        WindowGroup("Animo Deadlines", id: "main") {
            ContentView()
                .environmentObject(completions)
                .environmentObject(store)
                .environmentObject(google)
                .environmentObject(apple)
                .environmentObject(engine)
                .environmentObject(cook)
                .frame(minWidth: 980, minHeight: 640)
                .task {
                    engine.start()
                    // Reports, exam heads-ups and the timer bell all arrive as notifications.
                    _ = await Reminders.requestPermission()
                    engine.publish()
                }
                .onOpenURL { _ in NSApp.activate() }
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Refresh") { Task { await engine.refresh() } }
                    .keyboardShortcut("r")
            }
        }

        Settings {
            SettingsView()
                .environmentObject(completions)
                .environmentObject(store)
                .environmentObject(google)
                .environmentObject(apple)
                .environmentObject(engine)
                .environmentObject(cook)
        }

        MenuBarExtra {
            MenuBarPanel()
                .environmentObject(completions)
                .environmentObject(store)
                .environmentObject(engine)
                .task { engine.start() }
        } label: {
            MenuBarLabel()
                .environmentObject(completions)
                .environmentObject(store)
                .environmentObject(engine)
        }
        .menuBarExtraStyle(.window)
    }
}
