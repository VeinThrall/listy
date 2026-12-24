import Foundation
import AppKit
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
    /// Activities with no due date: from Classroom, starred emails and your own tasks.
    @Published private(set) var anytime: [DeadlineGroup] = []
    /// Everything the last sync read, kept so adding a task doesn't need a new sync.
    private var fetched: [SourceEntry] = []
    private var fetchedUndated: [SourceEntry] = []

    let store: ConfigStore
    let google: GoogleAuth
    let apple: AppleCalendarService
    let school: SchoolCalendar
    /// Demo mode shows sample tasks and never reads or writes anything.
    let demo: Bool
    private var timer: Timer?
    private var inboxTimer: Timer?
    /// One more try after a source fails.
    private var retry: Timer?
    private var retried = false
    /// A refresh asked for while one is running runs right after it, so no change is missed.
    private var again = false
    /// Counts the times you disconnected AnimoSpace or Google, so a read that was under way then isn't kept.
    private var signOuts = 0
    /// The last good read of each source, kept while a source can't be reached.
    private var lastGood: [SourceKind: [SourceEntry]] = [:]
    private var lastGoodUndated: [SourceKind: [SourceEntry]] = [:]
    private var wake: [NSObjectProtocol] = []
    /// Courses found in your sources (before any are hidden), for the course picker.
    @Published private(set) var courses: [CourseInfo] = []
    private var started = false
    weak var completions: CompletionStore?
    private var configWatch: AnyCancellable?

    init(config: ConfigStore, google: GoogleAuth, apple: AppleCalendarService, school: SchoolCalendar, demo: Bool = false) {
        self.store = config
        self.google = google
        self.apple = apple
        self.school = school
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
        let missing = EmptyReason.now(engine: self, store: store, school: school)
        Reminders.schedule(groups: groups, anytime: anytime, completions: completions, config: store.config, cal: cal, tz: store.timeZone,
                           incomplete: missing != .clear && missing != .reading)
    }

    /// What went wrong the last time a source was read, if anything did. AnimoSpace first.
    var problem: String? {
        let kinds: [SourceKind] = [.canvas] + SourceKind.allCases.filter { $0 != .canvas }
        return kinds.compactMap { status[$0] }.first { $0.isError }?.text
    }

    /// Emails with a date, for Exam Prep.
    var mail: [SourceEntry] { groups.flatMap(\.entries).filter { $0.source == .gmail } }

    var subtitle: String {
        if syncing { return "Syncing…" }
        guard let lastSync else { return "Not synced yet" }
        // (Offline since yesterday, "3:05 PM" would look like today's.)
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
        Task { await refresh() }
    }

    /// Nobody's signed in to Listy: it reads nothing, and says nothing about your tasks in notices or widgets. (They're still
    /// here for when you're back.)
    func stop() {
        started = false
        for t in [timer, inboxTimer, retry] { t?.invalidate() }
        timer = nil
        inboxTimer = nil
        retry = nil
        again = false
        for seen in wake {
            NSWorkspace.shared.notificationCenter.removeObserver(seen)
            NotificationCenter.default.removeObserver(seen)
            DistributedNotificationCenter.default().removeObserver(seen)
        }
        wake = []
        guard !demo else { return }
        Connectivity.shared.onReturn = nil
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
        await SignIns.shared.open()
        // (macOS may have kept it waiting for your password. Locked meanwhile, Listy reads nothing.)
        guard started else { return }
        google.wake()
        school.wake()
        if syncing {
            again = true
            return
        }
        syncing = true
        defer {
            syncing = false
            if again {
                again = false
                Task { @MainActor in await self.refresh() }
            }
        }

        let cfg = store.config
        let round = signOuts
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

        // Google token first (shared by Gmail, Classroom and Calendar), then every source is read at the same time.
        var gToken: String?
        var tokenError: String?
        let needsAPI = cfg.gmailEnabled || cfg.classroomEnabled || (cfg.googleCalendarEnabled && !cfg.googleICSFallback)
        if needsAPI {
            do {
                gToken = try await google.accessToken()
            } catch {
                tokenError = error.localizedDescription
            }
        }
        let canvasFeed = school.link
        let googleFeed = Keychain.get(.googleICSURL)
        let account = google.email
        let write = cfg.googleWriteEnabled && google.canWrite
        // A fixed copy for the reads that run at the same time (a var can't be shared between them safely).
        let token = gToken

        async let canvasRead = Self.readCanvas(cfg.canvasEnabled, feed: canvasFeed, from: from, to: to, tz: tz)
        async let gmailRead = Self.readGmail(cfg.gmailEnabled ? token : nil, query: cfg.gmailQuery, max: cfg.gmailMax,
                                             from: from, to: to, tz: tz, account: account, school: cfg.canvasBaseURL)
        async let classroomRead = Self.readClassroom(cfg.classroomEnabled ? token : nil, from: from, to: to, tz: tz)
        async let googleRead = Self.readGoogle(cfg.googleCalendarEnabled, fallback: cfg.googleICSFallback, feed: googleFeed,
                                               token: token, ids: cfg.googleCalendarIDs, write: write, from: from, to: to, tz: tz)
        let (r1, r2, r5, r4) = await (canvasRead, gmailRead, classroomRead, googleRead)
        guard isStillWanted(round) else { return }

        // Canvas. If a read fails, the tasks from the last good read stay on the rail (a hiccup never empties it).
        var canvasEntries: [SourceEntry] = []
        var canvasOK = false
        switch r1 {
        case nil:
            newStatus[.canvas] = .off
            lastGood[.canvas] = nil
        case .success(let r)?:
            canvasEntries = CanvasFeed.merged(r, with: lastGood[.canvas], since: from, tz: tz)
            canvasOK = true
            lastGood[.canvas] = canvasEntries
            newStatus[.canvas] = .ok(r.count)
        case .failure(let err)?:
            canvasEntries = lastGood[.canvas] ?? []
            newStatus[.canvas] = .error(Self.failureNote(err.localizedDescription, keeping: lastGood[.canvas]))
        }
        // Gmail
        if !cfg.gmailEnabled {
            newStatus[.gmail] = .off
            lastGood[.gmail] = nil
            lastGoodUndated[.gmail] = nil
        } else {
            switch r2 {
            case .success(let r)?:
                entries += r.dated
                undatedMail = r.undated
                lastGood[.gmail] = r.dated
                lastGoodUndated[.gmail] = r.undated
                newStatus[.gmail] = .ok(r.dated.count)
            case .failure(let err)?:
                entries += lastGood[.gmail] ?? []
                undatedMail = lastGoodUndated[.gmail] ?? []
                newStatus[.gmail] = .error(Self.failureNote(err.localizedDescription, keeping: lastGood[.gmail]))
            case nil:
                entries += lastGood[.gmail] ?? []
                undatedMail = lastGoodUndated[.gmail] ?? []
                newStatus[.gmail] = .error(Self.failureNote(tokenError ?? "Sign in to Google again.", keeping: lastGood[.gmail]))
            }
        }

        // Google Classroom
        var classroomUndated: [SourceEntry] = []
        if !cfg.classroomEnabled {
            newStatus[.classroom] = .off
            lastGood[.classroom] = nil
            lastGoodUndated[.classroom] = nil
        } else {
            switch r5 {
            case .success(let e)?:
                let dated = e.filter { !$0.undated }
                entries += dated
                classroomUndated = e.filter { $0.undated }
                lastGood[.classroom] = dated
                lastGoodUndated[.classroom] = classroomUndated
                newStatus[.classroom] = .ok(e.count)
            case .failure(let err)?:
                entries += lastGood[.classroom] ?? []
                classroomUndated = lastGoodUndated[.classroom] ?? []
                newStatus[.classroom] = .error(Self.failureNote(err.localizedDescription, keeping: lastGood[.classroom]))
            case nil:
                entries += lastGood[.classroom] ?? []
                classroomUndated = lastGoodUndated[.classroom] ?? []
                newStatus[.classroom] = .error(Self.failureNote(tokenError ?? "Sign in to Google again.", keeping: lastGood[.classroom]))
            }
        }

        // Google Calendar
        if !cfg.googleCalendarEnabled {
            newStatus[.google] = .off
            lastGood[.google] = nil
        } else {
            switch r4 {
            case .success(let r)?:
                entries += r.entries
                if let cals = r.calendars { googleCalendars = cals }
                lastGood[.google] = r.entries
                newStatus[.google] = .ok(r.entries.count)
            case .failure(let err)?:
                entries += lastGood[.google] ?? []
                newStatus[.google] = .error(Self.failureNote(err.localizedDescription, keeping: lastGood[.google]))
            case nil:
                entries += lastGood[.google] ?? []
                newStatus[.google] = .error(Self.failureNote(tokenError ?? "Sign in to Google again.", keeping: lastGood[.google]))
            }
        }

        // Apple Calendar (on this Mac, so it's read directly)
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
        } else {
            // (It's only ever on once you've allowed it.)
            newStatus[.apple] = .error("Listy isn't allowed to read your Mac's calendars any more. Allow it again in Connections.")
        }

        // Copy Canvas deadlines into calendars (two-way sync). Only after a successful Canvas read,
        // so a failed read never removes copies.
        if canvasOK {
            let upcoming = CanvasCopy.wanted(canvasEntries, hiding: Set(cfg.hiddenCourses), cal: cal, now: now)
            if cfg.googleWriteEnabled, google.canWrite, let calID = cfg.googleMirrorCalendarID, let t = gToken {
                if let m = await Self.mirrorToGoogle(GoogleCalendarClient(token: t), calendarID: calID, items: upcoming, tz: tz, cal: cal, from: now, to: to,
                                                      wanted: { [weak self] in self?.isStillWanted(round) ?? false }) {
                    messages.append(m)
                }
            }
            if cfg.appleWriteEnabled, apple.hasAccess, isStillWanted(round), let calID = cfg.appleMirrorCalendarID {
                if let m = apple.mirror(items: upcoming, calendarID: calID, from: now, to: to) {
                    messages.append(m)
                }
            }
            // (Copying takes a while too.)
            guard isStillWanted(round) else { return }
        }

        entries += canvasEntries

        // Fill in course codes from titles, using codes seen elsewhere.
        let known = Set(entries.compactMap { $0.course }).filter { $0.count >= 4 }
        for i in entries.indices where entries[i].course == nil {
            let upper = entries[i].title.uppercased()
            entries[i].course = known.first { upper.contains($0) }
        }

        var starred = undatedMail
        for i in starred.indices { starred[i].undated = true }

        // (AnimoSpace's calendar never brings any. What an earlier build read goes.)
        lastGoodUndated[.canvas] = nil

        // Changed on another Mac meanwhile (iCloud Drive)? On this one you may never open the window.
        catchUp()
        completions?.catchUp()
        AppModel.shared.notes?.catchUp()

        fetched = entries
        fetchedUndated = classroomUndated + starred
        undated = undatedMail
        status = newStatus
        lastMessage = messages.isEmpty ? nil : messages.joined(separator: "\n")
        if Self.isUpdate(newStatus) { lastSync = Date() }
        rebuild()
        if let lastSync { SourceCache.save(SourceCache(dated: fetched, undated: fetchedUndated, saved: lastSync)) }

        // A source that failed (often just the Wi-Fi) is tried again in a minute and a half, once.
        retry?.invalidate()
        guard started else { return }
        if newStatus.values.contains(where: { if case .error = $0 { return true } else { return false } }) && !retried {
            retried = true
            retry = Timer.scheduledTimer(withTimeInterval: 90, repeats: false) { [weak self] _ in
                Task { @MainActor in await self?.refresh() }
            }
        } else {
            retried = false
        }
    }

    /// While your tasks were being read, Listy was locked, or you disconnected AnimoSpace: what was read isn't kept. (After
    /// a sign-out, the rest is read again.)
    private func isStillWanted(_ round: Int) -> Bool {
        guard started else { return false }
        guard round == signOuts else {
            again = true
            return false
        }
        return true
    }

    /// Whether anything new was read. When nothing could be (no Wi-Fi), what's on the rail is as old as it was.
    nonisolated static func isUpdate(_ status: [SourceKind: SourceStatus]) -> Bool {
        let on = status.values.filter { $0 != .off }
        return on.isEmpty || on.contains { !$0.isError }
    }

    /// The error text for a source that couldn't be read, and whether its tasks from last time are still shown.
    nonisolated static func failureNote(_ message: String, keeping last: [SourceEntry]?) -> String {
        guard let last, !last.isEmpty else { return message }
        return message + " Showing the \(last.count) from the last update."
    }

    // MARK: Readers (each one is skipped when its source is off; they all run at the same time)

    nonisolated static func readCanvas(_ on: Bool, feed: String?, from: Date, to: Date, tz: TimeZone) async -> Result<[SourceEntry], Error>? {
        guard on else { return nil }
        return await CanvasFeed.fetch(feed, from: from, to: to, tz: tz)
    }

    nonisolated static func readGmail(_ token: String?, query: String, max: Int, from: Date, to: Date, tz: TimeZone,
                                      account: String?, school: String?) async -> Result<(dated: [SourceEntry], undated: [SourceEntry]), Error>? {
        guard let token else { return nil }
        return await fetchGmail(token: token, query: query, max: max, from: from, to: to, tz: tz, account: account, school: school)
    }

    nonisolated static func readClassroom(_ token: String?, from: Date, to: Date, tz: TimeZone) async -> Result<[SourceEntry], Error>? {
        guard let token else { return nil }
        return await fetchClassroom(token: token, from: from, to: to, tz: tz)
    }

    /// Google Calendar, through its secret iCal address or the API. `calendars` is nil for the iCal address.
    nonisolated static func readGoogle(_ on: Bool, fallback: Bool, feed: String?, token: String?, ids: [String], write: Bool,
                                       from: Date, to: Date, tz: TimeZone) async -> Result<(entries: [SourceEntry], calendars: [GCalendar]?), Error>? {
        guard on else { return nil }
        if fallback {
            switch await fetchFeed(link: feed, source: .google, from: from, to: to, tz: tz) {
            case .success(let e): return .success((entries: e, calendars: nil))
            case .failure(let err): return .failure(err)
            }
        }
        guard let token else { return nil }
        switch await fetchGoogle(token: token, ids: ids, write: write, from: from, to: to, tz: tz) {
        case .success(let r): return .success((entries: r.entries, calendars: Optional(r.calendars)))
        case .failure(let err): return .failure(err)
        }
    }

    // MARK: Fetchers (run off the main actor)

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

    nonisolated static func fetchGmail(token: String, query: String, max: Int, from: Date, to: Date, tz: TimeZone, account: String?,
                                       school: String?) async -> Result<(dated: [SourceEntry], undated: [SourceEntry]), Error> {
        do {
            let client = GmailClient(token: token)
            let ids = try await client.search(query: query, max: Swift.max(1, Swift.min(max, 100)))
            var found: [(sent: Date, entry: SourceEntry)] = []
            var undated: [SourceEntry] = []
            for id in ids {
                let m = try await client.message(id)
                switch GmailParser.parse(m, account: account, school: school, from: from, to: to, tz: tz) {
                case .dated(let e): found.append((sent: m.sent, entry: e))
                case .undated(let e): undated.append(e)
                case .skip: break
                }
            }
            return .success((dated: GmailParser.latest(found), undated: undated))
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
            guard let link else { throw AppError.setup("Add the calendar's secret iCal address in Connections.") }
            return .success(feedEntries(try await ICS.fetch(link), source: source, from: from, to: to, tz: tz))
        } catch {
            return .failure(error)
        }
    }

    /// What's in a calendar from `from` to `to`. Something that repeats is there once for each of its dates.
    nonisolated static func feedEntries(_ text: String, source: SourceKind, from: Date, to: Date, tz: TimeZone) -> [SourceEntry] {
        ICS.between(ICS.parse(text, defaultTZ: tz), from: from, to: to, tz: tz).compactMap { ev in
            guard let start = ev.start else { return nil }
            var e = SourceEntry(id: "\(source.rawValue):ics:\(ev.uid):\(Int(start.timeIntervalSince1970))", source: source, title: ev.summary, start: start)
            e.end = ev.end
            e.allDay = ev.allDay
            e.note = ev.description
            e.webURL = safeLink(ev.url)
            e.detail = "Read-only calendar address"
            if Stations.saysExam(ev.summary) { e.kind = "Exam" }
            return e
        }
    }

    /// (`wanted` is asked before each change: when you sign out, no more of your school tasks are copied.)
    nonisolated static func mirrorToGoogle(_ client: some GoogleCopies, calendarID: String, items: [SourceEntry], tz: TimeZone, cal: Calendar,
                                           from: Date, to: Date, wanted: @MainActor @Sendable () -> Bool) async -> String? {
        do {
            let existing = try await client.events(calendarID: calendarID, from: from.addingTimeInterval(-CanvasCopy.reach), to: to,
                                                   extra: [URLQueryItem(name: "privateExtendedProperty", value: "animoSource=canvas")])
            var found: [(key: String, copy: GEvent)] = []
            for ev in existing {
                if let key = ev.extendedProperties?.priv?["animoKey"] { found.append((key: key, copy: ev)) }
            }
            let (byKey, twice) = CanvasCopy.sorted(found)
            for ev in twice {
                guard await wanted() else { return nil }
                try await client.delete(calendarID, ev.id)
            }
            var seen = Set<String>()
            for item in items {
                guard await wanted() else { return nil }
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
                guard await wanted() else { return nil }
                let start = ISO.parse(ev.start?.dateTime) ?? ev.start?.date.flatMap { DayDate.parse($0, tz) } ?? .distantPast
                if start > now { try await client.delete(calendarID, ev.id) }
            }
            return nil
        } catch {
            return "Couldn't update Canvas copies in Google Calendar: \(error.localizedDescription)"
        }
    }

    /// You picked another calendar for the copies of your deadlines, or none: the ones that are still to come leave the
    /// calendar they're in now. (Only Listy's own. The next sync puts them in the new one.)
    func leaveCopies(in calendarID: String?, of kind: SourceKind) async {
        guard !demo, started, let calendarID else { return }
        // (A sync that's still going doesn't put any more of them there.)
        signOuts += 1
        let now = Date(), to = now.addingTimeInterval(400 * 86_400)
        var trouble: String?
        // (Nothing goes when you've picked that calendar again by now.)
        if kind == .apple {
            if store.config.appleMirrorCalendarID != calendarID {
                trouble = apple.mirror(items: [], calendarID: calendarID, from: now, to: to)
            }
        } else {
            do {
                let client = GoogleCalendarClient(token: try await google.accessToken())
                trouble = await Self.mirrorToGoogle(client, calendarID: calendarID, items: [], tz: store.timeZone, cal: store.calendar,
                                                    from: now, to: to, wanted: { self.store.config.googleMirrorCalendarID != calendarID })
            } catch {
                trouble = error.localizedDescription
            }
        }
        await refresh()
        if let trouble { lastMessage = trouble }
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

    /// Shows the tasks from the last update right away at launch (and when offline), until the first sync finishes.
    func loadCache() {
        guard !demo, fetched.isEmpty else { return }
        guard let c = SourceCache.load() else {
            // (Your own tasks are here all the same.)
            rebuild()
            return
        }
        fetched = c.dated
        fetchedUndated = c.undated
        for e in c.dated { lastGood[e.source, default: []].append(e) }
        for e in c.undated { lastGoodUndated[e.source, default: []].append(e) }
        lastSync = lastSync ?? c.saved
        rebuild()
    }

    /// Syncs again when the Mac wakes up, when the internet comes back, and when you come back to Listy
    /// after a while.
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
        Connectivity.shared.onReturn = { [weak self] in
            Task { @MainActor in await self?.refresh() }
        }
        Connectivity.shared.start()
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

    /// You disconnected AnimoSpace: its tasks go too. (They're back when you connect it again.)
    func forgetSchool() { forget([.canvas]) }

    /// You disconnected Google: what came from it goes too, from the rail and from the file for the next launch.
    func forgetGoogle() {
        // (A secret calendar address works without the account.)
        let own = store.config.googleICSFallback
        forget(own ? [.gmail, .classroom] : [.gmail, .classroom, .google])
        undated = []
        if !own { googleCalendars = [] }
    }

    private func forget(_ gone: Set<SourceKind>) {
        // (A sync that's still going doesn't keep what it read.)
        signOuts += 1
        for kind in gone {
            lastGood[kind] = nil
            lastGoodUndated[kind] = nil
        }
        fetched.removeAll { gone.contains($0.source) }
        fetchedUndated.removeAll { gone.contains($0.source) }
        rebuild()
        guard !demo else { return }
        SourceCache.save(SourceCache(dated: fetched, undated: fetchedUndated, saved: lastSync ?? Date()))
        Task { await refresh() }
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
        await SignIns.shared.open()
        school.wake()
        let now = Date()
        let r = await CanvasFeed.fetch(school.link, from: now.addingTimeInterval(-86_400), to: now.addingTimeInterval(30 * 86_400), tz: store.timeZone)
        switch r {
        case .success(let res):
            let n = res.filter { $0.start >= now }.count
            return "Connected. Found \(n) item\(n == 1 ? "" : "s") in the next 30 days."
        case .failure(let err): return err.localizedDescription
        }
    }
}
