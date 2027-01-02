import SwiftUI
import AppKit
import Combine

// One task on a ticket of its own, floating beside your pointer: read it, tick its steps, write on it, start the timer, be
// done with it. It comes up over whatever you're doing, from the desktop, the menu bar, the quick bar or a notice, so
// Listy's window never has to open for a task.

// MARK: - Where it goes

/// Where the card goes: beside the pointer, and all of it on the pointer's screen. No windows here, so it can be tested.
/// (Screen points, with y going up.)
enum CardPlace {
    static let width: CGFloat = 300
    /// How tall a ticket its window has room for from the start. (A long list of steps scrolls inside it. One with a long title,
    /// a full note and the timer on it too is taller, and so is its window then.)
    static let tallest: CGFloat = 660
    /// Room around the ticket in its window, for its shadow.
    static let room: CGFloat = 32
    /// Between the pointer and the ticket, and between the ticket and the edge of the screen.
    static let gap: CGFloat = 14
    static let edge: CGFloat = 8
    /// How far down the ticket the pointer is.
    static let reach: CGFloat = 30

    /// To the right of the pointer, or to its left where there's no room.
    static func frame(_ size: CGSize, pointer: NSPoint, screen: NSRect) -> NSRect {
        let right = pointer.x + gap, left = pointer.x - gap - size.width
        let least = screen.minX + edge, most = screen.maxX - edge - size.width
        let x = right <= most || left < least ? right : left
        let there = NSRect(x: max(least, min(x, most)), y: pointer.y + reach - size.height, width: size.width, height: size.height)
        return settled(there, on: screen)
    }

    /// The same ticket, up or down until all of it shows. (If it's too tall for the screen, its top does.)
    static func settled(_ ticket: NSRect, on screen: NSRect) -> NSRect {
        var t = ticket
        t.origin.y = min(max(t.minY, screen.minY + edge), screen.maxY - edge - t.height)
        return t
    }

    /// Its window: the ticket at the top, with room to grow downwards. (What's empty is see-through, to the mouse too.) It's on
    /// whole points, which the pointer isn't: its words are sharp there, and macOS leaves the window where it's put.
    static func window(_ ticket: NSRect) -> NSRect {
        let height = max(tallest, ticket.height.rounded(.up)) + room * 2
        return NSRect(x: (ticket.minX - room).rounded(), y: (ticket.maxY + room).rounded() - height, width: ticket.width + room * 2, height: height)
    }

    /// The ticket in that window, at the height it is now.
    static func ticket(in window: NSRect, height: CGFloat) -> NSRect {
        NSRect(x: window.minX + room, y: window.maxY - room - height, width: window.width - room * 2, height: height)
    }

    /// Which screen the pointer is on, or the nearest one. (Pushed against an edge, it's a hair outside.)
    static func screen(_ pointer: NSPoint, among screens: [NSRect]) -> Int? {
        func away(_ r: NSRect) -> CGFloat {
            let x: CGFloat = max(r.minX - pointer.x, 0, pointer.x - r.maxX)
            let y: CGFloat = max(r.minY - pointer.y, 0, pointer.y - r.maxY)
            return hypot(x, y)
        }
        return screens.indices.min { away(screens[$0]) < away(screens[$1]) }
    }
}

// MARK: - Finding a task, and moving it

enum TaskFind {
    /// The task with this key. When none has it any more its other names are tried: a school task can have taken in your own
    /// one (they were the same), and a repeating task can be on another day now. Then it's the next date still open.
    static func group(_ key: String, in groups: [DeadlineGroup], isOpen: (DeadlineGroup) -> Bool = { _ in true }) -> DeadlineGroup? {
        if let g = groups.first(where: { $0.taskKey == key }) { return g }
        if let g = groups.first(where: { g in g.entries.contains { $0.id == key } }) { return g }
        guard key.hasPrefix("manual:") else { return moved(key, in: groups) }
        let series = ManualTask.seriesID(of: key)
        let dates = groups.filter { $0.series == series || $0.lead.id == series }
        return dates.first(where: isOpen) ?? dates.first
    }

    /// An event that's at another time in your calendar than when this was its key. (The time is in it. Each date of one that
    /// repeats is a task of its own, and of two with the same name it can't be told which it was: those are never it.)
    static func moved(_ key: String, in groups: [DeadlineGroup]) -> DeadlineGroup? {
        guard let event = AppleCalendarService.event(key) else { return nil }
        let there = groups.filter { g in
            g.entries.contains { $0.source == .apple && $0.repeats == false && (AppleCalendarService.event($0.id) == event || $0.externalID == event) }
        }
        return there.count == 1 ? there.first : nil
    }

