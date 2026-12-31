import SwiftUI

// MARK: - Which tasks hang on the rail

enum Rail {
    /// "2D 5H", "4D", "3H": how far away (or how late) a time is.
    static func span(hours: Double) -> String {
        // (Whole hours first: 47.6 is two days, not a day and 24 hours.)
        let h: Int = Int(abs(hours).rounded())
        let d: Int = h / 24
        let rem: Int = h % 24
        if d == 0 { return "\(max(1, h))H" }
        if d < 3 && rem > 0 { return "\(d)D \(rem)H" }
        return "\(d)D"
    }

    /// Red when late, amber within a day, green otherwise.
    static func ageColor(late: Bool, hours: Double) -> Color {
        if late { return Theme.late }
        if hours <= 24 { return Color(hex: 0xC77700) }
        return Color(hex: 0x2E7D4F)
    }

    /// Missed tickets stay on the rail for three weeks, then only show in the Missed list.
    static let lookBack: TimeInterval = 21 * 86_400

    /// Open tickets: unfinished tasks due within `daysAhead`, plus recently missed ones, minus anything held or voided.
    /// A repeating task shows only its next open date, and the one you missed. Missed come first, then soonest due.
    @MainActor
    static func tickets(groups: [DeadlineGroup], completions: CompletionStore, config: Config, cal: Calendar, now: Date = Date()) -> [DeadlineGroup] {
        let horizon = cal.date(byAdding: .day, value: config.daysAhead, to: cal.startOfDay(for: now)) ?? now
        let open = groups
            .filter { $0.isTask && !completions.isDone($0) && !completions.isParked($0, now: now) }
            .map { (task: $0, due: $0.due(cal: cal, now: now)) }
            // (An all-day one on the last day is due when that day is over.)
            .filter { $0.due > now.addingTimeInterval(-lookBack) && $0.due <= horizon }
            .sorted { $0.due < $1.due }
        var seenSeries = Set<String>()
        let firstOfEach = open.filter { t in
            guard let s = t.task.series else { return true }
            return seenSeries.insert(t.due < now ? s + "|late" : s).inserted
        }
        // (Already soonest first, so the ones you missed are in front.)
        return firstOfEach.map { $0.task }
    }

    /// Every unfinished task whose due time has passed, leaving out held and voided ones. (A repeating one counts for three
    /// weeks back, or a daily one you've given up on would be missed hundreds of times.)
    @MainActor
    static func missed(groups: [DeadlineGroup], completions: CompletionStore, cal: Calendar, now: Date = Date()) -> [DeadlineGroup] {
        groups
            .filter { $0.isTask && !completions.isDone($0) && !completions.isParked($0, now: now) }
            .map { (task: $0, due: $0.due(cal: cal, now: now)) }
            .filter { $0.due < now && ($0.task.series == nil || $0.due > now.addingTimeInterval(-lookBack)) }
            .sorted { $0.due > $1.due }
            .map { $0.task }
    }

    /// Which of your stations (Settings → Stations) a task goes to.
    static func station(_ g: DeadlineGroup, _ list: [StationDef]) -> StationDef { Stations.station(for: g, in: list) }

