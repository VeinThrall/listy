import AppIntents
import Combine
import SwiftUI

// MARK: - Shared app state for Siri, Shortcuts and notification taps

/// Lets App Intents reach the running app's data. Filled in when the app starts.
@MainActor
final class AppModel {
    static let shared = AppModel()
    weak var engine: SyncEngine?
    weak var completions: CompletionStore?
    weak var store: ConfigStore?
    weak var cook: CookTimer?
    weak var notes: NotesStore?
    weak var receipts: ReceiptStore?
    weak var gate: AccessGate?
    /// Opens (or brings back) the main window. Set by a view that can open windows.
    var openMain: (() -> Void)?
    /// Keeps Exam Prep's automatic downloads listening for new AnimoSpace reads.
    var autoPrepWatch: AnyCancellable?

    /// Opens the main window, or brings it back, as it was.
    func open() {
        openMain?()
        NSApp.activate()
    }

    /// Shows a page in the main window, opening the window if it was closed. The timer's page gives way to it (the timer
    /// itself keeps running).
    func show(_ page: Page) {
        cook?.showing = false
        (Demo.isOn ? Demo.defaults : UserDefaults.standard).set(page.rawValue, forKey: "page")
        open()
    }

    /// Opens the timer on a ticket: the pan, on the desktop's rail.
    func focus(on g: DeadlineGroup) {
        // (The page first, because the timer gives way to it.)
        show(.orders)
        cook?.open(for: g)
    }

    /// A task whose details should open once the main window is up (it may still be opening).
    var pendingTask: String?

    /// Opens a task's details (from a note or ticket on the desktop).
    func showTask(_ key: String) {
        pendingTask = key
        show(.orders)
        // A window that was already open hears this; one that's just opening picks the task up when it appears.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            NotificationCenter.default.post(name: .listyOpenTask, object: nil, userInfo: ["key": key])
        }
    }

    // MARK: From the menus and the Dock

    /// Asked for a new task while the main window was still opening: it opens the form once it's up.
    var wantsNewTask = false

    func newTask() {
        wantsNewTask = true
        open()
        // A window that was already open hears this.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { NotificationCenter.default.post(name: .animoNewTask, object: nil) }
    }

    func newNote() {
        guard let engine, let store else { return }
        DeskActions.newNote(engine: engine, store: store, near: nil)
    }

    /// The focus timer, on the task that's cooking.
    func openTimer() {
        guard let cook, let engine, let completions else { return }
        open()
        cook.open(for: engine.groups.first { completions.isFired($0) && !completions.isDone($0) })
    }

    func refresh() {
        guard let engine else { return }
        Task { await engine.refresh() }
    }

    /// Burns what's on the spike. (The lighter needs a spike to come to: the one on the desktop, or the Tasks page's.)
    func burnSpike() {
        let here = DeskWindows.spikeWindow?.isVisible == true
        if !here { show(.orders) }
        runAfter(here ? 0 : 0.7) { NotificationCenter.default.post(name: .listyBurnSpike, object: nil) }
    }

    /// Opens Sticky Notes with one note picked, ready to customize.
    func showNote(_ id: String) {
        notes?.selected = id
        show(.notes)
    }
}

private func notReady() -> AppError { AppError.other("Open Listy once, then try again.") }

// MARK: - Intents

struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a task"
    static let description = IntentDescription("Adds a task to your Listy rail. Say it the way you'd say it out loud, like “FDNACCT quiz Friday 3pm”.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Task", requestValueDialog: "What do you need to do?")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let engine = AppModel.shared.engine, let store = AppModel.shared.store else { throw notReady() }
        let cal = store.calendar
        let courses = Array(Set(engine.groups.compactMap { $0.course })).sorted()
        let p = QuickAdd.parse(text, now: Date(), cal: cal, stations: Stations.list(store.config), courses: courses)
        var t = ManualTask(due: p.due)
        t.title = p.title.isEmpty ? text : p.title
        t.course = p.course
        t.stationID = p.stationID
        if let name = p.stationName { t.kind = name }
        t.repeatRule = p.repeatRule
        engine.saveManual(t)
        NotificationCenter.default.post(name: .animoTaskAdded, object: nil, userInfo: ["title": t.title, "id": t.id])
        let fmt = Fmt(tz: store.timeZone)
        let repeats = t.repeatRule.map { ", repeating " + $0.label.lowercased() } ?? ""
        let message = "Added \(t.title), due \(fmt.string(t.due, "EEEE, MMM d 'at' h:mm a"))\(repeats)."
        return .result(dialog: "\(message)")
    }
}