    /// The ones of these that are still to be done, as they are now. (Meanwhile one may have been put on hold or deleted.)
    @MainActor static func still(_ all: [DeadlineGroup], engine: SyncEngine, completions: CompletionStore) -> [DeadlineGroup] {
        known(all, in: engine.groups + engine.anytime).filter { !completions.isDone($0) && !completions.isParked($0) }
    }

    static func known(_ all: [DeadlineGroup], in groups: [DeadlineGroup]) -> [DeadlineGroup] {
        all.compactMap { g in
            groups.first { $0.taskKey == g.taskKey } ?? groups.first { $0.entries.contains { $0.id == g.taskKey } } ?? moved(g.taskKey, in: groups)
        }
    }

    /// The same task as it is now, with what you've just changed on it. (A view keeps the one it was drawn with.)
    static func latest(_ g: DeadlineGroup, in groups: [DeadlineGroup]) -> DeadlineGroup {
        groups.first { $0.taskKey == g.taskKey } ?? moved(g.taskKey, in: groups) ?? g
    }
}

/// Changing when a task of your own is due.
enum TaskDates {
    /// The task, due then (nil: no due date). A repeating one goes on from there, unless it's only another time on the day
    /// that was `shown`: then it keeps all its dates.
    static func moved(_ task: ManualTask, to due: Date?, shown: Date? = nil, cal: Calendar) -> ManualTask {
        var t = task
        guard let due else {
            t.noDueDate = true
            t.repeatRule = nil
            return t
        }
        t.noDueDate = nil
        if let shown, onlyTime(task, shown: shown, to: due, cal: cal) {
            guard !t.allDay else { return t }
            let cal = task.days(cal)
            let at = cal.dateComponents([.hour, .minute], from: due)
            t.due = cal.date(bySettingHour: at.hour ?? 0, minute: at.minute ?? 0, second: 0, of: task.due) ?? task.due
            return t
        }
        t.due = t.allDay ? cal.startOfDay(for: due) : due
        t.zone = nil
        return t
    }

    /// Whether a repeating task only gets another time, on the day it's shown for.
    static func onlyTime(_ task: ManualTask, shown: Date, to due: Date?, cal: Calendar) -> Bool {
        guard let due, task.repeatRule != nil, !task.isUndated else { return false }
        return task.days(cal).isDate(due, inSameDayAs: shown)
    }

    /// The key it goes by. (A repeating task's has the day in it.)
    static func key(_ t: ManualTask, stations: [StationDef], cal: Calendar) -> String {
        t.entries(stations: stations, until: t.due, cal: cal).first?.id ?? t.id
    }
}

// MARK: - What's being written on it

/// The card that's up: which task it is, and what you're writing on it. That's kept however the card closes.
@MainActor
final class CardState: ObservableObject {
    /// (It changes when a repeating task moves to another day.)
    @Published private(set) var key: String
    /// The new title or note, while you're writing it.
    @Published var title: String?
    @Published var note: String?
    /// A step that isn't added yet.
    @Published var step = ""
    /// The day and time, while you're picking them.
    @Published var due: Date?
    /// What was offered for a task without a due date. (Only looked at, it isn't its due date.)
    private var offered: Date?
    /// The task as it was last seen, for when it goes away with the card still up.
    var seen: DeadlineGroup?

    init(key: String) { self.key = key }

    /// The task as it is now, or nil when it has gone.
    var group: DeadlineGroup? { AppModel.shared.task(key) }

    func keepTitle() {
        guard let words = title else { return }
        title = nil
        if let g = group { OwnWords.keep(title: words, on: g) }
    }

    func keepNote() {
        guard let words = note else { return }
        note = nil
        if let g = group ?? seen { OwnWords.keep(note: words, on: g) }
    }

    func keepStep() {
        guard !step.trimmed.isEmpty, let g = group ?? seen else { return }
        AppModel.shared.completions?.addStep(g, step)
        step = ""
    }

    /// Starts picking another day and time.
    func pickDue(_ g: DeadlineGroup, cal: Calendar) {
        due = g.undated ? ManualTask.blank(cal: cal).due : g.start
        offered = g.undated ? due : nil
    }