    /// Plain text from a description that may hold HTML.
    static func plain(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "</p>", with: "\n", options: .caseInsensitive)
        t = t.replacingOccurrences(of: "<[^<>]+>", with: "", options: .regularExpression)
        for (a, b) in [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        t = linkNames(t)
        t = t.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\n\\s*\\n+", with: "\n", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Turns a link written as "[Week 9 class] (https://…)" into its name.
    static func linkNames(_ s: String) -> String {
        s.replacingOccurrences(of: #"\[([^\[\]\n]{1,200})\] ?\(https?://[^\s()]+\)"#, with: "$1", options: .regularExpression)
    }

    /// The order number printed on a task's ticket, the same everywhere the task shows up.
    /// (Four digits: with three, two of thirty tickets had the same one about every third time.)
    static func number(_ seed: Int) -> String { String(format: "#%04ld", seed % 10_000) }

    /// For your own task: saves the title and note you wrote on its ticket. Nil for tasks from school (one you'd also added
    /// yourself is too: its ticket shows the school's words, and those aren't what you wrote).
    @MainActor
    static func rewrite(_ g: DeadlineGroup, engine: SyncEngine) -> ((String, String?) -> Void)? {
        guard DeskPick.isMine(g), engine.manualTask(for: g) != nil else { return nil }
        return { title, note in
            guard var t = engine.manualTask(for: g) else { return }
            t.title = title
            t.note = note
            engine.saveManual(t)
            AppModel.shared.cook?.rename(g.taskKey, to: title)
        }
    }

    struct HoldOption: Hashable {
        let label: String
        let date: Date
    }

    /// Choices in a ticket's Hold menu.
    static func holdOptions(for g: DeadlineGroup, cal: Calendar, now: Date = Date()) -> [HoldOption] {
        let today = cal.startOfDay(for: now)
        func morning(_ days: Int, from base: Date) -> Date {
            let d = cal.date(byAdding: .day, value: days, to: base) ?? base
            return cal.date(bySettingHour: 7, minute: 0, second: 0, of: d) ?? d
        }
        var out = [HoldOption(label: "Tomorrow", date: morning(1, from: today)),
                   HoldOption(label: "In 3 days", date: morning(3, from: today)),
                   HoldOption(label: "Next week", date: morning(7, from: today))]
        let due = cal.startOfDay(for: g.start)
        if let days = cal.dateComponents([.day], from: today, to: due).day, days > 3 {
            out.append(HoldOption(label: "2 days before it's due", date: morning(-2, from: due)))
        }
        return out
    }
}

/// A short message above the counter with an Undo button.
struct RailToast: Identifiable, Equatable {
    enum Kind: Equatable { case served, held, voided, added }
    let id = UUID()
    let kind: Kind
    let key: String
    let text: String
    /// The other tasks it's about.
    var more: [String] = []

    /// What happened, for VoiceOver (the slip shows it as a symbol).
    var label: String {
        switch kind {
        case .served: return "Done"
        case .held: return "On hold"
        case .voided: return "Taken off the rail"
        case .added: return "Added"
        }
    }

    var symbol: String {
        switch kind {
        case .served: return "checkmark"
        case .held: return "pause.fill"
        case .voided: return "eye.slash"
        case .added: return "plus"
        }
    }
}

// MARK: - The Orders page

struct RailView: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var kitchen: Kitchen
    @Binding var selection: DeadlineGroup?
    @Binding var taskList: TaskListKind?
    /// Opens the Get cooking page for a ticket.
    let onCook: (DeadlineGroup) -> Void
    @State private var station = "All"
    @State private var toast: RailToast?
    /// Places on the rails that stay free for a moment: with the others closing up at once, a quick second tick would land on
    /// the wrong ticket.
    @StateObject private var places = TickedLines()
    @State private var moves = RailMoves()
    @State private var aside = SpikeAside()
    /// How high a room's counter is at the bottom of this window. The rails end there.
    @State private var counter = RoomWall.counter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var room: Room? { store.config.room }

    var body: some View {
        let cal = store.calendar
        let fmt = Fmt(tz: store.timeZone)
        let now = Date()
        let list = Stations.list(store.config)
        let current = list.first { $0.id == station }
        let shown = filtered(kitchen.open, current, list)
        let anytime = filtered(kitchen.anytime, current, list)
        let hung = places.hung(shown + anytime)
        let _ = moves.look(at: hung.map(\.id), station: station)

        let view = store.config.tasksView
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.m) {
                StationBar(list: list, open: kitchen.open + kitchen.anytime, current: current, room: room) { station = $0?.id ?? "All" }
                CounterBar(
                    served: completions.items.count,
                    held: kitchen.heldCount,
                    missed: kitchen.missed.count,
                    room: room,
                    openServed: { taskList = .completed },
                    openHeld: { taskList = .held },
                    openMissed: { taskList = .missing }
                )
            }
            .transaction { if DemoSpeed.tries.contains("bars") { $0.animation = nil } }
            .padding(.horizontal, Space.page)
            .padding(.top, Space.xl)
            switch view {
            case .rail:
                // (Room at the bottom to scroll the last rail clear of the spike.)
                railArea(shown, anytime, current: current, list: list, now: now, cal: cal, fmt: fmt, bottom: clear)
                    .padding(.bottom, room == nil ? 0 : counter)
            case .notes:
                notesArea(shown + anytime, current: current, list: list, now: now, cal: cal, horizontal: false)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, Space.m)
            case .both:
                let school = shown.filter { !Self.isMine($0) }
                let schoolAnytime = anytime.filter { !Self.isMine($0) }
                let mine = (shown + anytime).filter(Self.isMine)
                VStack(alignment: .leading, spacing: 0) {
                    railArea(school, schoolAnytime, current: current, list: list, now: now, cal: cal, fmt: fmt,
                             bottom: room == nil ? Space.l : SoftEnd.height, others: !mine.isEmpty)
                        .modifier(SoftEnd(room: room, notes: !mine.isEmpty))
                    if !mine.isEmpty {
                        notesArea(mine, current: current, list: list, now: now, cal: cal, horizontal: true)
                            .frame(height: 214)
                            // (It ends where the spike begins, and what's left of it fades out there.)
                            .mask {
                                HStack(spacing: 0) {
                                    Rectangle()
                                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: Space.m)
                                }
                            }
                            .padding(.trailing, Space.page + RailRows.spike)
                    }
                }
                .padding(.bottom, 64)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // (Done tickets find the spike by it.)
        .coordinateSpace(.named(SpikeFlight.page))
        .background(SpikePage(aside: aside, room: room) { counter = (RoomWall.counter * RoomWall.scale($0)).rounded() })
        .overlay(alignment: .bottomLeading) {
            if let t = toast, !DemoSpeed.tries.contains("toast") {
                UndoSlip(text: t.text, symbol: t.symbol, label: t.label) { undo(t) }
                    .frame(maxWidth: 280, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .padding(.leading, Space.page)
                    .padding(.trailing, Space.page + SpikeView.size.width * 0.75)
                    .padding(.bottom, Space.l)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .listyDemoServe)) { _ in
            // Demo screenshots only: the same Done as the button on a ticket.
            if engine.demo, let g = kitchen.open.first(where: { !completions.isDone($0) && $0.isTask }) {
                serve(g, cal: store.calendar)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // The rail's spike: done tickets go here, and at seven the lighter burns them. (Sticky notes burn by themselves.)
            if view != .notes, !DemoSpeed.tries.contains("spike") { doneSpot(list).modifier(StandAside(aside: aside)) }
        }
        .animation(.easeOut(duration: 0.2), value: toast)
        .background { if DemoSpeed.tries.contains("beats") { Color.clear.modifier(MoveBeats(part: places.closing ? 1 : 0)) } }
        .animation(DemoSpeed.tries.contains(places.closing ? "close" : "fly") ? nil : Animation.easeInOut(duration: SpikeFlight.seconds).tried(), value: hung.map { places.isFree($0.taskKey) ? "free " + $0.id : $0.id })
        .allowsHitTesting(!(places.closing && DemoSpeed.tries.contains("quiet")))
        // (Another station's tickets, or another style: nothing's left to keep free.)
        .onChange(of: station) { places.goNow() }
        .onChange(of: view) { places.goNow() }
        .animation(.easeInOut(duration: 0.25), value: view)
        .onReceive(NotificationCenter.default.publisher(for: .listyTaskAdded)) { note in
            if let title = note.userInfo?["title"] as? String, let key = note.userInfo?["id"] as? String {
                // (One that's far off isn't on the rail yet, so it says from when.)
                let later = engine.manualTask(id: key).flatMap { NewTask.later($0, daysAhead: store.config.daysAhead, cal: store.calendar) }
                show(RailToast(kind: .added, key: key, text: UndoSlip.words(title, later)))
            }
        }
    }

    /// Where done tickets go: the spike, or the room's jar, box or card.
    @ViewBuilder private func doneSpot(_ list: [StationDef]) -> some View {
        let wait = reduceMotion ? 0 : SpikeFlight.lands
        if let room, room.done != .spike {
            RoomDone(room: room, slips: completions.spike, onEmptied: { completions.burnSpike($0) }, wait: wait, black: store.config.appearance == .black)
                .padding(.trailing, RoomDone.trailing)
        } else {
            SpikeView(slips: completions.spike, stripe: { Rail.slipStripe($0, engine: engine, list: list) }, onBurned: { completions.burnSpike($0) }, wait: wait)
                .padding(.trailing, SpikeFlight.corner.width)
                .padding(.bottom, SpikeFlight.corner.height)
        }
    }

    /// Room under the last rail, to scroll its tickets clear of the spike. (In a room they end at the counter.)
    private var clear: CGFloat {
        guard let room else { return SpikeView.size.height + Space.xl }
        return max(0, (room.done == .spike ? SpikeView.size.height + SpikeFlight.corner.height : room.tall) - counter) + Space.xl
    }

    /// Your own tasks (made in Listy), as opposed to ones from somewhere else.
    static func isMine(_ g: DeadlineGroup) -> Bool { g.entries.allSatisfy { $0.source == .manual } }

    /// A bare rail: there's nothing, or this is why your tasks aren't on it.
    @ViewBuilder private func emptyRail(_ current: StationDef?, others: Bool) -> some View {
        let why = EmptyReason.now(engine: engine, store: store)
        if why == .clear {
            EmptyRail(text: others ? Self.fromElsewhere(current?.name) : emptyText(current))
        } else {
            WhyEmpty(why: why, symbol: "checkmark.seal", title: "")
                .modifier(RoomPlate())
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The rails with every ticket hanging from them. They extend with the window: a wider one fits more tickets
    /// on each rail, and the rest hang on another rail below. (`others`: there are tasks on the notes below them.)
    func railArea(_ shown: [DeadlineGroup], _ anytime: [DeadlineGroup], current: StationDef?, list: [StationDef],
                  now: Date, cal: Calendar, fmt: Fmt, bottom: CGFloat, others: Bool = false) -> some View {
        let hung = places.hung(shown + anytime)
        return Group {
            if hung.isEmpty {
                VStack(spacing: 0) {
                    RailBar()
                        .padding(.top, Space.l + (room?.above ?? 0))
                    emptyRail(current, others: others)
                }
            } else {
                GeometryReader { geo in
                    let fit = RailRows.fit(width: geo.size.width)
                    let rows = RailRows.hung(due: hung.filter { !$0.undated }, anytime: hung.filter(\.undated), per: fit.per)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: Space.xl) {
                            ForEach(rows) { row in
                                VStack(alignment: .leading, spacing: 0) {
                                    RailBar()
                                        .overlay(alignment: .leading) {
                                            if let label = row.label { RailPlate(text: label).padding(.leading, room?.plateStart ?? 52).offset(y: room?.plate ?? -7) }
                                        }
                                        .padding(.top, room?.above ?? 0)
                                    HStack(alignment: .top, spacing: fit.gap) {
                                        ForEach(Array(row.tickets.enumerated()), id: \.element.id) { i, g in
                                            if places.isFree(g.taskKey) {
                                                // (As tall as it was, so the rails below stay where they are too.)
                                                ticket(g, list: list, now: now, cal: cal, fmt: fmt).hidden().transition(.identity)
                                            } else {
                                                ticket(g, list: list, now: now, cal: cal, fmt: fmt)
                                                    .environment(\.tickLine, TickLine(key: g.taskKey, crossed: false, list: places))
                                                    .allowsHitTesting(!places.closing)
                                                    .modifier(PointedAt(aside: aside))
                                                    // (A ticket that goes from under the pointer doesn't say that you left it, and
                                                    // the spike would stay see-through.)
                                                    .onDisappear { aside.point(.ended) }
                                                    .modifier(AsOne())
                                                    .transition(PaperMove(key: g.taskKey, moves: moves, completions: completions,
                                                                          step: TicketView.width + fit.gap, room: room, calm: reduceMotion))
                                                    // (On its way to the spike it passes in front of the ones after it.)
                                                    .zIndex(Double(row.tickets.count - i))
                                            }
                                        }
                                    }
                                    .padding(.horizontal, Space.page)
                                    // (Their balls sit in the rail's groove.)
                                    .padding(.top, -14)
                                }
                                .modifier(HeightNoted(row: row.id))
                                // A done ticket flies to the spike in front of the rails below it.
                                .zIndex(Double(rows.count - row.order))
                            }
                        }
                        .padding(.top, Space.l)
                        .padding(.bottom, bottom)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        // (A room's wall is behind the whole window.)
        .background { if room == nil, !DemoSpeed.tries.contains("pass") { KitchenPass().padding(.top, Space.m) } }
        .padding(.top, Space.s)
    }

    /// Tasks as sticky notes: a wall (Sticky notes) or a strip under the rail (Rail + notes).
    @ViewBuilder func notesArea(_ groups: [DeadlineGroup], current: StationDef?, list: [StationDef], now: Date, cal: Calendar, horizontal: Bool) -> some View {
        if groups.isEmpty {
            WhyEmpty(why: EmptyReason.now(engine: engine, store: store), symbol: "note.text",
                     title: "No sticky notes", message: emptyText(current))
        } else if store.config.notesStyle == .list {
            ListWall(groups: groups, now: now, cal: cal, strip: horizontal,
                     onDone: { cross(off: $0, cal: cal) }, onOpen: { selection = $0 }, say: { show($0) })
        } else {
            StickyWall(
                groups: groups, stations: list, now: now, cal: cal,
                onDone: { cross(off: $0, cal: cal) },
                onOpen: { selection = $0 },
                onFire: { completions.toggleFire($0) },
                onHold: { g in
                    let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date())) ?? Date().addingTimeInterval(86_400)
                    completions.hold(g, until: tomorrow)
                    show(RailToast(kind: .held, key: g.taskKey, text: "Until tomorrow"))
                },
                onVoid: { g in
                    completions.void(g)
                    show(RailToast(kind: .voided, key: g.taskKey, text: g.title))
                },
                horizontal: horizontal
            )
        }
    }

    func filtered(_ list: [DeadlineGroup], _ current: StationDef?, _ stations: [StationDef]) -> [DeadlineGroup] {
        guard let st = current else { return list }
        return list.filter { Rail.station($0, stations).id == st.id }
    }

    func ticket(_ g: DeadlineGroup, list: [StationDef], now: Date, cal: Calendar, fmt: Fmt) -> some View {
        TicketView(
            group: g, station: Rail.station(g, list), fired: completions.fired[g.taskKey],
            steps: completions.steps(g), cookedMinutes: completions.cookedMinutes(g.taskKey),
            headsUpDays: Stations.isExam(g, in: list) ? store.config.examHeadsUpDays : 0,
            now: now, cal: cal, fmt: fmt,
            onFire: { completions.toggleFire(g) },
            onCook: { onCook(g) },
            onServe: { serve(g, cal: cal) },
            onOpen: { selection = g },
            onToggleStep: { completions.toggleStep(g, $0) },
            onHold: { date in
                completions.hold(g, until: date)
                show(RailToast(kind: .held, key: g.taskKey, text: "Until " + fmt.string(date, "EEE MMM d").unbroken))
            },
            onVoid: {
                completions.void(g)
                show(RailToast(kind: .voided, key: g.taskKey, text: g.title))
            },
            note: completions.note(g),
            onNote: { completions.setNote(g, $0) },
            onBoard: store.config.hasBoard ? engine.manualTask(for: g).map { $0.board != nil } : nil,
            onPin: { pin in
                guard let t = engine.manualTask(for: g) else { return }
                let taken = engine.manualTasks.compactMap(\.board)
                engine.setBoardSpot(t.id, pin ? BoardLayout.free(among: taken, seed: engine.manualTasks.count + taken.count) : nil)
                Sounds.play(pin ? .stick : .peel)
            },
            onRewrite: Rail.rewrite(g, engine: engine)
        )
    }

    /// What a bare rail says while your own tasks are on the notes under it. (With one station picked, only that one is empty.)
    static func fromElsewhere(_ station: String?) -> String {
        (station.map { "No \($0.lowercased()) tickets from your calendars." } ?? "Nothing from your calendars.") + " The rest is on your notes."
    }

    func emptyText(_ current: StationDef?) -> String {
        if let st = current { return "No \(st.name.lowercased()) tickets." }
        return "Kitchen's clean. Nothing cooking."
    }

    /// Done: a ticket goes on the spike.
    func serve(_ g: DeadlineGroup, cal: Calendar) {
        // (With the title it has now: you may have just changed it.)
        let g = TaskFind.latest(g, in: engine.groups + engine.anytime)
        guard !completions.isDone(g) else { return }
        moves.back = nil
        aside.point(.ended)
        places.leaveFree(g, among: places.hung(kitchen.open + kitchen.anytime))
        completions.toggle(g, cal: cal)
        show(RailToast(kind: .served, key: g.taskKey, text: g.title))
    }

    /// Done: everything you've ticked on the notes or the list, together. (Notes have burned, so there's nothing for the spike.)
    func cross(off ticked: [DeadlineGroup], cal: Calendar) {
        let all = TaskFind.still(ticked, engine: engine, completions: completions)
        guard let first = all.first else { return }
        moves.back = nil
        for g in all { completions.toggle(g, cal: cal, spike: false) }
        show(RailToast(kind: .served, key: first.taskKey, text: UndoSlip.done(all), more: all.dropFirst().map(\.taskKey)))
    }

    func show(_ t: RailToast) {
        toast = t
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if toast?.id == t.id { toast = nil }
        }
    }

    func undo(_ t: RailToast) {
        switch t.kind {
        case .served:
            moves.back = t.key
            for key in [t.key] + t.more { completions.undo(key) }
            // (Only this once. If it leaves the rail later and returns, it doesn't come from the spike.)
            runAfter(1) { if moves.back == t.key { moves.back = nil } }
        case .held, .voided: completions.release(t.key)
        case .added: engine.deleteManual(id: ManualTask.seriesID(of: t.key))
        }
        toast = nil
    }

}

extension Notification.Name {
    /// Posted after the New task form or Siri adds a task, so the rail can say so.
    static let listyTaskAdded = Notification.Name("listyTaskAdded")
}

// MARK: - Pieces

/// As wide as what's in it, and never wider than there's room for.
struct NoWider: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let own = subviews.first?.sizeThatFits(ProposedViewSize(width: nil, height: proposal.height)) else { return .zero }
        return CGSize(width: min(own.width, proposal.width ?? own.width), height: own.height)
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: b.origin, proposal: ProposedViewSize(b.size))
    }
}

