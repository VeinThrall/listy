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
    private var fetchedUndated: [SourceEntry] = []
    /// What an earlier version of Listy read from AnimoSpace and Google. Listy doesn't connect to them any more, but the
    /// tasks that were already on your list stay until they're long over.
    private var kept: [SourceEntry] = []
    private var keptUndated: [SourceEntry] = []

    let store: ConfigStore
    let apple: AppleCalendarService
    /// Demo mode shows sample tasks and never reads or writes anything.
    let demo: Bool
    private var timer: Timer?
    private var inboxTimer: Timer?
    private var wake: [NSObjectProtocol] = []
    /// Courses found in your sources (before any are hidden), for the course picker.
    @Published private(set) var courses: [CourseInfo] = []
    private var started = false
    weak var completions: CompletionStore?
    private var configWatch: AnyCancellable?
    private var accessWatch: AnyCancellable?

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
            if let g = groups.first(where: { $0.taskKey == key }), !completions.isDone(g) {
                completions.toggle(g, cal: cal)
            }
        }
    }

    /// How far ahead repeating tasks are spelled out into dates.
    var repeatHorizon: Date {
        Date().addingTimeInterval(Double(max(store.config.daysAhead, 31) + 7) * 86_400)
    }

    func manualEntries() -> [SourceEntry] {
        let list = Stations.list(store.config)
        let cal = store.calendar
        let until = repeatHorizon
        return manualTasks.flatMap { $0.entries(stations: list, until: until, cal: cal) }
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
        let window = Overview.window(cfg, cal: cal, now: now)
        let from = min(cal.startOfDay(for: now).addingTimeInterval(-Double(cfg.daysBack) * 86_400), window.start)
        let to = max(now.addingTimeInterval(Double(max(cfg.daysAhead, 31)) * 86_400), window.end)
        var newStatus: [SourceKind: SourceStatus] = [:]

        // What came from AnimoSpace and Google before.
        var entries = Self.stillKept(kept, since: from)

        // The Mac's own Calendar.
        apple.look()
        if !cfg.appleEnabled {
            newStatus[.apple] = .off
        } else if apple.isGone(cfg.appleCalendarIDs) {
            newStatus[.apple] = .error("The calendars you picked aren't on this Mac any more. Pick others in Connections.")
        } else if apple.hasAccess {
            apple.zone = tz
            let e = apple.entries(calendarIDs: cfg.appleCalendarIDs, from: from, to: to, writable: cfg.appleWriteEnabled)
            entries += e
            newStatus[.apple] = .ok(e.count)
        } else if !apple.isDenied {
            // (It's only ever on once you've allowed it.) What was on them stays until you've answered.
            entries += Self.lastRead(fetched, since: from)
            newStatus[.apple] = .error(AppleCalendarService.askAgain)
        } else {
            newStatus[.apple] = .error("Listy isn't allowed to read your Mac's calendars any more. Allow it again in Connections.")
        }

        // Fill in course codes from titles, using codes seen elsewhere.
        let known = Set(entries.compactMap { $0.course }).filter { $0.count >= 4 }
        for i in entries.indices where entries[i].course == nil {
            let upper = entries[i].title.uppercased()
            entries[i].course = known.first { upper.contains($0) }
        }

        // Changed on another Mac meanwhile (iCloud Drive)? On this one you may never open the window.
        catchUp()
        completions?.catchUp()
        AppModel.shared.notes?.catchUp()

        fetched = entries
        fetchedUndated = keptUndated
        status = newStatus
        if Self.isUpdate(newStatus) { lastSync = Date() }
        rebuild()
        if let lastSync { SourceCache.save(SourceCache(dated: fetched, undated: fetchedUndated, saved: lastSync)) }
    }

    /// The tasks from before that still show: as far back as Listy looks. (Nothing can be changed there from here.)
    nonisolated static func stillKept(_ entries: [SourceEntry], since from: Date) -> [SourceEntry] {
        entries.filter { ($0.end ?? $0.start) >= from }.map { e in
            var e = e
            e.writable = false
            return e
        }
    }

    /// What was on your calendars the last time they could be read. (It can't be changed until they can be again.)
    nonisolated static func lastRead(_ entries: [SourceEntry], since from: Date) -> [SourceEntry] {
        stillKept(entries.filter { $0.source == .apple }, since: from)
    }

    /// Asks macOS whether Listy may read your calendars, and reads them.
    func allowCalendars() async {
        guard !demo else { return }
        await apple.requestAccess()
        await refresh()
    }

    /// Whether a source is one that Listy can't connect to any more.
    nonisolated static func isRetired(_ source: SourceKind) -> Bool { source != .manual && !SourceKind.services.contains(source) }

    /// Whether anything new was read. When nothing could be, what's on the rail is as old as it was.
    nonisolated static func isUpdate(_ status: [SourceKind: SourceStatus]) -> Bool {
        let on = status.values.filter { $0 != .off }
        return on.isEmpty || on.contains { !$0.isError }
    }

    // MARK: Work with no due date

    /// Undated entries as one ticket each (no grouping by day), newest course first.
    /// Activities with no due date, one group per activity. The same activity found in two places (AnimoSpace and an
    /// email, say) becomes one group that keeps both sources.
    nonisolated static func anytimeGroups(_ entries: [SourceEntry]) -> [DeadlineGroup] {
        var order: [String] = []
        var buckets: [String: [SourceEntry]] = [:]
        for e in entries {
            // (Two you typed in are two tasks, whatever they're called, and so are two that Classroom lists.)
            let listed = e.source == .manual || e.source == .classroom
            let key = e.canvasURL?.absoluteString ?? (listed ? e.id : (e.course ?? "") + "|" + e.title.lowercased())
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(e)
        }
        // The AnimoSpace copy leads when there is one, so the group keeps the same identity (and its tick) between refreshes.
        let rank = { (k: SourceKind) in SourceKind.allCases.firstIndex(of: k) ?? 99 }
        return order.compactMap { buckets[$0] }
            .map { list in DeadlineGroup(entries: list.enumerated().sorted { a, b in
                (rank(a.element.source), a.offset) < (rank(b.element.source), b.offset)
            }.map(\.element)) }
            .sorted { a, b in (a.course ?? "~", a.title) < (b.course ?? "~", b.title) }
    }

    // MARK: Editing events

    struct WritableCalendar: Identifiable, Hashable {
        let source: SourceKind
        let calendarID: String
        let label: String
        var id: String { "\(source.rawValue)|\(calendarID)" }
    }

    func writableCalendars() -> [WritableCalendar] {
        var out: [WritableCalendar] = []
        if store.config.appleWriteEnabled && apple.hasAccess {
            for c in apple.calendars() where c.allowsContentModifications {
                out.append(WritableCalendar(source: .apple, calendarID: c.calendarIdentifier, label: "Apple · " + c.title))
            }
        }
        return out
    }

    func newDraft() -> EventDraft? {
        guard let first = writableCalendars().first else { return nil }
        let cal = store.calendar
        let nextHour = cal.nextDate(after: Date(), matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? Date()
        return EventDraft(target: first.source, calendarID: first.calendarID, externalID: nil, originalStart: nil,
                          title: "", start: nextHour, end: nextHour.addingTimeInterval(3600), allDay: false, notes: "")
    }

    func draft(for e: SourceEntry) -> EventDraft? {
        guard e.writable, let calID = e.calendarID, let id = e.externalID else { return nil }
        let end = e.end ?? e.start.addingTimeInterval(3600)
        return EventDraft(target: e.source, calendarID: calID, externalID: id, originalStart: e.start,
                          title: e.title, start: e.start, end: max(end, e.start), allDay: e.allDay, notes: e.note ?? "")
    }

    func save(_ d: EventDraft) async throws {
        switch d.target {
        case .apple:
            try apple.save(d)
        default:
            throw AppError.other("This source is read-only.")
        }
        await refresh()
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
        default:
            throw AppError.other("This item is read-only.")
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

    /// Another time zone in Settings: your all-day tasks stay on their day. (They're saved as the moment it begins, which is
    /// the day before in a zone further west.) One that repeats at a time goes on counting its days where it was made, so
    /// what you ticked stays ticked: 11:59 PM can be the next day in the new zone.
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
        guard moved else { return }
        ManualTaskFile.save(manualTasks)
        regroup()
    }

    func saveManual(_ t: ManualTask) {
        catchUp()
        let isNew = !manualTasks.contains { $0.id == t.id }
        let waiting = isNew || !isTakenAsDone(t.id)
        if let i = manualTasks.firstIndex(where: { $0.id == t.id }) {
            manualTasks[i] = t
        } else {
            manualTasks.append(t)
        }
        ManualTaskFile.save(manualTasks)
        regroup()
        if waiting, isTakenAsDone(t.id), let i = manualTasks.firstIndex(where: { $0.id == t.id }) {
            manualTasks[i].apart = true
            ManualTaskFile.save(manualTasks)
            regroup()
        }
        if isNew { Sounds.play(.add) }
    }

    /// Whether your own task went with another that's done, which would hide it.
    private func isTakenAsDone(_ id: String) -> Bool {
        guard let completions else { return false }
        return groups.contains { g in
            g.entries.count > 1 && g.entries.contains { $0.source == .manual && $0.externalID == id } && completions.isDone(g)
        }
    }

    func deleteManual(id: String) {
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

    /// The one place the rail, Today, widgets and reminders get their tasks from: what the sources sent,
    /// minus courses you've hidden, plus your own tasks.
    func rebuild() {
        let hidden = Set(store.config.hiddenCourses)
        courses = CourseInfo.found(in: fetched + fetchedUndated)
        let manual = manualEntries()
        let dated = CourseInfo.visible(fetched, hiding: hidden) + manual.filter { !$0.undated }
        groups = Grouper.group(dated, cal: store.calendar)
        anytime = Self.anytimeGroups(CourseInfo.visible(fetchedUndated, hiding: hidden) + manual.filter { $0.undated })
        completions?.adopt(groups)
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
        fetchedUndated = c.undated
        kept = c.dated.filter { Self.isRetired($0.source) }
        keptUndated = c.undated.filter { Self.isRetired($0.source) }
        lastSync = lastSync ?? c.saved
        rebuild()
    }

    /// Syncs again when the Mac wakes up, and when you come back to Listy after a while.
    /// You allowed your calendars in System Settings, or took that back: they're read again straight away.
    private func watchAccess() {
        accessWatch = apple.$status
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in Task { @MainActor in await self?.refresh() } }
    }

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
                // Your own tasks or ticks changed on another Mac (iCloud Drive): read them again.
                let tasks = self.catchUp(), ticks = self.completions?.catchUp() ?? false
                if tasks || ticks { self.regroup() }
                guard let last = self.lastSync, Date().timeIntervalSince(last) > 10 * 60 else { return }
                await self.refresh()
            }
        })
    }

    /// Demo mode: sample tasks instead of your own.
    func loadDemo(dated: [SourceEntry], undated: [SourceEntry]) {
        fetched = dated
        fetchedUndated = undated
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

    /// You deleted all your data: what Listy read goes too, also what came from AnimoSpace and Google before.
    func forgetEverything() {
        kept = []
        keptUndated = []
        fetched = []
        fetchedUndated = []
        rebuild()
    }
}
