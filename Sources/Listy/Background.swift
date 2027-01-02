import Foundation
import AppKit
import SwiftUI
import Combine
import CoreServices
import ServiceManagement
@preconcurrency import UserNotifications
import WidgetKit

// Listy without its window: it opens by itself when you log in, stays out of the Dock, and brings you what's due in notices
// you can answer right there.

// MARK: - Starting, the Dock and the notices

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    /// The focus timer's minutes so far are kept when Listy quits, and so is whatever you're writing. (Notes on the board and
    /// the desktop listen for it themselves.)
    func applicationWillTerminate(_ notification: Notification) {
        TaskCard.shared.close()
        TicketTrip.land()
        NotificationCenter.default.post(name: .listyStopWriting, object: nil)
        AppModel.shared.cook?.putAway()
        Storage.tryAgain()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Notice.start(answers: self)
        Sheets.start()
        Sounds.preload()
        if !Demo.isOn { HTTP.forgetOldReplies() }
        let config = AppModel.shared.store?.config ?? Config.stored()
        config.scheme.wear()
        // Opened by macOS, when you logged in or for a button on a notice: your paper and the menu bar are enough.
        let byNotice = notification.userInfo?[NSApplication.launchUserNotificationUserInfoKey] != nil
        let quiet = QuietStart.isDue(byMacOS: BackgroundMode.openedAtLogin || byNotice, menuBar: config.keepInMenuBar)
        if quiet { QuietStart.shared.begin() }
        DockIcon.shared.start()
        if quiet || config.hideDockIcon {
            DockIcon.shared.update()
        } else {
            DockIcon.shared.windowComing()
            NSApp.comeForward()
        }
        if Demo.isOn { Demo.afterLaunch() }
        // The main window should be there when you open the app yourself. macOS leaves it closed if that's how the app was
        // quit, so it's always asked for. (There's only the one: asked for twice, it's still one.) Unless you never want
        // Listy in the Dock.
        guard !quiet, !config.hideDockIcon else { return }
        DemoSpeed.mark("macOS says it's open")
        runAfter(0) { AppModel.shared.open() }
    }

    /// A click on a notice, or on one of its buttons.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = Notice.words(response.notification.request.content.userInfo)
        let answer = Notice.answer(response.actionIdentifier, info)
        Task { @MainActor in Notice.act(answer) }
        completionHandler()
    }

    /// Show notifications even while the app is in front.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    /// With "Keep running in the menu bar" on, closing the window leaves the app syncing in the background.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !(AppModel.shared.store?.config ?? Config.stored()).keepInMenuBar
    }

    /// The Dock icon, or opening Listy again, brings the main window back. (Notes on the desktop are windows too, so macOS
    /// thinks one is open.)
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if OwnWindows.shared.anyOpen {
            AppModel.shared.open()
            return false
        }
        // (A click on a notice can bring Listy forward this way too. It has its own answer, and that isn't the window.)
        runAfter(0.2) {
            if Date().timeIntervalSince(Notice.answered) > 1.5 { AppModel.shared.open() }
        }
        return false
    }

    // MARK: Right-clicking the Dock icon

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard AppModel.shared.gate?.isOpen == true else { return nil }
        let menu = NSMenu()
        func add(_ title: String, _ symbol: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }
        add("New Task", "plus", #selector(dockNewTask))
        add("Bring Your Paper Forward", "square.stack.3d.up", #selector(dockPeek))
        add("Focus Timer", "timer", #selector(dockTimer))
        add("Refresh", "arrow.clockwise", #selector(dockRefresh))
        return menu
    }

    @MainActor @objc func dockNewTask() { AppModel.shared.newTask() }
    @MainActor @objc func dockPeek() { Peek.shared.raise() }
    @MainActor @objc func dockTimer() { AppModel.shared.openTimer() }
    @MainActor @objc func dockRefresh() { AppModel.shared.refresh() }
}

extension NSApplication {
    /// In front of the other apps, with the keyboard, because you asked for a window. (`activate()` is the newer way, but macOS only
    /// listens to it right after a click or a key in Listy itself. Pressed with VoiceOver in the menu bar, the window came up behind
    /// the others, and what you typed went to another app.)
    func comeForward() { activate(ignoringOtherApps: true) }
}

// MARK: - Listy's own windows

/// Listy's two real windows, the main one and Settings, as opposed to its paper and its little panels.
@MainActor
final class OwnWindows {
    static let shared = OwnWindows()

    enum Kind { case main, settings }

    private(set) weak var main: NSWindow?
    private(set) weak var settings: NSWindow?

    /// A view that belongs in one of them has landed in this window.
    fileprivate func landed(_ w: NSWindow, as kind: Kind) {
        switch kind {
        case .main:
            main = w
            DemoSpeed.mark("the window has its pages")
        case .settings: settings = w
        }
        QuietStart.shared.cameUp(w)
    }

    func owns(_ w: NSWindow?) -> Bool { w != nil && (w === main || w === settings) }

    /// Whether either is open, on the screen or put away in the Dock.
    var anyOpen: Bool {
        for w in [main, settings] {
            if let w, w.isVisible || w.isMiniaturized { return true }
        }
        return false
    }

    /// Whether you're in the main window, or in a sheet or a popover on it.
    var mainIsKey: Bool { isKey(main) }
    /// The same, for Settings.
    var settingsIsKey: Bool { isKey(settings) }

    private func isKey(_ home: NSWindow?) -> Bool {
        guard let home, home.isVisible else { return false }
        var at: NSWindow? = NSApp.keyWindow
        while let w = at {
            if w === home { return true }
            at = w.sheetParent ?? w.parent
        }
        return false
    }

    /// Whether the main window, asked for a moment ago, should be brought forward once more: it's open, and you're not in
    /// it. Settings you've opened since stays in front of it.
    nonisolated static func comesForwardAgain(open: Bool, isKey: Bool, settingsIsKey: Bool, settingsWasKey: Bool) -> Bool {
        open && !isKey && (settingsWasKey || !settingsIsKey)
    }
}

/// Nothing to see: behind a window's view, it tells Listy which window that is.
struct WindowMark: NSViewRepresentable {
    let kind: OwnWindows.Kind

    final class Mark: NSView {
        var kind = OwnWindows.Kind.main

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { OwnWindows.shared.landed(window, as: kind) }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Mark {
        let mark = Mark()
        mark.kind = kind
        return mark
    }

    func updateNSView(_ mark: Mark, context: Context) {}
}

// MARK: - The Dock icon

/// Listy's icon is in the Dock while its main window or Settings is open, and goes when they close. Your paper, the menu bar
/// and the notices don't need one.
@MainActor
final class DockIcon {
    static let shared = DockIcon()
    private var watch: Set<AnyCancellable> = []
    private var cameAt = Date.distantPast

    /// Whether it should be there. Without the menu bar it always is, so there's a way back in.
    nonisolated static func shows(windowOpen: Bool, never: Bool, menuBar: Bool) -> Bool {
        guard menuBar else { return true }
        return windowOpen && !never
    }

    /// Follows Listy's windows from here on.
    func start() {
        let center = NotificationCenter.default
        center.publisher(for: NSWindow.willCloseNotification)
            .sink { [weak self] note in
                guard OwnWindows.shared.owns(note.object as? NSWindow) else { return }
                // (Once it has really closed.)
                runAfter(0.3) { self?.update() }
            }
            .store(in: &watch)
        center.publisher(for: NSWindow.didBecomeKeyNotification)
            .sink { [weak self] note in
                guard let w = note.object as? NSWindow, OwnWindows.shared.owns(w) else { return }
                QuietStart.shared.cameUp(w)
                self?.update()
            }
            .store(in: &watch)
    }

    /// Up or down, to match what's open.
    func update() {
        // (While Listy is hidden with ⌘H its windows don't count as visible, but they're still open.)
        guard !NSApp.isHidden else { return }
        set(windowOpen: OwnWindows.shared.anyOpen)
    }

    /// One of the windows is about to open. The icon is there first, so macOS brings the window forward like any app's.
    func windowComing() { set(windowOpen: true) }

    private func set(windowOpen: Bool) {
        let c = AppModel.shared.store?.config ?? Config.stored()
        let on = Self.shows(windowOpen: windowOpen, never: c.hideDockIcon, menuBar: c.keepInMenuBar)
        guard (NSApp.activationPolicy() == .regular) != on else { return }
        // Whichever window you're in keeps the keyboard.
        let front = NSApp.isActive ? NSApp.keyWindow : nil
        if on {
            cameAt = Date()
            NSApp.setActivationPolicy(.regular)
        } else {
            // (Up and down within a second leaves macOS with a second icon that never goes.)
            let since = Date().timeIntervalSince(cameAt)
            guard since > 1 else {
                runAfter(1.1 - since) { [weak self] in self?.update() }
                return
            }
            // Without an icon macOS hides an app's windows for a moment. Not your paper.
            for w in NSApp.windows where !OwnWindows.shared.owns(w) { w.canHide = false }
            NSApp.setActivationPolicy(.accessory)
        }
        guard let front, OwnWindows.shared.owns(front) else { return }
        runAfter(0.1) {
            guard front.isVisible else { return }
            NSApp.comeForward()
            front.makeKeyAndOrderFront(nil)
        }
    }
}

// MARK: - Opened by macOS

/// macOS opened Listy by itself: when you logged in, or because you pressed a button on a notice. Its paper goes up and it's
/// in the menu bar, but its window stays shut until somebody wants it.
@MainActor
final class QuietStart: ObservableObject {
    static let shared = QuietStart()
    /// The main window has nothing in it while this is on.
    @Published private(set) var on = false
    private var began = Date.distantPast

    /// `--demo-quiet` starts the demo this way.
    static func isDue(byMacOS: Bool, menuBar: Bool) -> Bool {
        if Demo.isOn { return CommandLine.arguments.contains("--demo-quiet") }
        return byMacOS && menuBar
    }

    func begin() {
        on = true
        began = Date()
        OwnWindows.shared.main?.close()
        // (macOS can put it back up a moment later, on a slow start.)
        for wait in [0.3, 1, 2.5] {
            runAfter(wait) { [weak self] in
                guard self?.on == true, let w = OwnWindows.shared.main, w.isVisible else { return }
                w.close()
            }
        }
    }

    /// Somebody wants the window.
    func end() { if on { on = false } }

    /// One of Listy's windows has come up. Right after a quiet start it's the one macOS opens for every app, and it goes
    /// again before you see it. Later, somebody asked for it.
    func cameUp(_ w: NSWindow) {
        guard on, w === OwnWindows.shared.main else { return }
        guard Date().timeIntervalSince(began) < 4 else {
            runAfter(0) { [weak self] in self?.end() }
            return
        }
        w.alphaValue = 0
        runAfter(0) { [weak self] in
            defer { w.alphaValue = 1 }
            if self?.on == true { w.close() }
        }
    }
}

enum BackgroundMode {
    /// Whether macOS opened Listy because you logged in. (Only known while the app is starting.)
    static var openedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    /// (macOS takes its time to answer, a third of a second on some Macs. Pages ask AtLogin instead.)
    static var opensAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    static func setOpensAtLogin(_ on: Bool) throws {
        if on {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

/// Whether Listy opens when you log in, as macOS last said. It's asked on the side, so no page ever waits for the answer.
@MainActor
final class AtLogin: ObservableObject {
    static let shared = AtLogin()

    @Published private(set) var isOn = false
    /// How many of your changes macOS is still busy with.
    private var changes = 0
    /// Which change was the last. (Two answers that are ready at the same moment can come back here in either order.)
    private var last = 0
    private let turnIt: @Sendable (Bool) -> Void
    private let answer: @Sendable () -> Bool
    /// (One after the other, so the last answer is the one that counts.)
    private let side = DispatchQueue(label: "listy.at-login", qos: .userInitiated)

    init(turnIt: @escaping @Sendable (Bool) -> Void = { try? BackgroundMode.setOpensAtLogin($0) },
         answer: @escaping @Sendable () -> Bool = { BackgroundMode.opensAtLogin }) {
        self.turnIt = turnIt
        self.answer = answer
    }

    /// Asks macOS again. (You can change it in System Settings too.)
    func look() async {
        guard changes == 0 else { return }
        let now = await onTheSide { [answer] in answer() }
        if changes == 0, now != isOn { isOn = now }
    }

    /// Turns it on or off. What it says is what macOS made of it, or nil when you've changed your mind in the meantime.
    func turn(_ on: Bool) async -> Bool? {
        isOn = on
        changes += 1
        last += 1
        let mine = last
        let now = await onTheSide { [turnIt, answer] in
            turnIt(on)
            return answer()
        }
        changes -= 1
        guard mine == last else { return nil }
        if now != isOn { isOn = now }
        return now
    }

    /// The first time: on, unless you've decided already. (You may have switched it on yourself, or off in System Settings.)
    /// False when macOS wouldn't.
    func turnOnOnce() async -> Bool {
        let worked = await onTheSide {
            let undecided: [SMAppService.Status] = [.notRegistered, .notFound]
            guard undecided.contains(SMAppService.mainApp.status) else { return true }
            do { try BackgroundMode.setOpensAtLogin(true) } catch { return false }
            return true
        }
        await look()
        return worked
    }

    private func onTheSide(_ work: @escaping @Sendable () -> Bool) async -> Bool {
        await withCheckedContinuation { go in side.async { go.resume(returning: work()) } }
    }
}

/// Listy opens when you log in, so your paper is up before you ask for it. That's switched on for you once, and after that
/// the switch is yours.
@MainActor
enum LoginItem {
    private static var watch: AnyCancellable?

    /// Whether to switch it on now: once, when you're set up, for an app in an Applications folder. Never with sample data.
    nonisolated static func isDue(_ c: Config, demo: Bool, app: String, home: String = NSHomeDirectory()) -> Bool {
        guard !demo, c.onboardingDone, !c.loginItemSet else { return false }
        return isInstalled(app, home: home)
    }

    private nonisolated static func isInstalled(_ app: String, home: String) -> Bool {
        app.hasPrefix("/Applications/") || app.hasPrefix(home + "/Applications/")
    }

    /// What to say when the switch didn't do what you asked, or nil when it did. (Once you've turned Listy off in System
    /// Settings, macOS only lets you turn it on again there.)
    nonisolated static func trouble(wanted: Bool, isOn: Bool, app: String, home: String = NSHomeDirectory()) -> String? {
        guard wanted != isOn else { return nil }
        if wanted, !isInstalled(app, home: home) { return "Couldn't change this. Move the app to your Applications folder and try again." }
        return "macOS didn't change this. Turn Listy \(wanted ? "on" : "off") in System Settings, under General, Login Items."
    }

    /// Straight away if you're set up, or else as soon as you are.
    static func start(_ store: ConfigStore) {
        // (So Settings knows it before you open them.)
        Task(priority: .utility) { await AtLogin.shared.look() }
        watch = store.$config.map(\.onboardingDone)
            .removeDuplicates()
            .filter { $0 }
            .receive(on: RunLoop.main)
            .sink { [weak store] _ in if let store { switchOn(store) } }
    }

    private static func switchOn(_ store: ConfigStore) {
        guard isDue(store.config, demo: store.demo, app: Bundle.main.bundlePath) else { return }
        Task {
            guard await AtLogin.shared.turnOnOnce() else { return }   // The next start tries again.
            store.config.loginItemSet = true
        }
    }
}

extension Config {
    /// Settings as last saved, for places outside SwiftUI (the app delegate).
    static func stored() -> Config {
        guard let d = UserDefaults.standard.data(forKey: "config"),
              let c = try? JSONDecoder().decode(Config.self, from: d) else { return .fresh() }
        return c
    }
}

/// Opened from the .dmg, and then from Applications: macOS runs both, with everything on your desktop twice, and each writes
/// its own settings over the other's. The one you opened last stays.
enum OneListy {
    struct Copy: Equatable {
        var pid: pid_t
        var path: String?
        var since: Date?
    }

    /// The ones that were open already, from somewhere else. (Two that start together don't close each other.)
    static func older(_ running: [Copy], than me: Copy) -> [Copy] {
        running.filter { c in
            guard c.pid != me.pid, c.path != me.path else { return false }
            if let a = c.since, let b = me.since, a != b { return a < b }
            return c.pid < me.pid
        }
    }

    /// Asks them to quit, so they save what they have, and waits for that a moment.
    @MainActor static func closeOthers() {
        guard Storage.isTheApp, let id = Bundle.main.bundleIdentifier else { return }
        func copy(_ a: NSRunningApplication) -> Copy { Copy(pid: a.processIdentifier, path: a.bundleURL?.standardizedFileURL.path, since: a.launchDate) }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        let others = older(running.map(copy), than: copy(.current)).map(\.pid)
        for a in running where others.contains(a.processIdentifier) { a.terminate() }
        let end = Date().addingTimeInterval(3)
        while others.contains(where: { kill($0, 0) == 0 }), Date() < end { usleep(50_000) }
    }
}

// MARK: - Notices, and the buttons on them

/// Listy's notices. Most have buttons, so there's nothing to open: Done, In an hour, Start timer.
enum Notice {
    /// macOS's notification center. (The unit tests have none: they aren't an app macOS shows notices for, and asking for it
    /// would stop them.)
    static var center: UNUserNotificationCenter? {
        Bundle.main.bundlePath.hasSuffix(".app") ? UNUserNotificationCenter.current() : nil
    }

    // The kinds with buttons: a reminder about a task, and the timer's end, on a task or on nothing in particular.
    static let task = "task"
    static let taskRound = "task-round"
    static let round = "round"
    /// The timer's own notice.
    static let timeUp = "cook-end"

    enum Button: String, CaseIterable {
        case done, later, timer, again

        var title: String {
            switch self {
            case .done: return "Done"
            case .later: return "In an hour"
            case .timer: return "Start timer"
            case .again: return "10 more minutes"
            }
        }

        var symbol: String {
            switch self {
            case .done: return "checkmark"
            case .later: return "clock"
            case .timer: return "timer"
            case .again: return "plus"
            }
        }
    }

    static func buttons(_ kind: String) -> [Button] {
        switch kind {
        case task: return [.done, .later, .timer]
        case taskRound: return [.done, .again]
        case round: return [.again]
        default: return []
        }
    }

    /// What touches your tasks waits until your Mac is unlocked. (Ten more minutes on the timer doesn't.)
    static func options(_ button: Button) -> UNNotificationActionOptions {
        button == .again ? [] : [.authenticationRequired]
    }

    /// Tells macOS which buttons there are, and who answers them. Once, when Listy starts.
    static func start(answers delegate: UNUserNotificationCenterDelegate) {
        guard let center else { return }
        center.delegate = delegate
        let kinds = [task, taskRound, round].map { kind in
            // (None of them opens Listy.)
            let actions = buttons(kind).map { b in
                UNNotificationAction(identifier: b.rawValue, title: b.title, options: options(b), icon: UNNotificationActionIcon(systemImageName: b.symbol))
            }
            return UNNotificationCategory(identifier: kind, actions: actions, intentIdentifiers: [], options: [])
        }
        center.setNotificationCategories(Set(kinds))
    }

    /// What a press on a notice, or on one of its buttons, does.
    enum Answer: Equatable {
        case done(String)
        /// The same notice again, an hour from now.
        case later(String)
        case timer(String)
        /// Ten more minutes on this task, or on nothing in particular.
        case again(String?)
        /// The task's card.
        case card(String)
        /// Exam Prep, on this exam.
        case prep(String?)
        case page(Page)
        /// The timer's own page.
        case clock
        /// Just Listy.
        case window
        case nothing
    }

    /// Decides it, from which button it was and what the notice is about.
    static func answer(_ action: String, _ info: [String: String]) -> Answer {
        let key = info["task"]
        if let button = Button(rawValue: action) {
            if button == .again { return .again(key) }
            guard let key else { return .nothing }
            switch button {
            case .done: return .done(key)
            case .later: return .later(key)
            case .timer: return .timer(key)
            case .again: return .again(key)
            }
        }
        // (Closing one, or a button from another version, does nothing.)
        guard action == UNNotificationDefaultActionIdentifier else { return .nothing }
        switch info["tab"] {
        case "report": return .page(.report)
        case "prep": return .prep(key)
        case "cook": return key.map { Answer.card($0) } ?? .clock
        default: return key.map { Answer.card($0) } ?? .window
        }
    }

    /// What a notice carries, as plain words.
    static func words(_ info: [AnyHashable: Any]) -> [String: String] {
        var out: [String: String] = [:]
        for (k, v) in info {
            if let k = k as? String, let v = v as? String { out[k] = v }
        }
        return out
    }

    /// When one was last answered.
    @MainActor private(set) static var answered = Date.distantPast

    @MainActor static func act(_ answer: Answer) {
        guard answer != .nothing else { return }
        answered = Date()
        let app = AppModel.shared
        guard app.gate?.isOpen == true else {
            // Nobody's signed in, so none of it works. A click on the notice itself opens Listy, which says so.
            switch answer {
            case .done, .later, .timer, .again: break
            default: app.open()
            }
            return
        }
        // (If the press is what opened Listy, your tasks are read first.)
        app.engine?.start()
        Demo.log("notice answered")
        switch answer {
        case .done(let key): if let g = app.task(key), isAbout(key, g) { app.finish(g) }
        case .later(let key): if let g = app.task(key) { Reminders.again(g) }
        case .timer(let key): if let g = app.task(key) { app.focus(on: g) }
        case .again(let key): another(key)
        case .card(let key): app.showTask(key)
        case .prep(let key): app.showPrep(key)
        case .page(let page): app.show(page)
        case .clock:
            app.show(.today)
            app.cook?.showing = true
        case .window: app.open()
        case .nothing: break
        }
    }

    /// Whether a notice with this key was about exactly this task, and not about an earlier date of one that repeats. (An event
    /// that has moved since is still the one.)
    static func isAbout(_ key: String, _ g: DeadlineGroup) -> Bool {
        g.taskKey == key || g.entries.contains { $0.id == key } || !key.hasPrefix("manual:")
    }

    /// Ten more minutes. (You may have started on something else since: that makes way.)
    @MainActor private static func another(_ key: String?) {
        guard let cook = AppModel.shared.cook else { return }
        if cook.ticketKey != key {
            cook.putAway()
            cook.pick(key: key, title: key.flatMap { AppModel.shared.task($0)?.title })
        }
        cook.again(10)
    }
}

// MARK: - Deadline reminders

enum ReminderLead: String, Codable, CaseIterable, Identifiable {
    case off, hour, day, both

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Off"
        case .hour: return "1 hour before"
        case .day: return "1 day before"
        case .both: return "1 day and 1 hour before"
        }
    }

    var offsets: [TimeInterval] {
        switch self {
        case .off: return []
        case .hour: return [3600]
        case .day: return [86_400]
        case .both: return [86_400, 3600]
        }
    }
}

enum Reminders {
    static func requestPermission() async -> Bool {
        guard let center = Notice.center else { return false }
        return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Nobody's signed in to Listy: no notices about your tasks, waiting or on the screen.
    @MainActor static func clear() {
        // (A list that's still being set isn't, any more.)
        rounds += 1
        guard let center = Notice.center else { return }
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    /// Counts the lists of notices, so an older one that's still being set never lands after a newer one.
    @MainActor private static var rounds = 0

    /// Reminders you asked to have again, by their task's key.
    static let againPrefix = "again-"

    /// Which of the notices that are waiting make room for a new list: all of them, except the timer's, and the ones you
    /// asked to have again for a task that's still open. (`open` is nil while your tasks haven't been read yet.)
    static func stale(_ waiting: [String], open: Set<String>?) -> [String] {
        waiting.filter { id in
            if id == Notice.timeUp { return false }
            guard id.hasPrefix(againPrefix), let open else { return !id.hasPrefix(againPrefix) }
            return !open.contains(String(id.dropFirst(againPrefix.count)))
        }
    }

    /// When a reminder comes up: this long before it's due. A task for a day, without a time, is due as that day ends. A day
    /// before that is midnight, when you're asleep, so it comes the morning before instead.
    static func moment(_ lead: TimeInterval, due: Date, allDay: Bool, cal: Calendar) -> Date {
        let days = Int(lead / 86_400)
        guard days > 0 else { return due.addingTimeInterval(-lead) }
        // (Whole days, so a clock that changes in between doesn't move it by an hour.)
        guard allDay else { return cal.date(byAdding: .day, value: -days, to: due) ?? due.addingTimeInterval(-lead) }
        // (Of several days, the last is what counts once the first is over.)
        let last = cal.startOfDay(for: due.addingTimeInterval(-1))
        let day = cal.date(byAdding: .day, value: -days, to: last) ?? last
        return cal.date(bySettingHour: morning, minute: 0, second: 0, of: day) ?? day
    }

    /// The hour a task without a time is brought up, the day before.
    static let morning = 9

    /// What a reminder that comes up at `moment` says: when it's due, from there.
    static func words(start: Date, due: Date, allDay: Bool, at moment: Date, cal: Calendar, fmt: Fmt) -> String {
        let left = due.timeIntervalSince(moment)
        if left < 60 { return left > -600 ? "Due now" : "Past due" }
        let tomorrow = cal.date(byAdding: .day, value: 1, to: moment) ?? moment
        let time: String = allDay ? "" : " at " + fmt.time(start)
        if allDay || left > 12 * 3600 {
            if cal.isDate(start, inSameDayAs: moment) { return "Due today" + time }
            if cal.isDate(start, inSameDayAs: tomorrow) { return "Due tomorrow" + time }
        }
        return "Due " + Countdown.text(to: due, now: moment) + (allDay ? "" : "," + time)
    }

    /// A reminder about a task: its name, when it's due, and buttons to answer it with.
    private static func content(_ g: DeadlineGroup, at moment: Date, cal: Calendar, fmt: Fmt) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = metaLine(g.course, g.title)
        content.body = words(start: g.start, due: g.due(cal: cal), allDay: g.allDay, at: moment, cal: cal, fmt: fmt)
        content.sound = .default
        content.categoryIdentifier = Notice.task
        content.userInfo = ["task": g.taskKey]
        return content
    }

    /// The same reminder in an hour. (It says how long there is by then.)
    @MainActor
    static func again(_ g: DeadlineGroup) {
        guard let center = Notice.center, let store = AppModel.shared.store else { return }
        let hour: TimeInterval = 3600
        let same = content(g, at: Date().addingTimeInterval(hour), cal: store.calendar, fmt: Fmt(tz: store.timeZone))
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: hour, repeats: false)
        center.add(UNNotificationRequest(identifier: againPrefix + g.taskKey, content: same, trigger: trigger))
        Sounds.play(.hold)
    }

    /// Replaces this app's scheduled notifications: deadline reminders, exam heads-ups, the daily report and the weekly
    /// shift report. The focus timer's own notice is left alone, and so is one you asked to have again. macOS keeps at most
    /// 64, so the nearest come first. `incomplete`: something couldn't be read, so the daily report doesn't promise a free day.
    @MainActor
    static func schedule(groups: [DeadlineGroup], anytime: [DeadlineGroup] = [], completions: CompletionStore, config: Config, cal: Calendar, tz: TimeZone,
                         incomplete: Bool = false) {
        guard let center = Notice.center else { return }
        let batch = list(groups: groups, anytime: anytime, completions: completions, config: config, cal: cal, tz: tz, incomplete: incomplete)

        // What's waiting is replaced, and notices still on the screen go once their task is done.
        let waits = groups.filter { $0.isTask && !completions.isDone($0) && !completions.isVoided($0) }
        let open: Set<String>? = groups.isEmpty ? nil : Set(waits.map { $0.taskKey })
        let finished = Set(groups.filter { completions.isDone($0) }.map { $0.taskKey })
        rounds += 1
        let mine = rounds
        center.getPendingNotificationRequests { pending in
            let waiting = pending.map { $0.identifier }
            Task { @MainActor in
                guard mine == Reminders.rounds else { return }
                Reminders.replace(Reminders.stale(waiting, open: open), with: batch, in: center)
            }
        }
        guard !finished.isEmpty else { return }
        center.getDeliveredNotifications { shown in
            let over = shown.filter { n in (n.request.content.userInfo["task"] as? String).map { finished.contains($0) } ?? false }
            if !over.isEmpty { center.removeDeliveredNotifications(withIdentifiers: over.map { $0.request.identifier }) }
        }
    }

    /// The notices to set, from what's on your list now.
    @MainActor
    static func list(groups: [DeadlineGroup], anytime: [DeadlineGroup] = [], completions: CompletionStore, config: Config, cal: Calendar, tz: TimeZone,
                     incomplete: Bool = false, now: Date = Date()) -> [UNNotificationRequest] {
        let fmt = Fmt(tz: tz)
        var requests: [UNNotificationRequest] = []

        func add(_ id: String, _ content: UNNotificationContent, at date: Date) {
            guard date > now else { return }
            var c = cal
            c.timeZone = tz
            var comps = c.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            // (Or macOS takes them as your Mac's own time, which can be another one when you travel.)
            comps.timeZone = tz
            requests.append(UNNotificationRequest(identifier: id, content: content,
                                                  trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }

        func plain(_ title: String, _ body: String, _ info: [String: String]) -> UNNotificationContent {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.userInfo = info
            return content
        }

        // Daily report
        if config.dailyReport, let at = nextTime(minute: config.dailyReportMinute, weekday: nil, cal: cal, now: now) {
            let body: String = dailyWords(groups: groups, anytime: anytime, completions: completions, cal: cal, now: now, shows: at, incomplete: incomplete)
            add("report-daily", plain("Daily report", body, ["tab": "report"]), at: at)
        }

        // Weekly shift report
        let day = config.reportDay
        if let at = nextTime(minute: day.hour * 60, weekday: day.weekday, cal: cal, now: now) {
            let body: String
            if at.timeIntervalSince(now) < 86_400 {
                body = Report.weekly(day, groups: groups, anytime: anytime, completions: completions, config: config, cal: cal, now: at.addingTimeInterval(-60)).notificationBody
            } else {
                body = day.looksAhead ? "Here's the week ahead on the rail." : "Here's how your week went on the rail."
            }
            add("report-weekly", plain(day.looksAhead ? "The week ahead" : "Your shift report", body, ["tab": "report"]), at: at)
        }

        let stations = Stations.list(config)
        // (One on hold is only left alone until then. What comes after is set now: Listy may not be open when the hold is over.)
        let tasks = groups
            .filter { $0.isTask && !completions.isDone($0) && !completions.isVoided($0) && $0.due(cal: cal) > now }
            .sorted { $0.due(cal: cal) < $1.due(cal: cal) }

        // Exam heads-up: a reminder to start reviewing a set number of days before. It opens the exam's prep pack.
        if config.examHeadsUpDays > 0 {
            for g in tasks where Stations.isExam(g, in: stations) && requests.count < 20 {
                guard let d = cal.date(byAdding: .day, value: -config.examHeadsUpDays, to: cal.startOfDay(for: g.start)),
                      let at = cal.date(bySettingHour: config.examHeadsUpMinute / 60, minute: config.examHeadsUpMinute % 60, second: 0, of: d),
                      !completions.isHeld(g, now: at) else { continue }
                let n = config.examHeadsUpDays
                let name: String = metaLine(g.course, g.title)
                let dayWord: String = n == 1 ? "day" : "days"
                let when: String = fmt.string(g.start, g.allDay ? "EEEE, MMM d" : "EEEE, MMM d 'at' h:mm a")
                let body: String = "\(name) is in \(n) \(dayWord), on \(when)."
                add("exam-" + g.taskKey, plain("Time to start reviewing", body, ["tab": "prep", "task": g.taskKey]), at: at)
            }
        }

        // Deadline reminders
        var count = 0
        for g in tasks {
            let due = g.due(cal: cal)
            for offset in config.reminderLead.offsets {
                guard count < 40 else { break }
                let fire = moment(offset, due: due, allDay: g.allDay, cal: cal)
                guard fire > now, !completions.isHeld(g, now: fire) else { continue }
                add("due-\(count)-\(Int(fire.timeIntervalSince1970))", content(g, at: fire, cal: cal, fmt: fmt), at: fire)
                count += 1
            }
        }
        return requests
    }

    /// All in one go, so nothing else is scheduled halfway through.
    @MainActor
    private static func replace(_ old: [String], with new: [UNNotificationRequest], in center: UNUserNotificationCenter) {
        center.removePendingNotificationRequests(withIdentifiers: old)
        for r in new { center.add(r) }
    }

    /// What the daily report's notice says. macOS shows it as it was written, so it goes by the time it `shows`: what's due
    /// this afternoon has slipped by the evening, unless you finish it, and then all of these are written again.
    @MainActor
    static func dailyWords(groups: [DeadlineGroup], anytime: [DeadlineGroup] = [], completions: CompletionStore, cal: Calendar, now: Date, shows: Date,
                           incomplete: Bool) -> String {
        guard cal.isDate(shows, inSameDayAs: now) else {
            return "Your daily report is ready: what you finished today and what's due tomorrow."
        }
        let day: String = Report.daily(groups: groups, anytime: anytime, completions: completions, cal: cal, now: shows).summary
        return incomplete ? day + " (Listy couldn't read everything, so something may be missing.)" : day
    }

    /// The next time it's this clock time (minutes after midnight), on a given weekday if one is set (1 = Sunday).
    static func nextTime(minute: Int, weekday: Int?, cal: Calendar, now: Date) -> Date? {
        let today = cal.startOfDay(for: now)
        for i in 0..<8 {
            guard let d = cal.date(byAdding: .day, value: i, to: today) else { continue }
            if let weekday, cal.component(.weekday, from: d) != weekday { continue }
            if let t = cal.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: d), t > now { return t }
        }
        return nil
    }
}

// MARK: - What the widgets show

enum SnapshotBuilder {
    static func hex(_ s: SourceKind) -> UInt32 {
        switch s {
        case .apple: return 0x6B7078
        case .manual: return 0x00703C
        }
    }

    @MainActor
    static func build(groups: [DeadlineGroup], completions: CompletionStore, config: Config, cal: Calendar) -> WidgetSnapshot {
        let o = Overview.compute(groups: groups, completions: completions, config: config, cal: cal)
        let now = Date()
        func item(_ g: DeadlineGroup) -> WidgetItem {
            WidgetItem(id: g.taskKey, title: g.title, course: g.course, due: g.start, allDay: g.allDay,
                       kind: g.kind, colorHex: hex(g.lead.source))
        }
        // Same tickets as the rail: nothing held or voided, and one date per repeating task.
        let upcoming = Rail.tickets(groups: groups, completions: completions, config: config, cal: cal, now: now)
            .filter { $0.due(cal: cal) > now }
            .prefix(8)
            .map(item)
        return WidgetSnapshot(generatedAt: now, timeZoneID: config.timeZoneID, rangeTitle: config.overviewRange.title,
                              completed: o.completed.count, pending: o.pending.count, missing: o.missing.count,
                              upcoming: Array(upcoming), overdue: o.missing.filter { !completions.isParked($0, now: now) }.prefix(4).map(item))
    }
}

// MARK: - Settings section

struct BackgroundSettingsSection: View {
    @EnvironmentObject var store: ConfigStore
    @ObservedObject private var login = AtLogin.shared
    @State private var loginError: String?

    var body: some View {
        Section("Without the window") {
            Toggle(isOn: Binding(get: { login.isOn }, set: { on in opensAtLogin(on) })) {
                SettingLabel("Open at login", "power")
            }
            .help("Your paper goes up when you log in, without Listy's window")
            .task { await login.look() }
            // (You can change it in System Settings too, while this is open.)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task {
                    await login.look()
                    if login.isOn { loginError = nil }
                }
            }
            if let loginError { HelpText(loginError, tint: Theme.gold) }
            Toggle(isOn: $store.config.keepInMenuBar) {
                SettingLabel("Keep running in the menu bar", "menubar.rectangle")
            }
            .help("Closing the window leaves your paper, your reminders and syncing on")
            if store.config.keepInMenuBar {
                Toggle(isOn: $store.config.hideDockIcon) {
                    SettingLabel("Never in the Dock", "dock.rectangle")
                }
                .help("Listy's icon is only there while its window is open. With this on, not even then")
            }
        }
        .onChange(of: store.config.hideDockIcon) { _, _ in DockIcon.shared.update() }
        .onChange(of: store.config.keepInMenuBar) { _, keep in
            if !keep && store.config.hideDockIcon {
                store.config.hideDockIcon = false
            }
            DockIcon.shared.update()
        }
    }

    private func opensAtLogin(_ on: Bool) {
        Task {
            guard let now = await login.turn(on) else { return }
            loginError = LoginItem.trouble(wanted: on, isOn: now, app: Bundle.main.bundlePath)
            // (From here on it's your choice.)
            if loginError == nil { store.config.loginItemSet = true }
        }
    }
}