struct StationBar: View {
    let list: [StationDef]
    let open: [DeadlineGroup]
    let current: StationDef?
    var room: Room?
    let pick: (StationDef?) -> Void

    var body: some View {
        if let room {
            // One piece of glass for all of them, no longer than they are. (When there's no room for it, they scroll inside.)
            NoWider { ScrollView(.horizontal, showsIndicators: false) { chips.padding(3) } }
                .clipShape(Capsule())
                .bar(room, Capsule(), else: AnyShapeStyle(Color.clear))
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ScrollView(.horizontal, showsIndicators: false) { chips.padding(.vertical, Space.xxs) }
        }
    }

    private var chips: some View {
        let each = Self.counts(open, list)
        return HStack(spacing: room == nil ? Space.s : 0) {
            chip(label: "All", count: open.count, on: current == nil, dot: nil) { pick(nil) }
            // Only stations with something on the rail.
            ForEach(list) { st in
                let n = each[st.id] ?? 0
                let on = current?.id == st.id
                if n > 0 || on { chip(label: st.name, count: n, on: on, dot: st.ink) { pick(st) } }
            }
        }
    }

    /// How many tickets there are for each station.
    static func counts(_ open: [DeadlineGroup], _ list: [StationDef]) -> [String: Int] {
        var n: [String: Int] = [:]
        for g in open { n[Rail.station(g, list).id, default: 0] += 1 }
        return n
    }

