import AppIntents
import Combine
import SwiftUI

// MARK: - Shared app state for Siri, Shortcuts and notification taps

/// Lets App Intents, the notices, the menu bar and your paper reach the running app. Filled in when the app starts.
@MainActor
final class AppModel {
    static let shared = AppModel()
    weak var engine: SyncEngine?
    weak var completions: CompletionStore?
    weak var store: ConfigStore?
    weak var cook: CookTimer?
    weak var receipts: ReceiptStore?
    weak var gate: AccessGate?
    /// Opens (or brings back) the main window, and Settings. Set by a view that can open windows.
    var openMain: (() -> Void)?
    var openSettings: (() -> Void)?
    /// The main window was asked for before anything could open it. It's opened as soon as something can.
    var wantsWindow = false
    /// Keeps Exam Prep's automatic downloads listening for new reads.
    var autoPrepWatch: AnyCancellable?

    // MARK: Listy's windows

    /// Opens the main window, or brings it back, as it was.
    func open() {
        QuietStart.shared.end()
        guard let openMain else {
            wantsWindow = true
            NSApp.comeForward()
            return
        }
        wantsWindow = false
        let inSettings = OwnWindows.shared.settingsIsKey
        DockIcon.shared.windowComing()
        DemoSpeed.mark("asking for the window")
        openMain()
        DemoSpeed.mark("the window is asked for")
        NSApp.comeForward()
        // (The Dock icon takes a moment to arrive, and the window can lose the keyboard to it.)
        runAfter(0.2) {
            let all = OwnWindows.shared
            guard let w = all.main, OwnWindows.comesForwardAgain(open: w.isVisible, isKey: all.mainIsKey, settingsIsKey: all.settingsIsKey,
                                                                 settingsWasKey: inSettings) else { return }
            NSApp.comeForward()
            w.makeKeyAndOrderFront(nil)
        }
    }

    /// Opens Settings in front of everything, from anywhere.
    func settings() {
        guard let openSettings else { return }
        DockIcon.shared.windowComing()
        NSApp.comeForward()
        // (Without its Dock icon an app's Settings open behind the other windows, so that comes first.)
        runAfter(0.1) {
            openSettings()
            runAfter(0.1) {
                NSApp.comeForward()
                OwnWindows.shared.settings?.makeKeyAndOrderFront(nil)
            }
        }
    }

    /// Quits. With words in an open form that aren't saved, you see that form instead: macOS wouldn't quit, and not say why.
    func quit() {
        if OwnWindows.shared.main?.attachedSheet?.preventsApplicationTerminationWhenModal == true {
            NSApp.comeForward()
            _ = formIsOpen()
        } else {
            NSApp.terminate(nil)
        }
    }

    /// Whether a form or a task's details are open in the main window. Its pages wait behind it, as in every app: the menus and
    /// their keys changed them there, where you didn't see it. Then you hear why nothing happens.
    func formIsOpen() -> Bool {
        guard let main = OwnWindows.shared.main, main.isVisible, main.attachedSheet != nil else { return false }
        NSSound.beep()
        main.makeKeyAndOrderFront(nil)
        return true
    }

    /// Shows a page in the main window, opening the window if it was closed. The timer's page gives way to it (the timer
    /// itself keeps running).
    func show(_ page: Page) {
        cook?.showing = false
        (Demo.isOn ? Demo.defaults : UserDefaults.standard).set(page.rawValue, forKey: "page")
        open()
    }

    /// Exam Prep, on one exam's pack.
    func showPrep(_ key: String?) {
        if let key { (Demo.isOn ? Demo.defaults : UserDefaults.standard).set(key, forKey: "prepSelection") }
        show(.prep)
    }

    // MARK: One task, from wherever you are

    /// The task with this key, as it is now.
    func task(_ key: String) -> DeadlineGroup? {
        guard let engine, let completions else { return nil }
        return TaskFind.group(key, in: engine.groups + engine.anytime) { !completions.isDone($0) }
    }

    /// A task whose details should open once the main window is up (it may still be opening).
    var pendingTask: String?