struct NextUpIntent: AppIntent {
    static let title: LocalizedStringResource = "What's next"
    static let description = IntentDescription("Tells you the next ticket due on your rail.")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let engine = AppModel.shared.engine, let store = AppModel.shared.store, let completions = AppModel.shared.completions else { throw notReady() }
        let cal = store.calendar
        let now = Date()
        let open = Rail.tickets(groups: engine.groups, completions: completions, config: store.config, cal: cal, now: now)
        let fmt = Fmt(tz: store.timeZone)
        let message: String
        if let next = open.first(where: { $0.due(cal: cal) >= now }) {
            let when = next.allDay ? fmt.string(next.start, "EEEE, MMM d") : fmt.string(next.start, "EEEE 'at' h:mm a")
            let missed = Rail.missed(groups: engine.groups, completions: completions, cal: cal, now: now).count
            let name: String = [next.course, next.title].compactMap { $0 }.joined(separator: " ")
            let tickets: String = open.count == 1 ? "ticket" : "tickets"
            let tail: String = missed > 0 ? ", and \(missed) missed." : "."
            message = "Next up: \(name), \(when). You have \(open.count) \(tickets) on the rail\(tail)"
        } else {
            message = "Nothing else is due. The kitchen's clear."
        }
        return .result(dialog: "\(message)")
    }
}

struct ServeNextIntent: AppIntent {
    static let title: LocalizedStringResource = "Mark my next task done"
    static let description = IntentDescription("Marks the ticket you're working on (or the next one due) as done.")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let engine = AppModel.shared.engine, let store = AppModel.shared.store, let completions = AppModel.shared.completions else { throw notReady() }
        let cal = store.calendar
        let open = Rail.tickets(groups: engine.groups, completions: completions, config: store.config, cal: cal)
        guard let g = open.first(where: { completions.isFired($0) }) ?? open.first(where: { $0.due(cal: cal) >= Date() }) ?? open.first else {
            return .result(dialog: "Nothing's cooking: no tasks on the rail.")
        }
        completions.toggle(g, cal: cal)
        return .result(dialog: "\("Done: “\(g.title)”. It's on the spike.")")
    }
}

struct GetCookingIntent: AppIntent {
    static let title: LocalizedStringResource = "Start the focus timer"
    static let description = IntentDescription("Starts the focus timer for the ticket you're working on.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let engine = AppModel.shared.engine, let store = AppModel.shared.store,
              let completions = AppModel.shared.completions, let cook = AppModel.shared.cook else { throw notReady() }
        let cal = store.calendar
        let open = Rail.tickets(groups: engine.groups, completions: completions, config: store.config, cal: cal)
        let g = open.first(where: { completions.isFired($0) })
        if cook.isIdle {
            cook.open(for: g)
            cook.start()
        } else {
            cook.showing = true
        }
        let what = cook.ticketTitle.map { " on “\($0)”" } ?? ""
        return .result(dialog: "\("Focusing\(what) for \(cook.minutes) minutes. I'll ring when time's up.")")
    }
}

// MARK: - Phrases Siri and Spotlight know

struct AnimoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddTaskIntent(),
                    phrases: ["Add a task in \(.applicationName)", "Add to my rail in \(.applicationName)"],
                    shortTitle: "Add a task", systemImageName: "plus.circle")
        AppShortcut(intent: NextUpIntent(),
                    phrases: ["What's next in \(.applicationName)", "What's due in \(.applicationName)"],
                    shortTitle: "What's next", systemImageName: "list.bullet.rectangle")
        AppShortcut(intent: ServeNextIntent(),
                    phrases: ["Mark my next task done in \(.applicationName)", "Done with my next ticket in \(.applicationName)"],
                    shortTitle: "Next task done", systemImageName: "checkmark.circle")
        AppShortcut(intent: GetCookingIntent(),
                    phrases: ["Get cooking in \(.applicationName)", "Start a focus timer in \(.applicationName)"],
                    shortTitle: "Focus timer", systemImageName: "timer")
    }
}