    func chip(label: String, count: Int, on: Bool, dot: Color?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let dot, room == nil { Circle().fill(on ? Theme.onAccent : dot).frame(width: 6, height: 6) }
                Text(label)
                Text("\(count)").monospacedDigit().opacity(room == nil ? 0.55 : 0.72)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, Space.m)
            .frame(height: 28)
            .foregroundStyle(on ? Theme.onAccent : Color.primary)
            .background(on ? Theme.accent : (room == nil ? Theme.fill : Color.clear), in: Capsule())
            .modifier(OwnPlate(on: room == nil))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label), \(count)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// In a room the tickets on the rails fade out where your notes begin. (In the Kitchen their board ends there.)
private struct SoftEnd: ViewModifier {
    static let height: CGFloat = Space.xl
    let room: Room?
    let notes: Bool

    func body(content: Content) -> some View {
        if room == nil {
            content
        } else {
            content.mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, notes ? .clear : .black], startPoint: .top, endPoint: .bottom).frame(height: Self.height)
                }
            }
        }
    }
}

/// A chip's own plate over a background of yours. (On a room's glass it doesn't need one.)
private struct OwnPlate: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on { content.plated(Capsule()) } else { content }
    }
}

/// A small button printed on the ticket (FIRE, TIMER).
struct PrintedButtonStyle: ButtonStyle {
    var tint: Color = Ink.print

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.receipt(10.5, weight: .bold))
            .foregroundStyle(tint)
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 6)
            .frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(tint.opacity(configuration.isPressed ? 0.7 : 0.32), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

/// A small icon printed on the ticket (the flame, the timer).
struct PrintedIconStyle: ButtonStyle {
    var tint: Color = Ink.print

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint.opacity(0.85))
            .frame(width: 28, height: 26)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(tint.opacity(configuration.isPressed ? 0.16 : 0.055)))
            .contentShape(Rectangle())
    }
}

