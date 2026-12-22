import Foundation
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

    private let engine: SyncEngine
    private let completions: CompletionStore
    private let store: ConfigStore
    private var watch: AnyCancellable?
    private var clock: Timer?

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
            Task { @MainActor in self?.recompute() }
        }
        // (A few seconds either way let macOS do this together with other small jobs, which saves battery.)
        clock?.tolerance = 8
    }

    func recompute() {
        let cal = store.calendar
        let now = Date()
        let cfg = store.config
        let stations = Stations.list(cfg)
        let groups = engine.groups
        open = Rail.tickets(groups: groups, completions: completions, config: cfg, cal: cal, now: now)
        missed = Rail.missed(groups: groups, completions: completions, cal: cal, now: now)
        heldCount = groups.filter { $0.isTask && !completions.isDone($0) && completions.isParked($0, now: now) }.count
            + engine.anytime.filter { !completions.isDone($0) && completions.isParked($0, now: now) }.count
        next = open.first { $0.due(cal: cal) >= now }
        let horizon = now.addingTimeInterval(45 * 86_400)
        exams = groups.filter { g in
            guard g.isTask, !completions.isDone(g), !completions.isVoided(g) else { return false }
            let isTest = Stations.isExam(g, in: stations) || g.kind == "Quiz"
            return isTest && g.due(cal: cal) > now && g.start < horizon
        }
        .sorted { $0.start < $1.start }
        anytime = engine.anytime.filter { !completions.isDone($0) && !completions.isParked($0, now: now) }
        let start = cal.startOfDay(for: now)
        let day2 = cal.date(byAdding: .day, value: 1, to: start) ?? start
        let day3 = cal.date(byAdding: .day, value: 2, to: start) ?? start
        let wasDueToday = today.count
        today = open.filter { $0.start >= start && $0.start < day2 }
        if wasDueToday > 0, today.isEmpty, let served = completions.lastServed, now.timeIntervalSince(served) < 3 {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 450_000_000)   // after the serve sound
                Sounds.play(.allDone)
            }
        }
        tomorrow = open.filter { $0.start >= day2 && $0.start < day3 }
        overview = Overview.compute(groups: groups, completions: completions, config: cfg, cal: cal, now: now)
    }
}
