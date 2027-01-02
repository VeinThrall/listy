import AppKit
import Combine

/// The lists every screen shows (open tickets, missed, exams coming up, no due date, this week's counts),
/// worked out once after each change instead of again in every view on every redraw.
@MainActor
final class Kitchen: ObservableObject {
    @Published private(set) var open: [DeadlineGroup] = []
    @Published private(set) var missed: [DeadlineGroup] = []
    @Published private(set) var heldCount = 0
    @Published private(set) var next: DeadlineGroup?
    /// Quizzes and exams in the next 45 days, soonest first.
    @Published private(set) var exams: [DeadlineGroup] = []
    /// Unfinished activities with no due date.
    @Published private(set) var anytime: [DeadlineGroup] = []
    @Published private(set) var today: [DeadlineGroup] = []
    @Published private(set) var tomorrow: [DeadlineGroup] = []
    @Published private(set) var overview = OverviewResult(window: DateInterval(start: Date(), duration: 1))
    /// Goes up once a minute, for everything that says how long there's left.
    @Published private(set) var minute = 0

    private let engine: SyncEngine
    private let completions: CompletionStore
    private let store: ConfigStore
    private var watch: AnyCancellable?
    private var clock: Timer?
    private var jumps: AnyCancellable?

    /// (For measuring how the spike burns, with sample data only: six done tickets. A seventh would light the lighter by itself.)
    func fillSpike() { completions.loadDemoSpike(Array(Demo.spike(now: Date(), 7).dropFirst(completions.spike.count + 1))) }

    init(engine: SyncEngine, completions: CompletionStore, store: ConfigStore) {
        self.engine = engine
        self.completions = completions
        self.store = store
        recompute()
        watch = Publishers.Merge3(engine.objectWillChange, completions.objectWillChange, store.objectWillChange)
            .debounce(for: .milliseconds(40), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.recompute() }
        // Times move on even when nothing changes: refresh "late" and "today" once a minute.
        clock = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        // (A few seconds either way let macOS do this together with other small jobs, which saves battery.)
        clock?.tolerance = 8
        // That clock stands still while the Mac sleeps, so in the morning it has up to a minute to go. The time is looked at as
        // soon as the Mac wakes, when the day turns, and when its clock is set. (They come together, and on any thread.)
        jumps = Publishers.Merge3(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification),
                                  NotificationCenter.default.publisher(for: .NSCalendarDayChanged),
                                  NotificationCenter.default.publisher(for: .NSSystemClockDidChange))
            .debounce(for: .milliseconds(100), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
    }

    /// A minute has gone by.
    func tick() {
        recompute()
        minute += 1
    }

    /// Sets a list only when it's different: every page that shows one is drawn again when it's set.
    private func set<List: Equatable>(_ list: ReferenceWritableKeyPath<Kitchen, List>, _ new: List) {
        if self[keyPath: list] != new { self[keyPath: list] = new }
    }

    func recompute() {
        let cal = store.calendar
        let now = Date()
        let cfg = store.config
        let stations = Stations.list(cfg)
        let groups = engine.groups
        let hanging = Rail.tickets(groups: groups, completions: completions, config: cfg, cal: cal, now: now)
        set(\.open, hanging)
        set(\.missed, Rail.missed(groups: groups, completions: completions, cal: cal, now: now))
        set(\.heldCount, TaskListSheet.parked(groups: groups, anytime: engine.anytime, completions: completions, now: now).count)
        set(\.next, hanging.first { $0.due(cal: cal, now: now) >= now })
        let horizon = now.addingTimeInterval(Double(SyncEngine.examDays) * 86_400)
        set(\.exams, groups.filter { g in
            guard g.isTask, !completions.isDone(g), !completions.isVoided(g) else { return false }
            let isTest = Stations.isExam(g, in: stations) || g.kind == "Quiz"
            return isTest && g.due(cal: cal, now: now) > now && g.start < horizon
        }
        .sorted { $0.start < $1.start })
        set(\.anytime, engine.anytime.filter { !completions.isDone($0) && !completions.isParked($0, now: now) })
        let start = cal.startOfDay(for: now)
        let day2 = cal.endOfDay(for: start)
        let day3 = cal.endOfDay(for: day2)
        let wasDueToday = today.count
        // (An exam week is on every one of its days.)
        set(\.today, CalDays.things(on: start, hanging, cal: cal))
        if wasDueToday > 0, today.isEmpty, let served = completions.lastServed, now.timeIntervalSince(served) < 3 {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 450_000_000)   // after the serve sound
                Sounds.play(.allDone)
            }
        }
        set(\.tomorrow, hanging.filter { $0.start >= day2 && $0.start < day3 })
        set(\.overview, Overview.compute(groups: groups, completions: completions, config: cfg, cal: cal, now: now))
    }
}