/// The line on a ticket you're working on: since when, or the focus timer counting down right there.
private struct OnTheStove: View {
    let key: String
    /// "3:20 PM", once you've started on it.
    let since: String?
    let stop: () -> Void
    @EnvironmentObject var cook: CookTimer
    @Environment(\.railLook) private var look

    var body: some View {
        if cook.ticketKey == key, cook.started {
            HStack(spacing: Space.xs) {
                if cook.running { FlickerFlame(style: look.ticket, size: 13) } else { Image(systemName: "pause.fill") }
                TimeLeft(seconds: cook.seconds).contentTransition(DemoSpeed.tries.contains("still") ? .identity : .numericText(countsDown: true))
                Spacer(minLength: 0)
                small(cook.running ? "pause.fill" : "play.fill", cook.running ? "Pause" : "Go on") { cook.running ? cook.pause() : cook.start() }
                small("stop.fill", "Stop the timer") { cook.stop() }
            }
            .font(look.ticket.font(13, weight: .bold))
            .foregroundStyle(look.ticket.soon)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Focus timer")
        } else if let since {
            HStack(spacing: Space.xs) {
                FlickerFlame(style: look.ticket, size: look.room == nil ? 10 : 11)
                Text(look.room == nil ? since.uppercased() : "Since " + since).help("Cooking since \(since)")
                Spacer(minLength: 0)
                small("xmark", "Stop cooking", action: stop)
            }
            .font(look.ticket.font(look.room == nil ? 10 : 11, weight: .bold))
            .foregroundStyle(look.ticket.soon)
        }
    }

    private func small(_ symbol: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold))
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .instantName(name)
        // (Easy to hit, without making the line taller.)
        .padding(.vertical, -6)
    }
}

/// One rail's worth of tickets on the Tasks page.
struct RailRow: Identifiable {
    let id: String
    /// 0 for the top rail.
    let order: Int
    /// What's stamped on the rail's plate, if it has one.
    let label: String?
    let tickets: [DeadlineGroup]
}

/// How many tickets hang on each rail of the Tasks page, and which. No views here, so it can be tested.
enum RailRows {
    static let gap: CGFloat = Space.l
    /// Room at the right for the spike, kept free whenever that doesn't cost a ticket on each rail.
    static let spike: CGFloat = 158

    /// How many tickets hang on each rail at this width, and the space between them: what's left over is shared out,
    /// up to a point, so a rail looks evenly hung.
    static func fit(width: CGFloat) -> (per: Int, gap: CGFloat) {
        let all = width - Space.page * 2
        let per = max(1, Int(((all + gap) / (TicketView.width + gap)).rounded(.down)))
        guard per > 1 else { return (1, gap) }
        let tickets = CGFloat(per) * TicketView.width
        let beside = all - spike
        let room = beside >= tickets + CGFloat(per - 1) * gap ? beside : all
        return (per, min(max(gap, (room - tickets) / CGFloat(per - 1)), 110))
    }

    /// Tasks with a date first, soonest first; the ones without start a rail of their own.
    static func hung(due: [DeadlineGroup], anytime: [DeadlineGroup], per: Int) -> [RailRow] {
        let size = max(1, per)
        var rows: [RailRow] = []
        func hang(_ list: [DeadlineGroup], as name: String, label: String?) {
            for first in stride(from: 0, to: list.count, by: size) {
                let tickets = Array(list[first..<min(first + size, list.count)])
                rows.append(RailRow(id: "\(name)-\(first / size)", order: rows.count, label: first == 0 ? label : nil, tickets: tickets))
            }
        }
        hang(due, as: "due", label: nil)
        hang(anytime, as: "anytime", label: "No due date")
        return rows
    }
}

/// A paper rectangle with a torn zigzag bottom edge.
struct TicketShape: Shape {
    var tooth: CGFloat = 6

    func path(in r: CGRect) -> Path {
        var p = Path()
        let bottom = r.maxY - tooth
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: bottom))
        let n = max(1, Int((r.width / (tooth * 2)).rounded()))
        let w = r.width / CGFloat(n)
        var x = r.maxX
        for _ in 0..<n {
            p.addLine(to: CGPoint(x: x - w / 2, y: r.maxY))
            p.addLine(to: CGPoint(x: x - w, y: bottom))
            x -= w
        }
        p.closeSubpath()
        return p
    }
}