    /// Opens a task: its card, right where you are. In Listy's own window its details open instead. (Not with something open in
    /// front of its pages: there they would only turn up once that closes.)
    func showTask(_ key: String) {
        guard OwnWindows.shared.mainIsKey, OwnWindows.shared.main?.attachedSheet == nil else {
            TaskCard.shared.open(key)
            return
        }
        pendingTask = key
        show(.orders)
        // A window that was already open hears this; one that's just opening picks the task up when it appears.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            NotificationCenter.default.post(name: .listyOpenTask, object: nil, userInfo: ["key": key])
        }
    }

    /// Starts the focus timer on a task, right where you are: its card or its ticket counts down. (If it was going for
    /// something else, those minutes are kept first.) In Listy's own window the timer's page opens on it.
    func focus(on g: DeadlineGroup) {
        guard let cook else { return }
        let inWindow = OwnWindows.shared.mainIsKey
        // You're working on it now.
        if let completions, !completions.isFired(g), !completions.isDone(g) { completions.toggleFire(g) }
        cook.begin(key: g.taskKey, title: g.title)
        if inWindow { cook.showing = true }
    }

    /// The timer on what's cooking, or on nothing in particular.
    func startTimer() {
        guard let cook, let engine, let completions else { return }
        if let g = (engine.groups + engine.anytime).first(where: { completions.isFired($0) && !completions.isDone($0) }) {
            focus(on: g)
        } else {
            cook.begin(key: nil, title: nil)
        }
    }

    /// Whether there's a rail somewhere: then a done task goes on its spike. (With sticky notes only, it just goes.)
    var hasRail: Bool { store?.config.hasRail ?? true }

    /// Done, with a slip by the pointer to take it back.
    func finish(_ g: DeadlineGroup) { finish([g]) }

    /// The same for everything you've ticked on a `list`. The slip comes up next to that.
    func finish(_ ticked: [DeadlineGroup], list: NSRect? = nil) {
        guard let completions, let store else { return }
        let all = ticked.filter { !completions.isDone($0) }
        guard !all.isEmpty else { return }
        let back = all.map { noteBack($0) }
        for g in all {
            // (The timer on it stops first, so its minutes print on the receipt.)
            if let cook, cook.ticketKey == g.taskKey { cook.putAway() }
            completions.toggle(g, cal: store.calendar, spike: hasRail)
        }
        DeskUndo.shared.offer(UndoSlip.done(all), list: list) { [weak completions] in
            for put in back { put() }
            for g in all { completions?.undo(g.taskKey) }
        }
    }

    /// Puts its sticky note on the desktop back where it is now. (One you never moved has no place of its own: another one
    /// moves up into it.)
    private func noteBack(_ g: DeadlineGroup) -> @MainActor () -> Void {
        guard let place = DeskWindows.place(ofNote: g.taskKey) else { return {} }
        return { DeskPlaces.shared.set("note:" + g.taskKey, place) }
    }

    /// Out of the way until tomorrow morning.
    func putOff(_ g: DeadlineGroup) {
        guard let store, let morning = Rail.holdOptions(for: g, cal: store.calendar).first?.date else { return }
        let back = noteBack(g)
        completions?.hold(g, until: morning)
        offerBack(g, g.title, TaskTool.tomorrow.symbol, TaskTool.tomorrow.name, back)
    }

    /// Out of the way until a morning you pick.
    func hold(_ g: DeadlineGroup, until date: Date) {
        guard let store else { return }
        let back = noteBack(g)
        completions?.hold(g, until: date)
        offerBack(g, UndoSlip.words(g.title, "Until " + Fmt(tz: store.timeZone).string(date, "EEE MMM d").unbroken), "pause", "On hold", back)
    }

    /// Off your list. (It's from your calendar, so it isn't deleted.)
    func notForMe(_ g: DeadlineGroup) {
        let back = noteBack(g)
        completions?.void(g)
        offerBack(g, g.title, TaskTool.notForMe.symbol, TaskTool.notForMe.name, back)
    }

    private func offerBack(_ g: DeadlineGroup, _ words: String, _ symbol: String, _ label: String, _ back: @escaping @MainActor () -> Void) {
        let key = g.taskKey
        DeskUndo.shared.offer(words, symbol: symbol, label: label) { [weak completions] in
            back()
            completions?.release(key)
        }
    }

    /// Deletes a task of your own, with all its dates if it repeats. A slip offers it back for a few seconds. (`quietly`: its
    /// paper has made the sound already.)
    func delete(_ g: DeadlineGroup, quietly: Bool = false) {
        guard let engine, let t = engine.manualTask(for: g) else { return }
        if let cook, cook.ticketKey == g.taskKey { cook.putAway() }
        let back = noteBack(g)
        engine.deleteManual(id: t.id)
        if !quietly { Sounds.play(.crumple) }
        // (A new note nobody wrote on is nothing to bring back.)
        guard !TaskNotes.isBlank(t) else { return }
        DeskUndo.shared.offer(t.title, symbol: TaskTool.trash.symbol, label: "Deleted") { [weak engine] in
            back()
            engine?.saveManual(t)
        }
    }

    // MARK: From the menus and the Dock

    /// Asked for a new task while the main window was still opening: it opens the form once it's up.
    var wantsNewTask = false

    /// A new task: a line to type it on, in front of whatever you're doing. In Listy's own window, its form.
    func newTask() {
        guard OwnWindows.shared.mainIsKey else {
            Peek.shared.raise(typing: true)
            return
        }
        NotificationCenter.default.post(name: .listyNewTask, object: nil)
    }

    func newNote() {
        guard OwnWindows.shared.mainIsKey, let engine, let store else {
            Peek.shared.raise(typing: true)
            return
        }
        DeskActions.newNote(engine: engine, store: store, near: nil)
    }

    /// The timer's own page, on the task that's cooking.
    func openTimer() {
        guard let cook, let engine, let completions else { return }
        open()
        cook.open(for: (engine.groups + engine.anytime).first { completions.isFired($0) && !completions.isDone($0) })
    }

    func refresh() {
        guard let engine else { return }
        Task { await engine.refresh() }
    }

    func allowCalendars() {
        guard let engine else { return }
        Task { await engine.allowCalendars() }
    }

    /// Burns what's on the spike. (The lighter needs a spike to come to: the one on the desktop, or the Tasks page's.)
    func burnSpike() {
        let here = DeskWindows.spikeWindow?.isVisible == true
        if !here { show(.orders) }
        runAfter(here ? 0 : 0.7) { NotificationCenter.default.post(name: .listyBurnSpike, object: nil) }
    }
}

