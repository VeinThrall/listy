import Foundation
import Combine
import WidgetKit

/// Pulls every enabled source on a timer, groups duplicates, and pushes edits and Canvas copies when two-way sync is on.
@MainActor
final class SyncEngine: ObservableObject {
    @Published private(set) var groups: [DeadlineGroup] = []
    @Published private(set) var undated: [SourceEntry] = []
    @Published private(set) var status: [SourceKind: SourceStatus] = [:]
    @Published private(set) var lastSync: Date?
    @Published private(set) var syncing = false
    @Published private(set) var lastMessage: String?
    @Published private(set) var googleCalendars: [GCalendar] = []
    /// Tasks you added with the + button.
    @Published private(set) var manualTasks: [ManualTask] = ManualTaskFile.load()
    /// Activities with no due date: from AnimoSpace, Classroom, starred emails and your own tasks.
    @Published private(set) var anytime: [DeadlineGroup] = []
    /// Everything the last sync read, kept so adding a task doesn't need a new sync.
    private var fetched: [SourceEntry] = []
    private var fetchedUndated: [SourceEntry] = []

    let store: ConfigStore
    let google: GoogleAuth
    let apple: AppleCalendarService
    let session: CanvasSession
    let library: LibraryStore
    /// Demo mode shows sample tasks and never reads or writes anything.
    let demo: Bool
    private var timer: Timer?
    private var inboxTimer: Timer?
    private var started = false
    weak var completions: CompletionStore?
    private var configWatch: AnyCancellable?

    init(config: ConfigStore, google: GoogleAuth, apple: AppleCalendarService, session: CanvasSession, library: LibraryStore, demo: Bool = false) {
        self.store = config
        self.google = google
        self.apple = apple
        self.session = session
        self.library = library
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
        guard let completions, !demo else { return }
        let cal = store.calendar
        SharedContainer.write(SnapshotBuilder.build(groups: groups, completions: completions, config: store.config, cal: cal))
        WidgetCenter.shared.reloadAllTimelines()
        Reminders.schedule(groups: groups, completions: completions, config: store.config, cal: cal, tz: store.timeZone)
    }

    var subtitle: String {
        if syncing { return "Syncing…" }
        guard let lastSync else { return "Not synced yet" }
        return "Updated " + Fmt(tz: store.timeZone).time(lastSync)
    }

