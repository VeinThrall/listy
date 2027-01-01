import Foundation
import AppKit
import Combine
import WidgetKit

/// Reads your Mac's Calendar on a timer, puts it together with your own tasks, and saves the events you change when you let it.
@MainActor
final class SyncEngine: ObservableObject {
    @Published private(set) var groups: [DeadlineGroup] = []
    @Published private(set) var status: [SourceKind: SourceStatus] = [:]
    @Published private(set) var lastSync: Date?
    /// Tasks you added with the + button.
    @Published private(set) var manualTasks: [ManualTask] = ManualTaskFile.load()
    /// Activities with no due date.
    @Published private(set) var anytime: [DeadlineGroup] = []
    /// Everything the last sync read, kept so adding a task doesn't need a new sync.
    private var fetched: [SourceEntry] = []

    let store: ConfigStore
    let apple: AppleCalendarService
    /// Demo mode shows sample tasks and never reads or writes anything.
    let demo: Bool
    private var timer: Timer?
    private var inboxTimer: Timer?
    private var wake: [NSObjectProtocol] = []
    private var started = false
    weak var completions: CompletionStore?
    private var configWatch: AnyCancellable?
    private var accessWatch: AnyCancellable?
    private var calendarWatch: AnyCancellable?

    init(config: ConfigStore, apple: AppleCalendarService, demo: Bool = false) {
        self.store = config
        self.apple = apple
        self.demo = demo
        if demo { manualTasks = [] }
        // Range, time zone or reminder changes update the widgets and reminders without waiting for a sync.
        configWatch = config.$config
            .dropFirst()
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in Task { @MainActor in self?.regroup() } }
    }

    /// Shares the latest state with the widgets and reschedules deadline reminders.
    func publish() {
        guard let completions, started, !demo else { return }
        let cal = store.calendar
        SharedContainer.write(SnapshotBuilder.build(groups: groups, completions: completions, config: store.config, cal: cal))
        WidgetCenter.shared.reloadAllTimelines()
        let missing = EmptyReason.now(engine: self, store: store)
        Reminders.schedule(groups: groups, anytime: anytime, completions: completions, config: store.config, cal: cal, tz: store.timeZone,
                           incomplete: missing != .clear && missing != .reading)
    }

    /// What went wrong the last time your calendars were read, if anything did.
    var problem: String? { SourceKind.allCases.compactMap { status[$0] }.first { $0.isError }?.text }

    var subtitle: String {
        guard let lastSync else { return "Not synced yet" }
        // (Not read since yesterday, "3:05 PM" would look like today's.)
        return "Updated " + Fmt(tz: store.timeZone).string(lastSync, store.calendar.isDateInToday(lastSync) ? "h:mm a" : "MMM d, h:mm a")
    }

    func start() {
        guard !started else { return }
        started = true
        if demo {
            regroup()
            return
        }
        loadCache()
        drainWidgetInbox()
        watchForReturns()
        watchAccess()
        watchCalendars()
        scheduleTimer()
        // Dones from the desktop widget arrive through a small inbox file in the App Group. The widget says so when it
        // writes one; this looks now and then in case that was missed.
        inboxTimer = Timer.scheduledTimer(withTimeInterval: 90, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.drainWidgetInbox() }
        }
        inboxTimer?.tolerance = 30
        wake.append(DistributedNotificationCenter.default().addObserver(forName: WidgetInbox.notification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.drainWidgetInbox() }
        })
        Task {
            // (What was on your calendars shows first, so it's there behind macOS's question.)
            await refresh()
            if AppleCalendarService.asksAtOnce(on: store.config.appleEnabled, status: apple.status) { await allowCalendars() }
        }
    }

    /// Nobody's signed in to Listy: it reads nothing, and says nothing about your tasks in notices or widgets. (They're still
    /// here for when you're back.)
    func stop() {
        started = false
        accessWatch = nil
        calendarWatch = nil
        for t in [timer, inboxTimer] { t?.invalidate() }
        timer = nil
        inboxTimer = nil
        for seen in wake {
            NSWorkspace.shared.notificationCenter.removeObserver(seen)
            NotificationCenter.default.removeObserver(seen)
            DistributedNotificationCenter.default().removeObserver(seen)
        }
        wake = []
        guard !demo else { return }
        Reminders.clear()
        SharedContainer.write(.empty)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Applies serves made with the widget's buttons while the app was busy or closed.
    func drainWidgetInbox() {
        guard let completions, started else { return }
        let keys = WidgetInbox.drain()
        guard !keys.isEmpty else { return }
        let cal = store.calendar
        for key in keys {
            if let g = groups.first(where: { $0.taskKey == key }) ?? TaskFind.moved(key, in: groups), !completions.isDone(g) {
                completions.toggle(g, cal: cal)
            }
        }
    }

    /// How far ahead quizzes and exams are looked for, whatever else you set (Kitchen.exams).
    nonisolated static let examDays = 45

    /// The days that are read: as far back and ahead as you look, everything that's counted on Today, and the exams to prepare for.
    nonisolated static func reach(_ cfg: Config, cal: Calendar, now: Date) -> DateInterval {
        let counted = Overview.window(cfg, cal: cal, now: now)
        let from = min(cal.startOfDay(for: now).addingTimeInterval(-Double(cfg.daysBack) * 86_400), counted.start)
        let to = max(now.addingTimeInterval(Double(max(cfg.daysAhead, examDays) + 1) * 86_400), counted.end)
        return DateInterval(start: from, end: to)
    }

    /// How far ahead repeating tasks are spelled out into dates.
    var repeatHorizon: Date {
        Self.reach(store.config, cal: store.calendar, now: Date()).end.addingTimeInterval(7 * 86_400)
    }

    /// What's on these days, when they're not all among the ones that were read: the calendar shows any week you go to, and a
    /// week that wasn't read would look like one with nothing on it. Nil when they are.
    func further(_ days: DateInterval) -> [DeadlineGroup]? {
        let cfg = store.config, cal = store.calendar
        let read = Self.reach(cfg, cal: cal, now: Date())
        guard !demo, days.start < read.start || days.end > read.end else { return nil }
        var dated = fetched
        if cfg.appleEnabled, apple.hasAccess, !apple.isGone(cfg.appleCalendarIDs) {
            apple.zone = store.timeZone
            dated = apple.entries(calendarIDs: cfg.appleCalendarIDs, from: days.start, to: days.end, writable: cfg.appleWriteEnabled)
        }
        let list = Stations.list(cfg)
        let own = manualTasks.flatMap { $0.entries(stations: list, until: days.end, cal: cal, now: days.start) }
        return Grouper.group(dated + own.filter { !$0.undated }, cal: cal)
    }

    func manualEntries() -> [SourceEntry] {
        let list = Stations.list(store.config)
        let cal = store.calendar
        let until = repeatHorizon
        // (As far back as your calendars are read: "This term" counts all of it.)
        let since = Self.reach(store.config, cal: cal, now: Date()).start
        return manualTasks.flatMap { $0.entries(stations: list, since: since, until: until, cal: cal) }
    }

    func scheduleTimer() {
        timer?.invalidate()
        let minutes = max(5, store.config.refreshMinutes)
        timer = Timer.scheduledTimer(withTimeInterval: Double(minutes) * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        timer?.tolerance = Double(minutes) * 6
    }

    // MARK: Refresh

    func refresh() async {
        if demo { return }
        guard started else { return }
        let cfg = store.config
        let tz = store.timeZone
        let cal = store.calendar
        let now = Date()
        let reach = Self.reach(cfg, cal: cal, now: now)
        var newStatus: [SourceKind: SourceStatus] = [:]

        var entries: [SourceEntry] = []

        // The Mac's own Calendar.
        apple.look()
        if !cfg.appleEnabled {
            newStatus[.apple] = .off
        } else if apple.isGone(cfg.appleCalendarIDs) {
            newStatus[.apple] = .error("The calendars you picked aren't on this Mac any more. Pick others in Connections.")
        } else if apple.hasAccess {
            apple.zone = tz
            let e = apple.entries(calendarIDs: cfg.appleCalendarIDs, from: reach.start, to: reach.end, writable: cfg.appleWriteEnabled)
            entries += e
            newStatus[.apple] = .ok(e.count)
        } else if !apple.isDenied {
            // (It's only ever on once you've allowed it.) What was on them stays until you've answered.
            entries += Self.lastRead(fetched, since: reach.start)
            newStatus[.apple] = .error(AppleCalendarService.askAgain)
        } else {
            newStatus[.apple] = .error("Listy isn't allowed to read your Mac's calendars any more. Allow it again in Connections.")
        }

        Storage.tryAgain()
        // Changed on another Mac meanwhile (iCloud Drive)? On this one you may never open the window.
        catchUp()
        completions?.catchUp()
        OldNotes.bring(into: self, cal: store.calendar)
        WhileOff.bring(into: self)

        completions?.carry(Self.renamed(from: fetched, to: entries))
        fetched = entries
        status = newStatus
        if Self.isUpdate(newStatus) { lastSync = Date() }
        rebuild()
        if let lastSync { SourceCache.save(SourceCache(dated: fetched, saved: lastSync)) }
    }

    /// Events that go by another name since the last time: the account has only just given them theirs.
    nonisolated static func renamed(from old: [SourceEntry], to new: [SourceEntry]) -> [(from: String, to: String)] {
        func place(_ e: SourceEntry) -> String? { e.externalID.map { AppleCalendarService.entryID($0, e.start) } }
        let before = Dictionary(old.compactMap { e in place(e).map { ($0, e.id) } }, uniquingKeysWith: { a, _ in a })
        return new.compactMap { e in
            place(e).flatMap { before[$0] }.flatMap { $0 == e.id ? nil : (from: $0, to: e.id) }
        }
    }

    /// What was on your calendars the last time they could be read, as far back as Listy looks. (It can't be changed until they
    /// can be read again.)
    nonisolated static func lastRead(_ entries: [SourceEntry], since from: Date) -> [SourceEntry] {
        entries.filter { $0.source == .apple && ($0.end ?? $0.start) >= from }.map { e in
            var e = e
            e.writable = false
            return e
        }
    }

    /// Asks macOS whether Listy may read your calendars, and reads them.
    func allowCalendars() async {
        guard !demo else { return }
        await apple.requestAccess()
        await refresh()
    }

    /// Whether anything new was read. When nothing could be, what's on the rail is as old as it was.
    nonisolated static func isUpdate(_ status: [SourceKind: SourceStatus]) -> Bool {
        let on = status.values.filter { $0 != .off }
        return on.isEmpty || on.contains { !$0.isError }
    }

    // MARK: Work with no due date

    /// Undated entries as one ticket each, by course and then by title. (Two of yours are two tasks, whatever they're called.)
    nonisolated static func anytimeGroups(_ entries: [SourceEntry]) -> [DeadlineGroup] {
        entries.map { DeadlineGroup(entries: [$0]) }
            .sorted { a, b in (a.course ?? "~", a.title) < (b.course ?? "~", b.title) }
    }

    // MARK: Editing events

    struct WritableCalendar: Identifiable, Hashable {
        let source: SourceKind
        let calendarID: String
        let label: String
        var id: String { "\(source.rawValue)|\(calendarID)" }
    }

    /// The calendars a new event can go in. (Only ones that show here: in another it'd be gone the moment you saved it.)
    func writableCalendars() -> [WritableCalendar] {
        var out: [WritableCalendar] = []
        let shown = store.config.appleCalendarIDs
        if store.config.appleWriteEnabled && apple.hasAccess {
            for c in apple.calendars() where c.allowsContentModifications && (shown.isEmpty || shown.contains(c.calendarIdentifier)) {
                out.append(WritableCalendar(source: .apple, calendarID: c.calendarIdentifier, label: "Apple · " + c.title))
            }
        }
        return out
    }

    /// A new event, in the calendar your Mac puts them in. `day`: the one you're looking at.
    func newDraft(on day: Date? = nil) -> EventDraft? {
        let list = writableCalendars(), usual = apple.usual
        guard let into = list.first(where: { $0.calendarID == usual }) ?? list.first else { return nil }
        let start = Self.newStart(on: day, cal: store.calendar, now: Date())
        return EventDraft(target: into.source, calendarID: into.calendarID, externalID: nil, originalStart: nil,
                          title: "", start: start, end: start.addingTimeInterval(3600), allDay: false, notes: "")
    }

    /// The next whole hour, or nine in the morning on another day than today.
    nonisolated static func newStart(on day: Date?, cal: Calendar, now: Date) -> Date {
        if let day, !cal.isDate(day, inSameDayAs: now), let nine = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day) { return nine }
        return cal.nextDate(after: now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? now
    }

    func draft(for e: SourceEntry) -> EventDraft? {
        guard e.writable, let calID = e.calendarID, let id = e.externalID else { return nil }
        let end = e.end ?? e.start.addingTimeInterval(3600)
        return EventDraft(target: e.source, calendarID: calID, externalID: id, called: e.id, originalStart: e.start,
                          title: e.title, start: e.start, end: max(end, e.start), allDay: e.allDay, notes: e.note ?? "")
    }

    func save(_ d: EventDraft) async throws {
        switch d.target {
        case .apple:
            let now = try apple.save(d)
            await refresh()
            // (Of one that repeats, nothing else tells which date it was.)
            if let was = d.called {
                let e = fetched.first { $0.externalID == now.event && $0.start == now.start }
                completions?.carry([(from: was, to: e?.id ?? AppleCalendarService.entryID(AppleCalendarService.event(was) ?? now.event, now.start))])
                regroup()
            }
        case .manual:
            throw AppError.other("This source is read-only.")
        }
    }

    func delete(_ e: SourceEntry) async throws {
        guard e.writable, let id = e.externalID else {
            throw AppError.other("This item is read-only.")
        }
        switch e.source {
        case .manual:
            deleteManual(id: id)
            return
        case .apple:
            try apple.delete(id: id, near: e.start)
        }
        await refresh()
    }

    // MARK: Tasks you add yourself

    /// Finds your task from its id or from the id of one of its dates.
    func manualTask(id: String) -> ManualTask? {
        let series = ManualTask.seriesID(of: id)
        return manualTasks.first { $0.id == series }
    }

    /// Your own tasks changed on another Mac since they were read here (iCloud Drive): start from those, so saving here never
    /// puts the old ones back. Says whether they had.
    @discardableResult
    private func catchUp() -> Bool {
        guard !demo, Storage.changedElsewhere(ManualTaskFile.name),
              let latest = Storage.load([ManualTask].self, from: ManualTaskFile.name) else { return false }
        manualTasks = latest
        return true
    }

    /// Another time zone in Settings: what's for a whole day stays on its day, yours and your calendars'. (It's saved as the
    /// moment the day begins, which is the day before in a zone further west.) One that repeats at a time goes on counting its
    /// days where it was made, so what you ticked stays ticked: 11:59 PM can be the next day in the new zone.
    func keepAllDay(from old: TimeZone, to new: TimeZone) {
        guard old != new else { return }
        // (Your term is from one day to another too.)
        if let start = store.config.termStart { store.config.termStart = AppleCalendarService.sameClock(start, from: old, in: new) }
        if let end = store.config.termEnd { store.config.termEnd = AppleCalendarService.sameClock(end, from: old, in: new) }
        catchUp()
        var before = Calendar(identifier: .gregorian), after = Calendar(identifier: .gregorian)
        before.timeZone = old
        after.timeZone = new
        var moved = false
        for i in manualTasks.indices where manualTasks[i].allDay {
            let due = manualTasks[i].due
            // (Your other Mac may have done this already, and then it begins with the day there.)
            if due == after.startOfDay(for: due), due != before.startOfDay(for: due) { continue }
            manualTasks[i].due = AppleCalendarService.sameClock(due, from: old, in: new)
            moved = true
        }
        for i in manualTasks.indices where !manualTasks[i].allDay && manualTasks[i].repeatRule != nil && manualTasks[i].zone == nil {
            manualTasks[i].zone = old.identifier
            moved = true
        }
        if moved { ManualTaskFile.save(manualTasks) }
        let read = keepReadDays(from: old, to: new)
        if moved || read { regroup() }
    }

    /// The same for what was read from your calendars. An event goes by its time, so what you did with it goes along. Says
    /// whether any moved.
    private func keepReadDays(from old: TimeZone, to new: TimeZone) -> Bool {
        apple.zone = new
        var before = Calendar(identifier: .gregorian)
        before.timeZone = old
        var keys: [(from: String, to: String)] = [], moved = false
        fetched = fetched.map { e in
            guard e.allDay, e.start == before.startOfDay(for: e.start) else { return e }
            var e = e
            e.start = AppleCalendarService.sameClock(e.start, from: old, in: new)
            e.end = e.end.map { AppleCalendarService.sameClock($0, from: old, in: new) }
            if let event = AppleCalendarService.event(e.id) {
                let id = AppleCalendarService.entryID(event, e.start)
                keys.append((from: e.id, to: id))
                e.id = id
            }
            moved = true
            return e
        }
        guard moved else { return false }
        completions?.carry(keys)
        if !demo, let lastSync { SourceCache.save(SourceCache(dated: fetched, saved: lastSync)) }
        return true
    }

    func saveManual(_ t: ManualTask) {
        // (One you deleted and brought back.)
        WhileOff.note { $0.tasks.removeAll { $0.task.id == t.id } }
        catchUp()
        let isNew = !manualTasks.contains { $0.id == t.id }
        if let i = manualTasks.firstIndex(where: { $0.id == t.id }) {
            manualTasks[i] = t
        } else {
            manualTasks.append(t)
        }
        if wouldBeHidden(t.id), let i = manualTasks.firstIndex(where: { $0.id == t.id }) { manualTasks[i].apart = true }
        ManualTaskFile.save(manualTasks)
        regroup()
        if isNew { Sounds.play(.add) }
    }

    /// Puts tasks on your list quietly, at the end and each only once. Says whether they're in the saved file. `newer`: one
    /// that's there already is as it is in these. `without`: those you deleted.
    func bring(_ tasks: [ManualTask], onBoard: Bool = true, newer: Bool = false, without gone: Set<String> = []) -> Bool {
        let tasks = tasks.filter { !gone.contains($0.id) }
        let fresh = tasks.filter { t in !manualTasks.contains { $0.id == t.id } }
        let changed = newer ? tasks.filter { t in manualTasks.contains { $0.id == t.id && $0 != t } } : []
        guard !(fresh.isEmpty && changed.isEmpty) || manualTasks.contains(where: { gone.contains($0.id) }) else { return true }
        let before = manualTasks
        manualTasks.removeAll { gone.contains($0.id) }
        for t in changed { if let i = manualTasks.firstIndex(where: { $0.id == t.id }) { manualTasks[i] = t } }
        for var t in fresh {
            if onBoard { t.board = BoardLayout.free(among: manualTasks.compactMap(\.board), seed: manualTasks.count) }
            manualTasks.append(t)
        }
        guard ManualTaskFile.save(manualTasks) else {
            manualTasks = before
            return false
        }
        return true
    }

    /// Whether your own task would go with an event you've done already, which would hide it.
    private func wouldBeHidden(_ id: String) -> Bool {
        guard let completions else { return false }
        return Grouper.group(fetched + manualEntries().filter { !$0.undated }, cal: store.calendar).contains { g in
            g.entries.contains { $0.source == .manual && $0.externalID == id } && !completions.isDone(g)
                && g.entries.contains { $0.source != .manual && completions.isDone(key: $0.id) }
        }
    }

    func deleteManual(id: String) {
        if let t = manualTask(id: id) {
            WhileOff.note { $0.tasks = $0.tasks.filter { $0.task.id != t.id } + [.init(task: t, at: Date())] }
        }
        catchUp()
        manualTasks.removeAll { $0.id == id }
        ManualTaskFile.save(manualTasks)
        regroup()
    }

    // MARK: The sticky board on Today

    /// Your own task behind a ticket, if it is one.
    func manualTask(for g: DeadlineGroup) -> ManualTask? {
        g.entries.first { $0.source == .manual }.flatMap { manualTask(id: $0.id) }
    }

    /// Moves a note on the board, pins a task to it (a spot) or takes it off (nil).
    /// Only the board changes, so the tasks aren't regrouped.
    func setBoardSpot(_ id: String, _ spot: BoardSpot?) {
        if catchUp() { regroup() }
        guard let i = manualTasks.firstIndex(where: { $0.id == id }) else { return }
        manualTasks[i].board = spot
        ManualTaskFile.save(manualTasks)
    }

    /// Demo mode: sample notes on the board.
    func loadDemoBoard(_ tasks: [ManualTask]) {
        guard demo else { return }
        manualTasks = tasks
        regroup()
    }

    /// Rebuilds the groups from the last sync plus your own tasks, without reading any source again.
    func regroup() { rebuild() }

    /// The one place the rail, Today, widgets and reminders get their tasks from: what's on your calendars, and your own tasks.
    func rebuild() {
        let manual = manualEntries()
        // (The same as before is the usual thing: after a sync, or a setting that has nothing to do with it. Then nothing needs
        // to be drawn again.)
        let dated = Grouper.group(fetched + manual.filter { !$0.undated }, cal: store.calendar)
        if dated != groups { groups = dated }
        let whenever = Self.anytimeGroups(manual.filter(\.undated))
        if whenever != anytime { anytime = whenever }
        completions?.adopt(groups, mine: Set(manualTasks.map(\.id)))
        publish()
    }

    /// Shows the tasks from the last update right away at launch until the first sync finishes.
    func loadCache() {
        guard !demo, fetched.isEmpty else { return }
        guard let c = SourceCache.load() else {
            // (Your own tasks are here all the same.)
            rebuild()
            return
        }
        fetched = c.dated
        lastSync = lastSync ?? c.saved
        rebuild()
    }

    /// You allowed your calendars in System Settings, or took that back: they're read again straight away.
    private func watchAccess() {
        accessWatch = apple.$status
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in Task { @MainActor in await self?.refresh() } }
    }

    /// What you add, move or delete in the Calendar app is on your list a moment later.
    private func watchCalendars() {
        calendarWatch = apple.changes().sink { [weak self] _ in
            Task { @MainActor in
                guard let self, self.store.config.appleEnabled else { return }
                await self.refresh()
            }
        }
    }

    /// Syncs again when the Mac wakes up, and when you come back to Listy after a while.
    func watchForReturns() {
        let ws = NSWorkspace.shared.notificationCenter
        wake.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                await self?.refresh()
            }
        })
        wake.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                Storage.tryAgain()
                // Your own tasks or ticks changed on another Mac (iCloud Drive): read them again.
                let tasks = self.catchUp(), ticks = self.completions?.catchUp() ?? false
                if WhileOff.bring(into: self) || tasks || ticks { self.regroup() }
                guard let last = self.lastSync, Date().timeIntervalSince(last) > 10 * 60 else { return }
                await self.refresh()
            }
        })
    }

    /// Demo mode: sample tasks instead of your own.
    func loadDemo(dated: [SourceEntry]) {
        fetched = dated
        lastSync = Date()
        status = [.apple: .ok(dated.count)]
        regroup()
    }

    /// Reads your own tasks again (after the data folder moves).
    func reloadManual() {
        manualTasks = ManualTaskFile.load()
        regroup()
    }

    /// Keeps your own tasks in a station after you rename it. (They're in it by its name, so they're grouped again.)
    func renameStation(id: String, to name: String) {
        let theirs = catchUp()
        var changed = false
        for i in manualTasks.indices where manualTasks[i].stationID == id {
            manualTasks[i].kind = name
            changed = true
        }
        if changed { ManualTaskFile.save(manualTasks) }
        if theirs || changed { regroup() }
    }

    /// You deleted all your data: what Listy read goes too.
    func forgetEverything() {
        fetched = []
        rebuild()
    }
}