private func notReady() -> AppError { AppError.other("Open Listy once, then try again.") }

/// Siri and Shortcuts work only while Listy is open to you. (And only while your Mac is unlocked: each one asks for that
/// itself, because macOS otherwise answers from the lock screen too.)
@MainActor private func mustBeOpen() throws {
    guard AppModel.shared.gate?.isOpen == true else { throw AppError.other("Listy is locked. Open it and sign in first.") }
}

// MARK: - Intents

struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a task"
    static let description = IntentDescription("Adds a task to your Listy rail. Say it the way you'd say it out loud, like “FDNACCT quiz Friday 3pm”.")
    static let openAppWhenRun: Bool = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Task", requestValueDialog: "What do you need to do?")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try mustBeOpen()
        guard let engine = AppModel.shared.engine, let store = AppModel.shared.store else { throw notReady() }
        guard let t = NewTask.add(text, engine: engine, store: store) else { throw AppError.other("Say what you need to do, and when.") }
        let due: String = t.isUndated ? "with no due date" : "due " + Fmt(tz: store.timeZone).string(t.due, "EEEE, MMM d 'at' h:mm a")
        let repeats: String = t.repeatRule.map { ", repeating " + $0.label.lowercased() } ?? ""
        let message: String = "Added \(t.title), \(due)\(repeats)."
        return .result(dialog: "\(message)")
    }
}