    /// Whether the day that's in the card is one you picked, and not only the one that was offered.
    var hasPicked: Bool { due != nil && due != offered }

    func keepDue() {
        guard let picked = due else { return }
        due = nil
        move(to: picked)
    }

    /// Another day and time for a task (nil: no due date), picked somewhere else than on its card.
    static func move(_ key: String, to date: Date?) { CardState(key: key).move(to: date) }

    func dropDue() {
        due = nil
        move(to: nil)
    }

    /// Everything that was typed. (The date last: a repeating task goes by another key after that.)
    func keepAll() {
        keepTitle()
        keepNote()
        keepStep()
        if !hasPicked { due = nil }
        keepDue()
    }

    private func move(to date: Date?) {
        let app = AppModel.shared
        guard let engine = app.engine, let completions = app.completions, let store = app.store,
              let g = group, let t = OwnWords.task(g) else { return }
        if date == nil && t.isUndated { return }
        if let date, !g.undated, date == g.start { return }
        let cal = store.calendar
        let moved = TaskDates.moved(t, to: date, shown: g.start, cal: cal), days = TaskNotes.groups(for: t, engine: engine)
        engine.saveManual(moved)
        // Another time on the same day: every date is still there, and so is this one.
        guard !TaskDates.onlyTime(t, shown: g.start, to: date, cal: cal) else { return }
        let name = TaskDates.key(moved, stations: Stations.list(store.config), cal: cal)
        // (What you wrote on its other dates stays too.)
        defer { completions.keepWords(from: days, on: TaskNotes.groups(for: moved, engine: engine)) }
        // A timer that's going for it goes on for it.
        app.cook?.follow(g.taskKey, to: name)
        if t.repeatRule != nil { offerBack(t, from: g.taskKey, to: name, undated: date == nil) }
        guard name != g.taskKey else { return }
        // Its sticky note stays where it is.
        if let place = DeskWindows.place(ofNote: g.taskKey) { DeskPlaces.shared.set("note:" + name, place) }
        // A repeating task on another day has another key. This card follows it, and what you did with it goes along.
        key = name
        completions.carry(from: g.taskKey, to: name)
    }

    /// All the dates of a repeating task went along, and the ones before are gone: that can be taken back.
    private func offerBack(_ t: ManualTask, from old: String, to new: String, undated: Bool) {
        let words: String = undated ? "No due date now: " : "All its dates moved: "
        DeskUndo.shared.offer(words + t.title, symbol: undated ? "infinity" : "calendar", label: undated ? "No due date" : "Moved") {
            let app = AppModel.shared
            // (Only its dates go back. What you've written on it since stays.)
            guard let engine = app.engine, var now = engine.manualTask(id: t.id) else { return }
            now.due = t.due
            now.noDueDate = t.noDueDate
            now.repeatRule = t.repeatRule
            now.zone = t.zone
            if let place = DeskWindows.place(ofNote: new) { DeskPlaces.shared.set("note:" + old, place) }
            let days = TaskNotes.groups(for: now, engine: engine)
            engine.saveManual(now)
            app.completions?.carry(from: new, to: old)
            app.completions?.keepWords(from: days, on: TaskNotes.groups(for: now, engine: engine))
            app.cook?.follow(new, to: old)
        }
    }
}

// MARK: - Its window

/// The card's window. It takes the keyboard without bringing Listy forward, and Esc puts it away.
final class CardPanel: NSPanel {
    var onEscape: @MainActor () -> Void = {}

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        // (A letter that's still being put together, in Chinese or Japanese, gets the key first.)
        let composing = (firstResponder as? NSTextView)?.hasMarkedText() ?? false
        if event.type == .keyDown, event.keyCode == 53, !composing {
            onEscape()
        } else {
            super.sendEvent(event)
        }
    }
}