    func start() {
        guard !started else { return }
        started = true
        if demo {
            regroup()
            return
        }
        scheduleTimer()
        // Serves made from the desktop widget arrive through a small inbox file in the App Group.
        inboxTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.drainWidgetInbox() }
        }
        DistributedNotificationCenter.default().addObserver(forName: WidgetInbox.notification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.drainWidgetInbox() }
        }
        Task { await refresh() }
    }

    /// Applies serves made with the widget's buttons while the app was busy or closed.
    func drainWidgetInbox() {
        guard let completions else { return }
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
    }

    // MARK: Refresh

    func refresh() async {
        if syncing || demo { return }
        syncing = true
        defer { syncing = false }

        let cfg = store.config
        let tz = store.timeZone
        let cal = store.calendar
        let now = Date()
        let window = Overview.window(cfg, cal: cal, now: now)
        let from = min(cal.startOfDay(for: now).addingTimeInterval(-Double(cfg.daysBack) * 86_400), window.start)
        let to = max(now.addingTimeInterval(Double(max(cfg.daysAhead, 31)) * 86_400), window.end)
        var newStatus: [SourceKind: SourceStatus] = [:]
        var messages: [String] = []
        var entries: [SourceEntry] = []
        var undatedMail: [SourceEntry] = []

        // Canvas
        var canvasEntries: [SourceEntry] = []
        var canvasOK = false
        if cfg.canvasEnabled {
            if cfg.canvasMode == .signIn, session.state == .checking { await session.verify() }
            let r1 = await Self.fetchCanvas(cfg: cfg, token: Keychain.get(.canvasToken), feed: Keychain.get(.canvasFeedURL),
                                            cookies: session.client() == nil ? nil : session.cookies, from: from, to: to, tz: tz)
            switch r1 {
            case .success(let r):
                canvasEntries = r.entries
                canvasOK = true
                newStatus[.canvas] = r.note.map { .warning($0) } ?? .ok(r.entries.count)
            case .failure(let err):
                newStatus[.canvas] = .error(err.localizedDescription)
            }
        } else {
            newStatus[.canvas] = .off
        }

        // Google token (shared by Gmail and Calendar)
        var gToken: String?
        let needsAPI = cfg.gmailEnabled || cfg.classroomEnabled || (cfg.googleCalendarEnabled && !cfg.googleICSFallback)
        if needsAPI {
            do {
                gToken = try await google.accessToken()
            } catch {
                if cfg.gmailEnabled { newStatus[.gmail] = .error(error.localizedDescription) }
                if cfg.classroomEnabled { newStatus[.classroom] = .error(error.localizedDescription) }
                if cfg.googleCalendarEnabled && !cfg.googleICSFallback { newStatus[.google] = .error(error.localizedDescription) }
            }
        }

        // Gmail
        if !cfg.gmailEnabled {
            newStatus[.gmail] = .off
        } else if let t = gToken {
            let r2 = await Self.fetchGmail(token: t, query: cfg.gmailQuery, max: cfg.gmailMax, from: from, to: to, tz: tz, account: google.email)
            switch r2 {
            case .success(let r):
                entries += r.dated
                undatedMail = r.undated
                newStatus[.gmail] = .ok(r.dated.count)
            case .failure(let err):
                newStatus[.gmail] = .error(err.localizedDescription)
            }
        }

        // Google Classroom
        var classroomUndated: [SourceEntry] = []
        if !cfg.classroomEnabled {
            newStatus[.classroom] = .off
        } else if let t = gToken {
            let r5 = await Self.fetchClassroom(token: t, from: from, to: to, tz: tz)
            switch r5 {
            case .success(let e):
                entries += e.filter { !$0.undated }
                classroomUndated = e.filter { $0.undated }
                newStatus[.classroom] = .ok(e.count)
            case .failure(let err):
                newStatus[.classroom] = .error(err.localizedDescription)
            }
        }

        // Google Calendar
        if !cfg.googleCalendarEnabled {
            newStatus[.google] = .off
        } else if cfg.googleICSFallback {
            let r3 = await Self.fetchFeed(link: Keychain.get(.googleICSURL), source: .google, from: from, to: to, tz: tz)
            switch r3 {
            case .success(let e):
                entries += e
                newStatus[.google] = .ok(e.count)
            case .failure(let err):
                newStatus[.google] = .error(err.localizedDescription)
            }
        } else if let t = gToken {
            let write = cfg.googleWriteEnabled && google.canWrite
            let r4 = await Self.fetchGoogle(token: t, ids: cfg.googleCalendarIDs, write: write, from: from, to: to, tz: tz)
            switch r4 {
            case .success(let r):
                entries += r.entries
                googleCalendars = r.calendars
                newStatus[.google] = .ok(r.entries.count)
            case .failure(let err):
                newStatus[.google] = .error(err.localizedDescription)
            }
        }

        // Apple Calendar
        if !cfg.appleEnabled {
            newStatus[.apple] = .off
        } else if apple.hasAccess {
            let e = apple.entries(calendarIDs: cfg.appleCalendarIDs, from: from, to: to, writable: cfg.appleWriteEnabled)
            entries += e
            newStatus[.apple] = .ok(e.count)
        } else {
            newStatus[.apple] = .warning("Calendar access not allowed yet")
        }

        // Copy Canvas deadlines into calendars (two-way sync). Only after a successful Canvas read,
        // so a failed read never removes copies.
        if canvasOK {
            let upcoming = canvasEntries.filter { $0.start > now && !$0.done }
            if cfg.googleWriteEnabled, google.canWrite, let calID = cfg.googleMirrorCalendarID, let t = gToken {
                if let m = await Self.mirrorToGoogle(token: t, calendarID: calID, items: upcoming, tz: tz, cal: cal, from: now, to: to) {
                    messages.append(m)
                }
            }
            if cfg.appleWriteEnabled, apple.hasAccess, let calID = cfg.appleMirrorCalendarID {
                if let m = apple.mirror(items: upcoming, calendarID: calID, from: now, to: to) {
                    messages.append(m)
                }
            }
        }

        entries += canvasEntries

        // Fill in course codes from titles, using codes seen elsewhere.
        let known = Set(entries.compactMap { $0.course }).filter { $0.count >= 4 }
        for i in entries.indices where entries[i].course == nil {
            let upper = entries[i].title.uppercased()
            entries[i].course = known.first { upper.contains($0) }
        }

        // Activities with no due date, read from AnimoSpace when you're signed in (every few hours).
        if cfg.canvasEnabled, cfg.canvasMode == .signIn, session.isSignedIn {
            await library.refresh(session: session)
        }
        var starred = undatedMail
        for i in starred.indices { starred[i].undated = true }

        fetched = entries
        fetchedUndated = (cfg.canvasEnabled ? library.undated : []) + classroomUndated + starred
        groups = Grouper.group(entries + manualEntries().filter { !$0.undated }, cal: cal)
        anytime = Self.anytimeGroups(fetchedUndated + manualEntries().filter { $0.undated })
        undated = undatedMail
        status = newStatus
        lastMessage = messages.isEmpty ? nil : messages.joined(separator: "\n")
        lastSync = Date()
        publish()
    }

    // MARK: Fetchers (run off the main actor)

    /// Undated entries as one ticket each (no grouping by day), newest course first.
    /// Activities with no due date, one group per activity. The same activity found in two places (AnimoSpace and an
    /// email, say) becomes one group that keeps both sources.
    nonisolated static func anytimeGroups(_ entries: [SourceEntry]) -> [DeadlineGroup] {
        var order: [String] = []
        var buckets: [String: [SourceEntry]] = [:]
        for e in entries {
            let key = e.canvasURL?.absoluteString ?? ((e.course ?? "") + "|" + e.title.lowercased())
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

    nonisolated static func fetchCanvas(cfg: Config, token: String?, feed: String?, cookies: String?, from: Date, to: Date,
                                        tz: TimeZone) async -> Result<(entries: [SourceEntry], note: String?), Error> {
        func viaFeed(_ note: String?) async throws -> (entries: [SourceEntry], note: String?) {
            guard let feed else { throw AppError.setup("Sign in to AnimoSpace in Connections.") }
            let text = try await ICS.fetch(feed)
            return (CanvasClient.entries(fromFeed: text, tz: tz, from: from, to: to), note)
        }
        do {
            switch cfg.canvasMode {
            case .signIn:
                guard let cookies, let base = URL(string: cfg.canvasBaseURL.trimmed), base.scheme == "https" else {
                    return .success(try await viaFeed("Showing the calendar feed. Sign in again for undated work and Exam Prep."))
                }
                do {
                    let e = try await CanvasClient(base: base, auth: .session(cookies: cookies)).entries(from: from, to: to)
                    return .success((e, nil))
                } catch let err as HTTPError where err.status == 401 || err.status == 403 {
                    return .success(try await viaFeed("AnimoSpace signed you out. Sign in again in Connections."))
                }
            case .apiToken:
                guard let token, let base = URL(string: cfg.canvasBaseURL.trimmed), base.scheme == "https" else {
                    throw AppError.setup("Add your Canvas address and access token in Connections.")
                }
                return .success((try await CanvasClient(base: base, token: token).entries(from: from, to: to), nil))
            case .icsFeed:
                return .success(try await viaFeed(nil))
            }
        } catch {
            return .failure(error)
        }
    }

    nonisolated static func fetchGmail(token: String, query: String, max: Int, from: Date, to: Date, tz: TimeZone, account: String?) async -> Result<(dated: [SourceEntry], undated: [SourceEntry]), Error> {
        do {
            let client = GmailClient(token: token)
            let ids = try await client.search(query: query, max: Swift.max(1, Swift.min(max, 100)))
            var dated: [SourceEntry] = []
            var undated: [SourceEntry] = []
            for id in ids {
                let m = try await client.message(id)
                switch GmailParser.parse(m, account: account, from: from, to: to, tz: tz) {
                case .dated(let e): dated.append(e)
                case .undated(let e): undated.append(e)
                case .skip: break
                }
            }
            return .success((dated: dated, undated: undated))
        } catch {
            return .failure(error)
        }
    }

    nonisolated static func fetchClassroom(token: String, from: Date, to: Date, tz: TimeZone) async -> Result<[SourceEntry], Error> {
        do {
            return .success(try await ClassroomClient(token: token).entries(from: from, to: to, tz: tz))
        } catch {
            return .failure(error)
        }
    }

    nonisolated static func fetchGoogle(token: String, ids: [String], write: Bool, from: Date, to: Date, tz: TimeZone) async -> Result<(entries: [SourceEntry], calendars: [GCalendar]), Error> {
        do {
            let client = GoogleCalendarClient(token: token)
            let cals = try await client.calendars()
            var selected = cals.filter { ids.contains($0.id) }
            if selected.isEmpty { selected = cals.filter { $0.primary == true } }
            if selected.isEmpty, let first = cals.first { selected = [first] }
            var out: [SourceEntry] = []
            for c in selected {
                let evs = try await client.events(calendarID: c.id, from: from, to: to)
                let canWrite = write && c.isWritable
                out += evs.compactMap { GoogleCalendarClient.entry($0, cal: c, tz: tz, writable: canWrite) }
            }
            return .success((entries: out, calendars: cals))
        } catch {
            return .failure(error)
        }
    }

    nonisolated static func fetchFeed(link: String?, source: SourceKind, from: Date, to: Date, tz: TimeZone) async -> Result<[SourceEntry], Error> {
        do {
            guard let link else { throw AppError.setup("Add the calendar's secret iCal address in Settings → Google.") }
            let text = try await ICS.fetch(link)
            let out: [SourceEntry] = ICS.parse(text, defaultTZ: tz).compactMap { ev in
                guard let start = ev.start, start >= from, start <= to else { return nil }
                var e = SourceEntry(id: "\(source.rawValue):ics:\(ev.uid):\(Int(start.timeIntervalSince1970))", source: source, title: ev.summary, start: start)
                e.end = ev.end
                e.allDay = ev.allDay
                e.note = ev.description
                e.webURL = safeLink(ev.url)
                e.detail = "Read-only calendar address"
                if ev.summary.lowercased().contains("exam") { e.kind = "Exam" }
                return e
            }
            return .success(out)
        } catch {
            return .failure(error)
        }
    }

    nonisolated static func mirrorToGoogle(token: String, calendarID: String, items: [SourceEntry], tz: TimeZone, cal: Calendar, from: Date, to: Date) async -> String? {
        let client = GoogleCalendarClient(token: token)
        do {
            let existing = try await client.events(calendarID: calendarID, from: from.addingTimeInterval(-86_400), to: to,
                                                   extra: [URLQueryItem(name: "privateExtendedProperty", value: "animoSource=canvas")])
            var byKey: [String: GEvent] = [:]
            for ev in existing {
                if let k = ev.extendedProperties?.priv?["animoKey"] { byKey[k] = ev }
            }
            var seen = Set<String>()
            for item in items {
                let key = CanvasCopy.key(item)
                seen.insert(key)
                let w = GoogleCalendarClient.mirrorWrite(for: item, key: key, tz: tz, cal: cal)
                if let ex = byKey[key] {
                    if ex.extendedProperties?.priv?["animoHash"] != w.extendedProperties?.priv?["animoHash"] {
                        _ = try await client.patch(calendarID, ex.id, w)
                    }
                } else {
                    _ = try await client.insert(calendarID, w)
                }
            }
            let now = Date()
            for (k, ev) in byKey where !seen.contains(k) {
                let start = ISO.parse(ev.start?.dateTime) ?? ev.start?.date.flatMap { DayDate.parse($0, tz) } ?? .distantPast
                if start > now { try await client.delete(calendarID, ev.id) }
            }
            return nil
        } catch {
            return "Couldn't update Canvas copies in Google Calendar: \(error.localizedDescription)"
        }
    }

    // MARK: Editing (two-way sync)

    struct WritableCalendar: Identifiable, Hashable {
        let source: SourceKind
        let calendarID: String
        let label: String
        var id: String { "\(source.rawValue)|\(calendarID)" }
    }

    func writableCalendars() -> [WritableCalendar] {
        var out: [WritableCalendar] = []
        if store.config.googleWriteEnabled && google.canWrite && !store.config.googleICSFallback {
            for c in googleCalendars where c.isWritable && c.id != store.config.googleMirrorCalendarID {
                out.append(WritableCalendar(source: .google, calendarID: c.id, label: "Google · " + c.name))
            }
        }
        if store.config.appleWriteEnabled && apple.hasAccess {
            for c in apple.calendars() where c.allowsContentModifications && c.calendarIdentifier != store.config.appleMirrorCalendarID {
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
        var end = e.end ?? e.start.addingTimeInterval(3600)
        if e.allDay, e.source == .google, end > e.start {
            end = end.addingTimeInterval(-86_400) // Google stores the day after an all-day event ends
        }
        return EventDraft(target: e.source, calendarID: calID, externalID: id, originalStart: e.start,
                          title: e.title, start: e.start, end: max(end, e.start), allDay: e.allDay, notes: e.note ?? "")
    }

    func save(_ d: EventDraft) async throws {
        switch d.target {
        case .google:
            let t = try await google.accessToken()
            let w = GoogleCalendarClient.write(from: d, tz: store.timeZone, cal: store.calendar)
            let client = GoogleCalendarClient(token: t)
            if let id = d.externalID {
                _ = try await client.patch(d.calendarID, id, w)
            } else {
                _ = try await client.insert(d.calendarID, w)
            }
        case .apple:
            try apple.save(d)
        default:
            throw AppError.other("This source is read-only.")
        }
        await refresh()
    }

    func delete(_ e: SourceEntry) async throws {
        guard e.writable, let id = e.externalID, let calID = e.calendarID else {
            throw AppError.other("This item is read-only.")
        }
        switch e.source {
        case .manual:
            deleteManual(id: id)
            return
        case .google:
            let t = try await google.accessToken()
            try await GoogleCalendarClient(token: t).delete(calID, id)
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

    func saveManual(_ t: ManualTask) {
        let isNew = !manualTasks.contains { $0.id == t.id }
        if let i = manualTasks.firstIndex(where: { $0.id == t.id }) {
            manualTasks[i] = t
        } else {
            manualTasks.append(t)
        }
        ManualTaskFile.save(manualTasks)
        regroup()
        if isNew { Sounds.play(.add) }
    }

    func deleteManual(id: String) {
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
        guard let i = manualTasks.firstIndex(where: { $0.id == id }) else { return }
        manualTasks[i].board = spot
        ManualTaskFile.save(manualTasks)
    }

    /// Where a task's note sits on the desktop. Saved without regrouping.
    func setDeskSpot(_ id: String, _ spot: DeskSpot?) {
        guard let i = manualTasks.firstIndex(where: { $0.id == id }) else { return }
        manualTasks[i].desk = spot
        ManualTaskFile.save(manualTasks)
    }

    /// Demo mode: sample notes on the board.
    func loadDemoBoard(_ tasks: [ManualTask]) {
        guard demo else { return }
        manualTasks = tasks
        regroup()
    }

    /// Rebuilds the groups from the last sync plus your own tasks, without reading any source again.
    func regroup() {
        let manual = manualEntries()
        groups = Grouper.group(fetched + manual.filter { !$0.undated }, cal: store.calendar)
        anytime = Self.anytimeGroups(fetchedUndated + manual.filter { $0.undated })
        publish()
    }

    /// Demo mode: sample tasks instead of your accounts.
    func loadDemo(dated: [SourceEntry], undated: [SourceEntry]) {
        fetched = dated
        fetchedUndated = undated
        lastSync = Date()
        status = [.canvas: .ok(dated.count), .apple: .ok(3)]
        regroup()
    }

    /// Reads your own tasks again (after the data folder moves).
    func reloadManual() {
        manualTasks = ManualTaskFile.load()
        regroup()
    }

    /// Keeps your own tasks in a station after you rename it.
    func renameStation(id: String, to name: String) {
        var changed = false
        for i in manualTasks.indices where manualTasks[i].stationID == id {
            manualTasks[i].kind = name
            changed = true
        }
        if changed { ManualTaskFile.save(manualTasks) }
    }

    // MARK: Settings helpers

    func loadGoogleCalendars() async {
        guard google.isConnected else { return }
        do {
            let t = try await google.accessToken()
            googleCalendars = try await GoogleCalendarClient(token: t).calendars()
        } catch {
            lastMessage = error.localizedDescription
        }
    }

    func testCanvas() async -> String {
        let cfg = store.config
        let now = Date()
        let r = await Self.fetchCanvas(cfg: cfg, token: Keychain.get(.canvasToken), feed: Keychain.get(.canvasFeedURL),
                                       cookies: session.client() == nil ? nil : session.cookies,
                                       from: now.addingTimeInterval(-7 * 86_400), to: now.addingTimeInterval(30 * 86_400), tz: store.timeZone)
        switch r {
        case .success(let res):
            let n = res.entries.count
            let found = "Connected. Found \(n) item\(n == 1 ? "" : "s") in the next 30 days."
            return res.note.map { found + " " + $0 } ?? found
        case .failure(let err): return err.localizedDescription
        }
    }
}