struct NextUpIntent: AppIntent {
    static let title: LocalizedStringResource = "What's next"
    static let description = IntentDescription("Tells you the next ticket due on your rail.")
    static let openAppWhenRun: Bool = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    /// With its date: "Friday" alone sounds like this week's.
    static func when(_ g: DeadlineGroup, _ fmt: Fmt) -> String {
        fmt.string(g.start, g.allDay ? "EEEE, MMM d" : "EEEE, MMM d 'at' h:mm a")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try mustBeOpen()
        guard let engine = AppModel.shared.engine, let store = AppModel.shared.store, let completions = AppModel.shared.completions else { throw notReady() }
        let cal = store.calendar
        let now = Date()
        let open = Rail.tickets(groups: engine.groups, completions: completions, config: store.config, cal: cal, now: now)
        let fmt = Fmt(tz: store.timeZone)
        let message: String
        if let next = open.first(where: { $0.due(cal: cal) >= now }) {
            let when = Self.when(next, fmt)
            let missed = Rail.missed(groups: engine.groups, completions: completions, cal: cal, now: now).count
            let name: String = [next.course, next.title].compactMap { $0 }.joined(separator: " ")
            let tickets: String = open.count == 1 ? "ticket" : "tickets"
            let tail: String = missed > 0 ? ", and \(missed) missed." : "."
            message = "Next up: \(name), \(when). You have \(open.count) \(tickets) on the rail\(tail)"
        } else {
            switch EmptyReason.now(engine: engine, store: store) {
            case .clear:
                let missed = Rail.missed(groups: engine.groups, completions: completions, cal: cal, now: now).count
                message = missed > 0 ? "Nothing else is due, but you missed \(missed)." : "Nothing else is due. The kitchen's clear."
            case .reading: message = "Listy is still reading your tasks. Ask again in a moment."
            case .trouble: message = "Nothing's on the rail, but Listy couldn't read all your tasks. Open it to see why."
            }
        }
        return .result(dialog: "\(message)")
    }
}

struct ServeNextIntent: AppIntent {
    static let title: LocalizedStringResource = "Mark my next task done"
    static let description = IntentDescription("Marks the ticket you're working on (or the next one due) as done.")
    static let openAppWhenRun: Bool = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    /// The one you're on: the timer's, or one you've started. Else the next one due, and then one you missed.
    static func current(open: [DeadlineGroup], anytime: [DeadlineGroup], timer: String?, started: (DeadlineGroup) -> Bool, cal: Calendar,
                        now: Date = Date()) -> DeadlineGroup? {
        let all = open + anytime
        return all.first { $0.taskKey == timer } ?? all.first(where: started) ?? open.first { $0.due(cal: cal, now: now) >= now } ?? open.first
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try mustBeOpen()
        guard let engine = AppModel.shared.engine, let store = AppModel.shared.store, let completions = AppModel.shared.completions else { throw notReady() }
        let cal = store.calendar
        let open = Rail.tickets(groups: engine.groups, completions: completions, config: store.config, cal: cal)
        let anytime = engine.anytime.filter { !completions.isDone($0) && !completions.isParked($0) }
        let cook = AppModel.shared.cook
        guard let g = Self.current(open: open, anytime: anytime, timer: cook?.started == true ? cook?.ticketKey : nil,
                                   started: { completions.isFired($0) }, cal: cal) else {
            return .result(dialog: "Nothing's cooking: no tasks on the rail.")
        }
        let spiked = AppModel.shared.hasRail
        if let cook, cook.ticketKey == g.taskKey { cook.putAway() }
        completions.toggle(g, cal: cal, spike: spiked)
        let message: String = "Done: “\(g.title)”." + (spiked ? " It's on the spike." : "")
        return .result(dialog: "\(message)")
    }
}

struct GetCookingIntent: AppIntent {
    static let title: LocalizedStringResource = "Start the focus timer"
    static let description = IntentDescription("Starts the focus timer for the ticket you're working on.")
    static let openAppWhenRun: Bool = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try mustBeOpen()
        guard let cook = AppModel.shared.cook, AppModel.shared.engine != nil else { throw notReady() }
        // (One that's going, or paused, goes on.)
        if cook.started { cook.start() } else { AppModel.shared.startTimer() }
        let what: String = cook.ticketTitle.map { " on “\($0)”" } ?? ""
        let minutes: Int = max(1, Int((Double(cook.left) / 60).rounded()))
        let message: String = "Focusing\(what) for \(CookTimer.words(minutes)). I'll ring when time's up."
        return .result(dialog: "\(message)")
    }
}

// MARK: - Phrases Siri and Spotlight know

struct ListyShortcuts: AppShortcutsProvider {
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