/// The top line of a ticket: its number and station, and how long there's left. (In a room, just the last two, in plain
/// letters.)
struct TicketHead: View {
    let number: String
    let station: StationDef
    var pinned = false
    let countdown: String
    let ink: Color
    let style: TicketStyle
    /// On the front ticket on Today.
    var big = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: big ? 6 : 5) {
            if style.room == nil {
                Text(number)
                    .font(.receipt(big ? 11 : 10, weight: .semibold))
                    .foregroundStyle(Ink.print.opacity(big ? 0.68 : 0.5))
                Text(station.name.uppercased())
                    .font(.receipt(big ? 11 : 10, weight: .bold))
                    .padding(.horizontal, 3)
                    .background(HighlighterShape().fill(station.marker))
                    .lineLimit(1)
            } else {
                Text(station.name).font(style.font(big ? 13 : 11.5)).lineLimit(1)
            }
            Spacer(minLength: Space.xs)
            if pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .opacity(0.45)
                    .instantName("On your sticky board on Today", steady: false)
            }
            Text(style.room == nil ? countdown.uppercased() : countdown)
                .font(style.font(big ? 13 : (style.room == nil ? 10.5 : 11.5), weight: .bold))
                .foregroundStyle(ink)
                .lineLimit(1)
                .fixedSize(horizontal: big, vertical: false)
        }
    }
}

/// One task as a paper ticket on the rail: what it is, when it's due, and three actions.
struct TicketView: View {
    nonisolated static let width: CGFloat = 236
    let group: DeadlineGroup
    let station: StationDef
    let fired: Date?
    let steps: [TicketStep]
    let cookedMinutes: Int
    /// Days before an exam to start reviewing; 0 when this isn't an exam or the heads-up is off.
    let headsUpDays: Int
    let now: Date
    let cal: Calendar
    let fmt: Fmt
    let onFire: () -> Void
    let onCook: () -> Void
    let onServe: () -> Void
    let onOpen: () -> Void
    let onToggleStep: (String) -> Void
    let onHold: (Date) -> Void
    let onVoid: () -> Void
    /// Your own note on this ticket.
    let note: String?
    let onNote: (String?) -> Void
    /// For your own tasks: whether it's on the sticky board on Today (nil for tasks from your school).
    var onBoard: Bool? = nil
    var onPin: (Bool) -> Void = { _ in }
    /// For your own tasks: saves a new title and note. Nil for tasks from school (their title stays as it came).
    var onRewrite: ((String, String?) -> Void)? = nil
    /// When you start writing on the ticket (on the desktop, the rail takes the keyboard).
    var onStartWriting: () -> Void = {}
    /// Demo screenshots: this ticket opens for writing when the demo says so.
    var writeOnSignal: Bool = false
    /// Off the rail (on its way to the spike): what held it stays behind.
    var hung: Bool = true
    /// Writing on the ticket: click it, type, and Save (or click away).
    @State private var writing = false
    @State private var draft = ""
    @Environment(\.railLook) private var look