/// One task on a card of its own, so you never need the main window for it.
@MainActor
final class TaskCard {
    static let shared = TaskCard()
    /// Over every window and over raised paper, but under menus and the names of symbols.
    static let level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)

    private var wrap: ((AnyView) -> AnyView)?
    private var panel: CardPanel?
    private var card: CardState?
    private var watch: Set<AnyCancellable> = []
    private var clicks: Any?
    private var opened = Date.distantPast
    /// How tall the ticket has just become, until its window has gone along.
    private var tall: CGFloat?

    /// The task that's on it.
    var key: String? { card?.key }

    // MARK: Signing in and out

    /// Listy is open to you, so cards can come up. `wrap` gives them the app's shared data.
    func start(wrap: @escaping (AnyView) -> AnyView) {
        self.wrap = wrap
        if Demo.isOn, CommandLine.arguments.contains("--demo-card") {
            runAfter(2.5) { [weak self] in self?.demo() }
        }
    }

    /// Someone signed out: the card goes, and no other can come up.
    func stop() {
        putAway(fading: false)
        wrap = nil
    }

    // MARK: Opening and closing

    /// Opens the card for a task, beside where you clicked. Another card that's up makes way for it.
    func open(_ key: String, at pointer: NSPoint = NSEvent.mouseLocation) {
        guard let wrap else { return }
        putAway(fading: false)
        let card = CardState(key: key)
        card.seen = card.group
        // (As tall as it wants to be, whatever its window is. For the moment that it's taller, what's too much hangs out at the
        // foot. Made to fit, it would be shorter in a small window and taller in a big one.)
        let ticket = TaskCardView(card: card).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        let view = DeskHosting(rootView: wrap(AnyView(ticket)))
        // (How tall it is with what's on it now. If that's off by a little, `measured` puts it right.)
        let height = max(120, view.fittingSize.height - CardPlace.room * 2)
        let spot = CardPlace.frame(CGSize(width: CardPlace.width, height: height), pointer: pointer, screen: Self.screen(pointer))
        let p = CardPanel(contentRect: CardPlace.window(spot), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.canHide = false
        p.isReleasedWhenClosed = false
        // Paper is light, whatever your Mac is, and so is the little calendar that opens from its date.
        p.appearance = NSAppearance(named: .aqua)
        p.isMovableByWindowBackground = true
        p.allowsToolTipsWhenApplicationIsInactive = true
        p.animationBehavior = .none
        p.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
        p.level = Self.level
        p.title = "Listy: " + (card.seen?.title ?? "task")
        p.onEscape = { [weak self] in self?.close() }
        p.contentView = view
        panel = p
        self.card = card
        opened = Date()
        follow(p)
        p.orderFrontRegardless()
        p.makeKey()
        Sounds.play(.peel)
        Demo.log("task card open")
    }

    /// Puts the card away. What was typed on it is kept.
    func close() { putAway(fading: true) }

    private func putAway(fading: Bool) {
        guard let p = panel, let card else { return }
        // (First of all: putting it away takes the keyboard from it, and that comes back here.)
        panel = nil
        self.card = nil
        tall = nil
        watch = []
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        card.keepAll()
        Demo.log("task card closed")
        guard fading else {
            p.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.12
            p.animator().alphaValue = 0
        }
        runAfter(0.13) { p.orderOut(nil) }
    }

    /// Clicking anywhere else puts it away.
    private func follow(_ p: CardPanel) {
        let center = NotificationCenter.default
        center.publisher(for: NSWindow.didResignKeyNotification, object: p)
            .sink { [weak self] _ in self?.lostKeyboard() }
            .store(in: &watch)
        center.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.close() }
            .store(in: &watch)
        // (A click in another app. One on Listy's own paper takes the keyboard, which is caught above.)
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    private func lostKeyboard() {
        guard let p = panel else { return }
        // (Not while it's still opening: the menu bar's panel is on its way out then, and takes the keyboard along.)
        if Date().timeIntervalSince(opened) < 0.3 {
            runAfter(0.12) { [weak self] in if self?.panel === p, !p.isKeyWindow { p.makeKey() } }
        } else {
            close()
        }
    }

    /// The ticket is taller or shorter now (a step more, the timer on it): it moves up if its foot would leave the screen.
    /// (It's told while macOS lays the window out. A window that's changed right then has to be laid out again, inside of that:
    /// so its window goes along a moment later.)
    func measured(_ height: CGFloat, on card: CardState) {
        guard height > 1, self.card === card else { return }
        let waiting = tall != nil
        tall = height
        if !waiting { DispatchQueue.main.async { [weak self] in self?.goAlong() } }
    }

    private func goAlong() {
        guard let p = panel, let height = tall else { return }
        tall = nil
        let ticket = CardPlace.ticket(in: p.frame, height: height)
        let screen = Self.screen(NSPoint(x: ticket.midX, y: ticket.maxY - 1))
        let to = CardPlace.window(CardPlace.settled(ticket, on: screen))
        // (More room at its foot first, which nobody sees. Then it moves, when it has to.)
        if abs(to.height - p.frame.height) > 0.5 {
            p.setFrame(NSRect(x: to.minX, y: p.frame.maxY - to.height, width: to.width, height: to.height), display: true)
        }
        guard abs(to.minY - p.frame.minY) > 0.5 else { return }
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || Date().timeIntervalSince(opened) < 0.3
        if still {
            p.setFrame(to, display: true)
        } else {
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.15
                p.animator().setFrame(to, display: true)
            }
        }
    }

    private static func screen(_ at: NSPoint) -> NSRect {
        let all = NSScreen.screens
        return CardPlace.screen(at, among: all.map(\.frame)).map { all[$0].visibleFrame } ?? DeskWindows.screen
    }

    // MARK: What its symbols do

    /// `on` is the card it was pressed on. (The tick takes a moment to draw. By then that card may be away, or another one up.)
    func use(_ tool: TaskTool, on card: CardState) {
        card.keepAll()
        guard let g = card.group else { return }
        let app = AppModel.shared
        func away() { if self.card === card { close() } }
        switch tool {
        case .done:
            away()
            app.finish(g)
        case .tomorrow:
            away()
            app.putOff(g)
        case .trash:
            away()
            app.delete(g)
        case .notForMe:
            away()
            app.notForMe(g)
        case .timer: app.focus(on: g)
        case .undone: app.completions?.undo(g.taskKey)
        case .back: app.completions?.release(g.taskKey)
        case .start, .stop: app.completions?.toggleFire(g)
        case .edit: break
        }
    }

    // MARK: Demo

    /// `--demo-card` opens the first task's card. A word after it picks another: `quiz` (steps and a link), `mine`, `long`,
    /// `timer`, `done`, or `gone` (it goes away while you're looking).
    private func demo() {
        let app = AppModel.shared
        guard let engine = app.engine, let completions = app.completions, let store = app.store else { return }
        let cal = store.calendar
        let first = Rail.tickets(groups: engine.groups, completions: completions, config: store.config, cal: cal).first
        let mine = engine.groups.first { DeskPick.isMine($0) }
        switch Demo.argument("--demo-card") ?? "" {
        case "quiz":
            if let g = engine.groups.first(where: { $0.title.hasPrefix("Quiz 4") }) { open(g.taskKey) }
        case "mine":
            if let mine { open(mine.taskKey) }
        case "long":
            var t = ManualTask.blank(cal: cal)
            t.id = "manual:demo-long"
            t.title = "Finish the group report on market structures, with the charts, the references and a one-page summary for the class"
            t.note = "Ana has the numbers. Print two copies, and bring the consent forms too."
            engine.saveManual(t)
            if let g = app.task(t.id) { for i in 1...14 { completions.addStep(g, "Part \(i) of the report") } }
            open(t.id)
        case "timer":
            guard let first else { return }
            app.focus(on: first)
            open(first.taskKey)
        case "done":
            guard let first else { return }
            completions.toggle(first, cal: cal)
            open(first.taskKey)
        case "gone":
            guard let mine, let t = engine.manualTask(for: mine) else { return }
            open(mine.taskKey)
            runAfter(1.2) { engine.deleteManual(id: t.id) }
        default:
            if let first { open(first.taskKey) }
        }
    }
}