    var body: some View {
        let undated = group.undated
        let due = group.due(cal: cal)
        let late = !undated && due < now
        let seed = PaperTone.seed(group.taskKey)
        let countdown: String = undated ? "Anytime" : Countdown.text(to: due, now: now)
        let stamp: String? = PaperDue.stamp(due: due, undated: undated, now: now)
        let style = look.ticket

        VStack(spacing: 0) {
            // The ball, hook or button that holds the ticket on the rail.
            TicketClip(station: station.id)
                .opacity(hung ? 1 : 0)
                .zIndex(1)

            VStack(alignment: .leading, spacing: 8) {
                TicketHead(number: Rail.number(seed), station: station, pinned: onBoard == true, countdown: countdown,
                           ink: style.countdown(due: due, undated: undated, now: now), style: style)
                TicketRule()

                if writing {
                    if onRewrite == nil {
                        // A task from school keeps its title; you're writing your note under it.
                        Text(group.title)
                            .font(style.font(13, weight: .semibold))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    NoteTextEditor(text: $draft, ink: style.print, bottom: 2,
                                   hint: onRewrite != nil ? "First line is the title" : "Your note on this task",
                                   font: style.font(12.5), onSave: finishWriting)
                        .frame(height: 138)
                        .background(style.print.opacity(0.03), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(style.print.opacity(0.18), lineWidth: 1))
                } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(group.title)
                        .font(style.font(14, weight: .semibold))
                        .multilineTextAlignment(.leading)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(metaLine(group.course, undated ? group.lead.source.label : dueText, group.repeatRule.map { "↻ " + $0.label }))
                        .font(style.font(10.5))
                        .opacity(style.faint(0.62))
                        .lineLimit(2)
                }
                // (Only on its words: the symbols on the ticket have names of their own.)
                .help(onRewrite != nil ? "Click to edit" : "Click to write a note")

                Group {
                if detailLine != nil || sourceNote != nil {
                    VStack(alignment: .leading, spacing: 3) {
                        if let d = detailLine {
                            Text(d).font(style.font(10.5, weight: .medium)).opacity(style.faint(0.78)).lineLimit(2)
                        }
                        if let n = sourceNote {
                            Text(n).font(style.font(10.5)).opacity(style.faint(0.7)).lineLimit(4)
                        }
                    }
                }
                if let n = note, !n.isEmpty {
                    // Your own note, in blue pen.
                    Text(n)
                        .font(.hand(13.5))
                        .foregroundStyle(style.hand)
                        .multilineTextAlignment(.leading)
                        .lineLimit(5)
                        .rotationEffect(.degrees(-1), anchor: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !late, let review = reviewLine(due: due) {
                    Label(review, systemImage: "book")
                        .font(style.font(10.5, weight: .medium))
                        .foregroundStyle(style.hand)
                }
                }
                }

                if !steps.isEmpty { stepList }

                OnTheStove(key: group.taskKey, since: fired.map { fmt.time($0) }, stop: onFire)

                if let stamp {
                    // Stamped by hand in the space above the tear-off line, never over the printing.
                    HStack {
                        Spacer(minLength: 0)
                        RubberStamp(text: stamp, color: style.pen, angle: stamp == "LATE" ? -8 : 6)
                            .padding(.trailing, 8)
                    }
                    .padding(.vertical, -2)
                }

                TicketRule()

                HStack(spacing: Space.s) {
                    HandCheckButton(ink: style.print, tickInk: style.pen, size: 21, help: "Done", action: {
                        // Anything being written on it is kept first.
                        finishWriting()
                        onServe()
                    })
                    .padding(.leading, -6)
                    Spacer(minLength: 0)
                    if fired == nil {
                        Button(action: onFire) { Image(systemName: "frying.pan") }
                            .buttonStyle(PrintedIconStyle(tint: style.print))
                            .instantName("Start cooking", steady: false)
                    } else {
                        Button(action: onCook) { Image(systemName: "timer") }
                            .buttonStyle(PrintedIconStyle(tint: style.soon))
                            .instantName("Focus timer", steady: false)
                    }
                    Menu {
                        Button { startWriting() } label: { Label(onRewrite != nil ? "Edit" : "Write on it", systemImage: "pencil") }
                        Menu {
                            ForEach(Rail.holdOptions(for: group, cal: cal, now: now), id: \.self) { o in
                                Button(o.label + " · " + fmt.string(o.date, "EEE MMM d")) { onHold(o.date) }
                            }
                        } label: { Label("Hold until", systemImage: "pause") }
                        if let pinned = onBoard {
                            Button { onPin(!pinned) } label: {
                                Label(pinned ? "Take off the board" : "Pin to Today's board", systemImage: pinned ? "pin.slash" : "pin")
                            }
                        }
                        Button(action: onOpen) { Label("Details", systemImage: "info.circle") }
                        Divider()
                        Button(action: onVoid) { Label("Not for me", systemImage: "eye.slash") }
                    } label: {
                        Text("···")
                            .font(.receipt(13, weight: .bold))
                            .frame(width: 28, height: 24)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .instantName("More", steady: false)
                }
            }
            .padding(EdgeInsets(top: 15, leading: 14, bottom: 17, trailing: 14))
            .frame(width: Self.width, alignment: .leading)
            .foregroundStyle(style.print)
            .background(TicketPaper(seed: seed, wide: Self.width))
            .contentShape(Rectangle())
            // One click on the ticket (anywhere but its buttons) to write on it.
            .gesture(TapGesture().onEnded { startWriting() }, including: writing ? .subviews : .all)
            .onReceive(NotificationCenter.default.publisher(for: .listyStopWriting)) { _ in finishWriting() }
            // (You went to another page, or a sync moved it: what you wrote is kept all the same.)
            .onDisappear(perform: finishWriting)
            .onReceive(NotificationCenter.default.publisher(for: .listyDemoWrite)) { _ in if writeOnSignal { startWriting() } }
            .padding(.top, -6)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(spokenLabel(late: late))
    }

    /// Starts writing on the ticket: your own task's title and note, or your note on a task from school.
    func startWriting() {
        guard !writing else { return }
        if onRewrite != nil {
            // One note per task of your own: a blue-pen note from before joins the task's note.
            let notes = [sourceNote, note].compactMap { $0 }.filter { !$0.isEmpty }
            draft = BoardText.join(title: group.title, note: notes.isEmpty ? nil : notes.joined(separator: "\n"))
        } else {
            draft = note ?? ""
        }
        withAnimation(.easeOut(duration: 0.15)) { writing = true }
        onStartWriting()
        Demo.log("ticket writing")
    }

    /// Keeps what you wrote. An emptied title keeps the old one.
    func finishWriting() {
        guard writing else { return }
        withAnimation(.easeOut(duration: 0.15)) { writing = false }
        if let onRewrite {
            let words = BoardText.words(draft)
            guard !words.title.isEmpty else { return }
            let hadBlueNote = note?.isEmpty == false
            if words.title != group.title || (words.note ?? "") != (sourceNote ?? "") || hadBlueNote {
                onRewrite(words.title, words.note)
                if hadBlueNote { onNote(nil) }
            }
        } else {
            let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            if text != (note ?? "") { onNote(text.isEmpty ? nil : text) }
        }
    }

    /// Which calendar it's in, when that adds something.
    var detailLine: String? {
        guard let d = group.entries.compactMap({ $0.detail }).map(Rail.plain).first(where: { !$0.isEmpty && $0 != SourceKind.manual.label }) else { return nil }
        if let c = group.course, d.caseInsensitiveCompare(c) == .orderedSame { return nil }
        return d
    }

    /// The description the calendar gave (a quiz's instructions).
    var sourceNote: String? {
        // (Your own words are shown as you wrote them, with their "<" and their empty lines.)
        if DeskPick.isMine(group) { return group.entries.compactMap { $0.note?.trimmed }.first { !$0.isEmpty } }
        return group.entries.compactMap { $0.note }.map(Rail.plain).first { !$0.isEmpty }
    }

    func spokenLabel(late: Bool) -> String {
        if group.undated { return group.title + ", no due date" }
        let state: String = late ? "missed" : "due"
        return group.title + ", " + state + " " + dueText
    }

    var stepList: some View {
        let style = look.ticket
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(steps.prefix(6)) { st in
                Button { onToggleStep(st.id) } label: {
                    HStack(alignment: .center, spacing: 6) {
                        ZStack {
                            HandBox().stroke(style.print.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                            if st.done {
                                HandTick().stroke(style.pen, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                            }
                        }
                        .frame(width: 11, height: 11)
                        Text(st.text)
                            .font(style.font(11))
                            .strikethrough(st.done)
                            .opacity(st.done ? 0.5 : 0.9)
                            .multilineTextAlignment(.leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(st.done ? .isSelected : [])
            }
            if steps.count > 6 {
                Text("+\(steps.count - 6) more").font(style.font(10)).opacity(style.faint(0.6))
            }
        }
    }

    var dueText: String {
        fmt.string(group.start, group.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a")
    }

    /// "Review from Tue Dec 15", or "Review now" once that day comes.
    func reviewLine(due: Date) -> String? {
        guard !group.undated, headsUpDays > 0,
              let from = cal.date(byAdding: .day, value: -headsUpDays, to: cal.startOfDay(for: group.start)) else { return nil }
        if now >= from { return "Review now" }
        return "Review from " + fmt.string(from, "EEE MMM d")
    }
}

struct Line: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        return p
    }
}

struct EmptyRail: View {
    let text: String
    var body: some View {
        EmptyState(symbol: "checkmark.seal", title: "Rail’s clear", message: text)
            .modifier(RoomPlate())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 80)
    }
}

/// The counter at the top of the Tasks page: how many are done, held and missed. Only what there is any of.
struct CounterBar: View {
    let served: Int
    let held: Int
    let missed: Int
    var room: Room?
    let openServed: () -> Void
    let openHeld: () -> Void
    let openMissed: () -> Void

    var body: some View {
        if served + held + missed > 0 {
            if let room {
                counters.frame(height: 34).bar(room, Capsule(), else: AnyShapeStyle(Color.clear)).fixedSize()
            } else {
                counters
                    .frame(height: 28)
                    .background(Theme.fill, in: Capsule())
                    .plated(Capsule())
                    .fixedSize()
            }
        }
    }

    private var counters: some View {
        HStack(spacing: 0) {
            counter("done", served, "checkmark.circle.fill", room == nil ? Theme.accent : Theme.ink, mark: room == nil ? .white : .adaptive(0xFFFFFF, 0x1A1A1A), action: openServed)
            counter("held", held, "pause.circle.fill", Theme.gold, action: openHeld)
            counter("missed", missed, "exclamationmark.circle.fill", Theme.late, action: openMissed)
        }
        .padding(.horizontal, Space.xs)
    }

    @ViewBuilder
    func counter(_ label: String, _ n: Int, _ symbol: String, _ color: Color, mark: Color = .adaptive(0xFFFFFF, 0x1A1A1A),
                 action: @escaping () -> Void) -> some View {
        if n > 0 {
            Button(action: action) {
                HStack(spacing: 5) {
                    // (Its mark has a color of its own: cut out, it can't be seen over a dark background.)
                    Image(systemName: symbol).font(.system(size: 13)).symbolRenderingMode(.palette).foregroundStyle(mark, color)
                    Text("\(n)").font(.system(size: 12, weight: .semibold).monospacedDigit())
                }
                .padding(.horizontal, Space.s)
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .instantName("\(n) \(label): see them")
        }
    }
}

/// Source statuses moved off the main screen. The icon turns red when a source has a problem.
struct SyncStatusButton: View {
    @EnvironmentObject var engine: SyncEngine
    @State private var showing = false

    /// One button: refreshes when all is well; when a source has a problem, shows what's wrong (with Refresh there).
    var body: some View {
        let hasError = engine.status.values.contains { $0.isError }
        Button {
            if hasError { showing.toggle() } else { Task { await engine.refresh() } }
        } label: {
            if hasError {
                Label("Needs attention", systemImage: "exclamationmark.arrow.circlepath")
                    .foregroundStyle(Theme.late)
            } else {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .instantName(hasError ? "A source needs attention" : "Refresh · " + engine.subtitle, keys: hasError ? nil : "⌘R")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            VStack(spacing: 0) {
                List {
                    SourceStatusSection()
                }
                Divider()
                HStack {
                    Spacer()
                    IconButton(symbol: "arrow.clockwise", name: "Try again", prominent: true) {
                        showing = false
                        Task { await engine.refresh() }
                    }
                }
                .padding(Space.m)
            }
            .frame(width: 360, height: 300)
            .environmentObject(engine)
        }
    }
}

/// A small flame that flickers while a ticket is cooking. macOS moves it by itself, so Listy sleeps on: moved by SwiftUI,
/// it would keep your Mac working out picture after picture for as long as you're busy with the task.
struct FlickerFlame: View {
    let style: TicketStyle
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        // (The symbol keeps the flame's place in its line, and it's what you see when nothing is to move.)
        Image(systemName: "flame.fill")
            .opacity(still ? 1 : 0)
            .overlay { if !still { Flicker(look: FlameView.Look(style, size)) } }
            .accessibilityHidden(true)
    }

    private struct Flicker: NSViewRepresentable {
        let look: FlameView.Look

        func makeNSView(context: Context) -> FlameView { FlameView() }
        func updateNSView(_ view: FlameView, context: Context) { view.look = look }
    }
}

/// The flame itself: one small picture, and a motion that macOS repeats. It rests while its window is covered, and the mouse
/// goes straight through it.
final class FlameView: NSView {
    struct Look: Equatable {
        let color: NSColor
        let size: CGFloat
        let weight: NSFont.Weight

        /// As big and as bold as the words next to it.
        init(_ style: TicketStyle, _ size: CGFloat) {
            color = NSColor(style.soon)
            self.size = size * (style.room?.letters.grow ?? 1)
            weight = style.room == nil ? .bold : .semibold
        }
    }

    var look: Look? { didSet { if look != oldValue { draw() } } }
    let flame = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // (It grows and shrinks from its foot.)
        flame.anchorPoint = CGPoint(x: 0.5, y: 0)
        layer?.addSublayer(flame)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func draw() {
        guard let look else { return }
        let kind = NSImage.SymbolConfiguration(pointSize: look.size, weight: look.weight).applying(NSImage.SymbolConfiguration(paletteColors: [look.color]))
        guard let picture = NSImage(systemSymbolName: "flame.fill", accessibilityDescription: nil)?.withSymbolConfiguration(kind) else { return }
        let scale = window?.backingScaleFactor ?? 2
        atOnce {
            flame.contentsScale = scale
            flame.contents = picture.layerContents(forContentsScale: scale)
            flame.bounds = CGRect(origin: .zero, size: picture.size)
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        atOnce { flame.position = CGPoint(x: bounds.midX, y: bounds.midY - flame.bounds.height / 2) }
        flicker()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        draw()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let changed = NSWindow.didChangeOcclusionStateNotification
        NotificationCenter.default.removeObserver(self, name: changed, object: nil)
        if let window { NotificationCenter.default.addObserver(self, selector: #selector(flicker), name: changed, object: window) }
        draw()
        flame.removeAllAnimations()
        flicker()
    }

    /// Starts it, unless it's going already. Covered, it stops.
    @objc private func flicker() {
        guard window?.occlusionState.contains(.visible) == true else { return flame.removeAllAnimations() }
        guard flame.animation(forKey: "flicker") == nil else { return }
        let parts: [CABasicAnimation] = [("transform.scale.x", 1.04, 0.94), ("transform.scale.y", 0.9, 1.14), ("opacity", 0.82, 1)].map { what, low, high in
            let a = CABasicAnimation(keyPath: what)
            a.fromValue = low
            a.toValue = high
            a.duration = 0.32
            return a
        }
        let all = CAAnimationGroup()
        all.animations = parts
        all.duration = 0.32
        all.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        all.autoreverses = true
        all.repeatCount = .infinity
        // (Something this small doesn't need all the pictures a fast screen can show.)
        all.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        flame.add(all, forKey: "flicker")
    }

    private func atOnce(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