// MARK: - The ticket

/// What's on the card, printed on order ticket paper.
struct TaskCardView: View {
    @ObservedObject var card: CardState
    /// Held still, for a picture of it.
    var still = false
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore
    /// (It looks at the clock once a minute, and the countdown on the ticket goes with it.)
    @EnvironmentObject var kitchen: Kitchen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.railLook) private var look
    private var style: TicketStyle { look.ticket }
    /// It drops into place.
    @State private var down = false

    var body: some View {
        let calm = reduceMotion || still || down
        Group {
            if let g = card.group { ticket(g) } else { gone }
        }
        .padding(EdgeInsets(top: 16, leading: 16, bottom: 20, trailing: 16))
        .frame(width: CardPlace.width, alignment: .leading)
        .foregroundStyle(style.print)
        .environment(\.onPaper, true)
        // Printed paper is light in Dark Mode too, and so is everything on it.
        .environment(\.colorScheme, .light)
        .background { paper }
        .contentShape(Rectangle())
        .onTapGesture { penDown() }
        .onGeometryChange(for: CGFloat.self) { proxy in proxy.size.height } action: { h in if !still { TaskCard.shared.measured(h, on: card) } }
        .onChange(of: card.group, initial: true) { _, now in if let now { card.seen = now } }
        .scaleEffect(calm ? 1 : 0.97, anchor: .top)
        .rotationEffect(.degrees(calm ? 0 : -1.4), anchor: .top)
        .offset(y: calm ? 0 : -8)
        .opacity(still || down ? 1 : 0)
        .padding(CardPlace.room)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.3, dampingFraction: 0.72)) { down = true }
        }
        .accessibilityAction(.escape) { TaskCard.shared.close() }
    }

    /// Its paper, with a deeper shadow than on the rail: it's floating over your windows.
    private var paper: some View {
        TicketPaper(seed: PaperTone.seed(card.key))
            .shadow(color: Color.black.opacity(0.22), radius: 13, y: 8)
    }

    /// A click on bare paper: the pen goes down, and what you wrote is kept.
    private func penDown() {
        NSApp.keyWindow?.makeFirstResponder(nil)
        card.keepDue()
    }

    // MARK: Its parts

    private func ticket(_ g: DeadlineGroup) -> some View {
        let fmt = Fmt(tz: store.timeZone)
        let closed = completions.isDone(g)
        let tools = TaskTool.row(TaskTool.moment(g, completions))
        return VStack(alignment: .leading, spacing: 9) {
            head(g, closed: closed)
            TicketRule()
            VStack(alignment: .leading, spacing: 5) {
                title(g, closed: closed)
                when(g, fmt, closed: closed)
                said(g, fmt, closed: closed)
            }
            if g.isTask { TaskSteps(group: g, draft: $card.step, adds: !closed) }
            TaskNote(group: g, draft: $card.note) { card.keepNote() }
            if let cook = AppModel.shared.cook { TimerStrip(cook: cook, key: g.taskKey) }
            if closed { stamp }
            if !tools.isEmpty {
                TicketRule()
                TaskTools(group: g) { [card] tool in TaskCard.shared.use(tool, on: card) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(g.title + ", " + (g.undated ? "no due date" : Countdown.text(to: g.due(cal: store.calendar))))
    }

    /// Its class in highlighter, what kind of work it is, and how long you have.
    private func head(_ g: DeadlineGroup, closed: Bool) -> some View {
        let station = Rail.station(g, Stations.list(store.config))
        let kind: String = style.room == nil ? station.name.uppercased() : station.name
        let now = Date()
        let due = g.due(cal: store.calendar)
        let words: String = g.undated ? "Anytime" : Countdown.text(to: due, now: now)
        let countdown: String = style.room == nil ? words.uppercased() : words
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(g.course ?? kind)
                .padding(.horizontal, style.room == nil ? 4 : 0)
                .padding(.vertical, 1)
                .background { if style.room == nil { HighlighterShape().fill(station.marker) } }
            if g.course != nil { Text(kind).font(style.font(10.5, weight: .medium)).opacity(style.faint(0.62)) }
            Spacer(minLength: Space.xs)
            if !closed {
                Text(countdown)
                    .foregroundStyle(style.countdown(due: due, undated: g.undated, now: now))
                    .fixedSize()
            }
        }
        .font(style.font(10.5, weight: .bold))
        .lineLimit(1)
    }

    /// A task of your own can be renamed right there.
    @ViewBuilder private func title(_ g: DeadlineGroup, closed: Bool) -> some View {
        let font: Font = style.font(15.5, weight: .semibold)
        let words = Text(g.title)
            .font(font)
            .strikethrough(closed)
            .multilineTextAlignment(.leading)
            .lineLimit(6)
            .fixedSize(horizontal: false, vertical: true)
        if !closed, OwnWords.task(g) != nil {
            WriteInPlace(hint: "What do you need to do?", words: g.title, draft: $card.title, font: font, ink: style.print, keep: { card.keepTitle() }) { words }
                .help(card.title == nil ? "Click to change it" : "")
        } else {
            words.textSelection(.enabled)
        }
    }

    /// When it's due, and where it came from.
    private func when(_ g: DeadlineGroup, _ fmt: Fmt, closed: Bool) -> some View {
        HStack(spacing: 6) {
            if card.due != nil {
                picking(g)
            } else {
                if !closed, OwnWords.task(g) != nil {
                    Button { card.pickDue(g, cal: store.calendar) } label: {
                        dueWords(g, fmt).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Change when it's due")
                } else {
                    dueWords(g, fmt)
                }
                Spacer(minLength: 0)
                ForEach(SourceLink.of(g)) { link in ToolButton(symbol: link.symbol, name: link.name) { link.open() } }
            }
        }
        .frame(minHeight: 28)
    }

    private func dueWords(_ g: DeadlineGroup, _ fmt: Fmt) -> some View {
        let words: String = g.undated ? "No due date" : fmt.string(g.start, g.allDay ? "EEE, MMM d" : "EEE, MMM d 'at' h:mm a")
        return HStack(spacing: 6) {
            Symbol(g.undated ? "infinity" : "calendar").font(.system(size: 10.5, weight: .semibold)).opacity(0.6)
            Text(words).font(style.font(11.5, weight: .medium))
            if let rule = g.repeatRule {
                Image(systemName: "repeat").font(.system(size: 10, weight: .bold)).opacity(0.6).named(rule.label)
            }
        }
    }

    /// Another day and time. (Your own tasks only.)
    private func picking(_ g: DeadlineGroup) -> some View {
        let picked = Binding(get: { card.due ?? g.start }, set: { card.due = $0 })
        return HStack(spacing: 6) {
            DatePicker("Due", selection: picked, displayedComponents: g.allDay ? [.date] : [.date, .hourAndMinute])
                .datePickerStyle(.field)
                .labelsHidden()
                .controlSize(.small)
                .environment(\.timeZone, store.timeZone)
                .environment(\.calendar, store.calendar)
            Spacer(minLength: 0)
            if !g.undated { ToolButton(symbol: "infinity", name: "No due date") { card.dropDue() } }
            ToolButton(symbol: "checkmark", name: "Keep this date") { card.keepDue() }
                .keyboardShortcut(.defaultAction)
        }
    }

    /// Where it stands, and what your calendar says about it.
    @ViewBuilder private func said(_ g: DeadlineGroup, _ fmt: Fmt, closed: Bool) -> some View {
        if let s = Standing.of(g, completions: completions, fmt: fmt) {
            Label { Text(s.text) } icon: { Symbol(s.symbol) }.font(style.font(10.5, weight: .semibold)).foregroundStyle(style.hand)
        }
        if let from = SourceWords.detail(g) {
            Text(from).font(style.font(10.5, weight: .medium)).opacity(0.75).lineLimit(2)
        }
        if !closed, let words = SourceWords.note(g) {
            Text(words).font(style.font(10.5)).opacity(0.72).lineLimit(4).fixedSize(horizontal: false, vertical: true).help(words)
        }
    }

    private var stamp: some View {
        HStack {
            Spacer(minLength: 0)
            RubberStamp(text: "DONE", color: style.pen, angle: -8, size: 13).padding(.trailing, 8)
        }
    }

    /// It went away while you were looking: deleted, taken back by your teacher, or moved off your list by a sync.
    private var gone: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let last = card.seen {
                Text(last.title).font(style.font(14, weight: .semibold)).strikethrough().opacity(0.55).lineLimit(3)
            }
            HStack(spacing: Space.s) {
                Text("Not on your list any more.").font(.hand(15)).foregroundStyle(style.hand)
                Spacer(minLength: 0)
                ToolButton(symbol: "checkmark", name: "OK") { TaskCard.shared.close() }
            }
        }
    }
}

// MARK: - All its states at once

/// For the release checks only: `--demo --demo-card-sheet` shows a task from the calendar with steps, your own, one with no date, a
/// done one and one that went away, side by side, in Light and Dark Mode.
struct CardFrames: View {
    static let keys = ["demo:3", "manual:demo-email", "manual:demo-waiver", "demo:8", "manual:demo-none"]

    var body: some View {
        VStack(spacing: 0) {
            side(.light, back: Color(hex: 0xECEDEF))
            side(.dark, back: Color(hex: 0x26292D))
        }
    }

    private func side(_ scheme: ColorScheme, back: Color) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Self.keys, id: \.self) { key in TaskCardView(card: CardState(key: key), still: true) }
        }
        .padding(12)
        .background(back)
        .environment(\.colorScheme, scheme)
    }
}
