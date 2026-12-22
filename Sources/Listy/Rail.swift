import SwiftUI

// MARK: - Which tasks hang on the rail

enum Rail {
    /// "2D 5H", "4D", "3H": how far away (or how late) a time is.
    static func span(hours: Double) -> String {
        let h: Double = abs(hours)
        let d: Int = Int(h / 24)
        let rem: Int = Int(h.truncatingRemainder(dividingBy: 24).rounded())
        if d == 0 { return "\(max(1, Int(h.rounded())))H" }
        if d < 3 && rem > 0 { return "\(d)D \(rem)H" }
        return "\(d)D"
    }

    /// Red when late, amber within a day, green otherwise.
    static func ageColor(late: Bool, hours: Double) -> Color {
        if late { return Theme.red }
        if hours <= 24 { return Color(hex: 0xC77700) }
        return Color(hex: 0x2E7D4F)
    }

    /// Missed tickets stay on the rail for three weeks, then only show in the Missed list.
    static let lookBack: TimeInterval = 21 * 86_400

    /// Open tickets: unfinished tasks due within `daysAhead`, plus recently missed ones, minus anything held or voided.
    /// A repeating task shows only its next open date. Missed come first, then soonest due.
    @MainActor
    static func tickets(groups: [DeadlineGroup], completions: CompletionStore, config: Config, cal: Calendar, now: Date = Date()) -> [DeadlineGroup] {
        let horizon = cal.date(byAdding: .day, value: config.daysAhead, to: cal.startOfDay(for: now)) ?? now
        let open = groups
            .filter { g in
                guard g.isTask, !completions.isDone(g), !completions.isParked(g, now: now) else { return false }
                let due = g.due(cal: cal)
                return due > now.addingTimeInterval(-lookBack) && due < horizon
            }
            .sorted { $0.due(cal: cal) < $1.due(cal: cal) }
        var seenSeries = Set<String>()
        let firstOfEach = open.filter { g in
            guard let s = g.series else { return true }
            return seenSeries.insert(s).inserted
        }
        return firstOfEach.sorted { a, b in
            let da = a.due(cal: cal), db = b.due(cal: cal)
            if (da < now) != (db < now) { return da < now }
            return da < db
        }
    }

    /// Every unfinished task whose due time has passed, leaving out held and voided ones.
    @MainActor
    static func missed(groups: [DeadlineGroup], completions: CompletionStore, cal: Calendar, now: Date = Date()) -> [DeadlineGroup] {
        groups.filter { $0.isTask && !completions.isDone($0) && !completions.isParked($0, now: now) && $0.due(cal: cal) < now }
            .sorted { $0.due(cal: cal) > $1.due(cal: cal) }
    }

    /// Which of your stations (Settings → Stations) a task goes to.
    static func station(_ g: DeadlineGroup, _ list: [StationDef]) -> StationDef { Stations.station(for: g, in: list) }

    /// Plain text from a description that may hold HTML.
    static func plain(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "</p>", with: "\n", options: .caseInsensitive)
        t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (a, b) in [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        t = t.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\n\\s*\\n+", with: "\n", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A stable small number per task, like an order number.
    static func number(_ g: DeadlineGroup) -> String {
        var h: UInt32 = 7
        for u in g.taskKey.unicodeScalars { h = h &* 31 &+ u.value }
        return String(format: "#%03d", Int(h % 1000))
    }

    static func tilt(_ g: DeadlineGroup) -> Double {
        let t: [Double] = [-1.2, 0.8, -0.4, 1.2, -0.8, 0.5]
        let n = Int(number(g).dropFirst()) ?? 0
        return t[n % t.count]
    }

    static func cond(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight).width(.condensed)
    }

    /// For your own task: saves the title and note you wrote on its ticket. Nil for tasks from school.
    @MainActor
    static func rewrite(_ g: DeadlineGroup, engine: SyncEngine) -> ((String, String?) -> Void)? {
        guard engine.manualTask(for: g) != nil else { return nil }
        return { title, note in
            guard var t = engine.manualTask(for: g) else { return }
            t.title = title
            t.note = note
            engine.saveManual(t)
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

    var label: String {
        switch kind {
        case .served: return "Done"
        case .held: return "On hold"
        case .voided: return "Removed"
        case .added: return "Added"
        }
    }

    var color: Color {
        switch kind {
        case .served: return Color(hex: 0x7BE0A8)
        case .held: return Color(hex: 0xF2C14E)
        case .voided: return Color(hex: 0xFF8A80)
        case .added: return Color(hex: 0x9AD4FF)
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

    var body: some View {
        let cal = store.calendar
        let fmt = Fmt(tz: store.timeZone)
        let now = Date()
        let list = Stations.list(store.config)
        let current = list.first { $0.id == station }
        let shown = filtered(kitchen.open, current, list)
        let anytime = filtered(kitchen.anytime, current, list)

        let view = store.config.tasksView
        VStack(alignment: .leading, spacing: 0) {
            StationBar(list: list, open: kitchen.open + kitchen.anytime, current: current) { station = $0?.id ?? "All" }
                .padding(.horizontal, Space.page)
                .padding(.top, Space.xl)
            switch view {
            case .rail:
                // (Room at the bottom to scroll the last rail clear of the spike.)
                railArea(shown, anytime, current: current, list: list, now: now, cal: cal, fmt: fmt, bottom: SpikeView.size.height + Space.l)
            case .notes:
                notesArea(shown + anytime, list: list, now: now, cal: cal, horizontal: false)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, Space.m)
            case .both:
                let school = shown.filter { !Self.isMine($0) }
                let schoolAnytime = anytime.filter { !Self.isMine($0) }
                let mine = (shown + anytime).filter(Self.isMine)
                VStack(alignment: .leading, spacing: 0) {
                    railArea(school, schoolAnytime, current: current, list: list, now: now, cal: cal, fmt: fmt, bottom: Space.l)
                    if !mine.isEmpty {
                        notesArea(mine, list: list, now: now, cal: cal, horizontal: true)
                            .frame(height: 214)
                    }
                }
                .padding(.bottom, 64)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: Space.s) {
                if let t = toast {
                    ToastView(label: t.label, color: t.color, text: t.text) { undo(t) }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                CounterBar(
                    served: completions.servedCount(engine.groups + engine.anytime),
                    held: kitchen.heldCount,
                    missed: kitchen.missed.count,
                    openServed: { taskList = .completed },
                    openHeld: { taskList = .held },
                    openMissed: { taskList = .missing }
                )
            }
            .padding(.leading, Space.page)
            .padding(.trailing, Space.page + SpikeView.size.width * 0.75)
            .padding(.bottom, Space.l)
        }
        .onReceive(NotificationCenter.default.publisher(for: .listyDemoServe)) { _ in
            // Demo screenshots only: the same Done as the button on a ticket.
            if engine.demo, let g = kitchen.open.first(where: { !completions.isDone($0) && $0.isTask }) {
                serve(g, cal: store.calendar)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // The order spike on the counter: done tickets go here, and at seven the lighter burns them.
            SpikeView(slips: completions.spike, stripe: { slipColors($0, list).ink }, onBurned: { completions.burnSpike() })
                .padding(.trailing, 30)
                .padding(.bottom, Space.xs)
        }
        .animation(.easeOut(duration: 0.2), value: toast)
        .animation(.easeInOut(duration: 0.42), value: shown.map(\.id))
        .animation(.easeInOut(duration: 0.25), value: view)
        .onReceive(NotificationCenter.default.publisher(for: .animoTaskAdded)) { note in
            if let title = note.userInfo?["title"] as? String, let key = note.userInfo?["id"] as? String {
                show(RailToast(kind: .added, key: key, text: title))
            }
        }
        // Asked once, on top of everything else on the page.
        .overlay {
            if askHowItLooks {
                ZStack {
                    Color.black.opacity(0.16)
                    TasksViewChooser()
                }
                .transition(.opacity)
            }
        }
    }

    /// Your own tasks (made in Listy), as opposed to ones from school accounts.
    static func isMine(_ g: DeadlineGroup) -> Bool { g.entries.allSatisfy { $0.source == .manual } }

    /// The steel rails with every ticket hanging from them. They extend with the window: a wider one fits more tickets
    /// on each rail, and the rest hang on another rail below.
    func railArea(_ shown: [DeadlineGroup], _ anytime: [DeadlineGroup], current: StationDef?, list: [StationDef],
                  now: Date, cal: Calendar, fmt: Fmt, bottom: CGFloat) -> some View {
        Group {
            if shown.isEmpty && anytime.isEmpty {
                VStack(spacing: 0) {
                    SteelRail()
                        .padding(.top, Space.l)
                    EmptyRail(text: emptyText(current))
                }
            } else {
                GeometryReader { geo in
                    let per = RailRows.perRail(width: geo.size.width)
                    let gap = RailRows.gap(width: geo.size.width, per: per)
                    let rows = RailRows.hung(due: shown, anytime: anytime, per: per)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: Space.xl) {
                            ForEach(rows) { row in
                                VStack(alignment: .leading, spacing: 0) {
                                    SteelRail()
                                        .overlay(alignment: .leading) {
                                            if let label = row.label { RailPlate(text: label).padding(.leading, 52) }
                                        }
                                    HStack(alignment: .top, spacing: gap) {
                                        ForEach(row.tickets) { g in
                                            ticket(g, list: list, now: now, cal: cal, fmt: fmt)
                                                .transition(completions.isDone(g) ? Self.toSpike : .opacity)
                                        }
                                    }
                                    .padding(.horizontal, Space.page)
                                    .padding(.top, -10)
                                }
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
        .background(KitchenPass().padding(.top, Space.m))
        .padding(.top, Space.s)
    }

    /// Tasks as sticky notes: a wall (Sticky notes) or a strip under the rail (Rail + notes).
    @ViewBuilder func notesArea(_ groups: [DeadlineGroup], list: [StationDef], now: Date, cal: Calendar, horizontal: Bool) -> some View {
        if groups.isEmpty {
            EmptyState(symbol: "note.text", title: "No sticky notes", message: "Kitchen's clean. Nothing cooking.")
        } else {
            StickyWall(
                groups: groups, stations: list, now: now, cal: cal,
                onDone: { serve($0, cal: cal) },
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

    /// Asked once, the first time you open Tasks (not in screenshots of sample data unless asked for).
    var askHowItLooks: Bool {
        !store.config.tasksViewAsked && (!engine.demo || CommandLine.arguments.contains("--demo-ask-view"))
    }

    /// A done ticket flies down toward the spike at the bottom right (held and voided ones just fade).
    static var toSpike: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .move(edge: .top)),
            removal: .offset(x: 180, y: 320).combined(with: .scale(scale: 0.3, anchor: .bottomTrailing)).combined(with: .opacity)
        )
    }

    func slipColors(_ slip: SpikeSlip, _ list: [StationDef]) -> (paper: Color, ink: Color, text: Color) {
        let st = (engine.groups + engine.anytime).first { $0.taskKey == slip.id }.map { Rail.station($0, list) }
            ?? list.first { $0.name.caseInsensitiveCompare(slip.kind) == .orderedSame }
            ?? list.last
        guard let st else { return (Color(hex: 0xFAF8F3), Theme.accent, Color(red: 0.15, green: 0.14, blue: 0.12)) }
        return (st.paper, st.ink, st.text)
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
                show(RailToast(kind: .held, key: g.taskKey, text: "Until " + fmt.string(date, "EEE MMM d")))
            },
            onVoid: {
                completions.void(g)
                show(RailToast(kind: .voided, key: g.taskKey, text: g.title))
            },
            note: completions.note(g),
            onNote: { completions.setNote(g, $0) },
            onBoard: engine.manualTask(for: g).map { $0.board != nil },
            onPin: { pin in
                guard let t = engine.manualTask(for: g) else { return }
                let taken = engine.manualTasks.compactMap(\.board)
                engine.setBoardSpot(t.id, pin ? BoardLayout.free(among: taken, seed: engine.manualTasks.count + taken.count) : nil)
                Sounds.play(pin ? .stick : .peel)
            },
            onRewrite: Rail.rewrite(g, engine: engine)
        )
    }

    func emptyText(_ current: StationDef?) -> String {
        if engine.syncing { return "Syncing…" }
        if let st = current { return "No \(st.name.lowercased()) tickets." }
        return "Kitchen's clean. Nothing cooking."
    }

    func serve(_ g: DeadlineGroup, cal: Calendar) {
        guard !completions.isDone(g) else { return }
        completions.toggle(g, cal: cal)
        show(RailToast(kind: .served, key: g.taskKey, text: g.title))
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
        case .served: completions.undo(t.key)
        case .held, .voided: completions.release(t.key)
        case .added: engine.deleteManual(id: ManualTask.seriesID(of: t.key))
        }
        toast = nil
    }

}

extension Notification.Name {
    /// Posted after the New task form or Siri adds a task, so the rail can say so.
    static let animoTaskAdded = Notification.Name("animoTaskAdded")
}

// MARK: - Pieces

struct StationBar: View {
    let list: [StationDef]
    let open: [DeadlineGroup]
    let current: StationDef?
    let pick: (StationDef?) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) {
                chip(label: "All", count: open.count, on: current == nil, dot: nil) { pick(nil) }
                // Only stations with something on the rail.
                ForEach(list) { st in
                    let n = open.filter { Rail.station($0, list).id == st.id }.count
                    let on = current?.id == st.id
                    if n > 0 || on { chip(label: st.name, count: n, on: on, dot: st.ink) { pick(st) } }
                }
            }
            .padding(.vertical, Space.xxs)
        }
    }

    func chip(label: String, count: Int, on: Bool, dot: Color?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let dot { Circle().fill(on ? Color.white : dot).frame(width: 6, height: 6) }
                Text(label)
                Text("\(count)").monospacedDigit().opacity(0.55)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, Space.m)
            .frame(height: 28)
            .foregroundStyle(on ? Color.white : Color.primary)
            .background(on ? Theme.accent : Theme.fill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label), \(count)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The steel bar the tickets hang from.
/// The ticket rail: a stainless bar with a groove the tickets hang from, bolted at both ends.
struct SteelRail: View {
    var inset: CGFloat = Space.l
    /// The bolted brackets at its ends. (The desktop rail has end caps you can pull instead.)
    var brackets = true

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xF8F9FA), Color(hex: 0xD5D9DD), Color(hex: 0xAFB5BB), Color(hex: 0xC7CCD1)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) {
                    Rectangle().fill(Color.white.opacity(0.85)).frame(height: 1).padding(.horizontal, 3)
                }
                .overlay(alignment: .bottom) {
                    // The groove the steel balls run in.
                    Capsule().fill(Color.black.opacity(0.3)).frame(height: 2).padding(.horizontal, 10).offset(y: -3)
                }
                .overlay(GrainOverlay(strength: 0.25).clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous)))
                .frame(height: 14)
            if brackets {
                HStack {
                    bracket
                    Spacer()
                    bracket
                }
            }
        }
        .shadow(color: Color.black.opacity(0.18), radius: 2, y: 2)
        .padding(.horizontal, inset)
        .accessibilityHidden(true)
    }

    var bracket: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xC9CED3), Color(hex: 0x8C939A)], startPoint: .top, endPoint: .bottom))
                .frame(width: 18, height: 24)
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0xE6E9EC), Color(hex: 0x5C636A)], center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: 3))
                .frame(width: 5, height: 5)
        }
        .shadow(color: Color.black.opacity(0.2), radius: 1, y: 1)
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

/// A small steel plate on a rail, stamped with what hangs there.
struct RailPlate: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .heavy))
            .tracking(1)
            .foregroundStyle(Color(hex: 0x3A4047))
            .shadow(color: Color.white.opacity(0.7), radius: 0, y: 0.7)
            .padding(.horizontal, 9)
            .frame(height: 20)
            .background(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0xEDF0F2), Color(hex: 0xB4BBC1)], startPoint: .top, endPoint: .bottom))
            )
            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).stroke(Color.black.opacity(0.22), lineWidth: 0.6))
            .shadow(color: Color.black.opacity(0.22), radius: 1, y: 1)
            .accessibilityAddTraits(.isHeader)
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

    static func perRail(width: CGFloat) -> Int {
        max(1, Int(((width - Space.page * 2 + gap) / (TicketView.width + gap)).rounded(.down)))
    }

    /// The space left over goes between the tickets, up to a point, so a rail looks evenly hung.
    static func gap(width: CGFloat, per: Int) -> CGFloat {
        guard per > 1 else { return gap }
        let spare = (width - Space.page * 2 - CGFloat(per) * TicketView.width) / CGFloat(per - 1)
        return min(max(gap, spare), 56)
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

/// One task as a paper ticket on the rail: what it is, when it's due, and three actions.
struct TicketView: View {
    static let width: CGFloat = 236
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
    /// Writing on the ticket: click it, type, and Save (or click away).
    @State private var writing = false
    @State private var draft = ""

    var body: some View {
        let undated = group.undated
        let due = group.due(cal: cal)
        let late = !undated && due < now
        let seed = PaperTone.seed(group.taskKey)
        let countdown: String = undated ? "Anytime" : Countdown.text(to: due, now: now)
        let stamp: String? = PaperDue.stamp(due: due, undated: undated, now: now)

        VStack(spacing: 0) {
            // The steel ball that holds the ticket in the rail.
            RailBall()
                .zIndex(1)

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(String(format: "#%03ld", seed % 1000))
                        .font(.receipt(10, weight: .semibold))
                        .foregroundStyle(Ink.print.opacity(0.5))
                    Text(station.name.uppercased())
                        .font(.receipt(10, weight: .bold))
                        .padding(.horizontal, 3)
                        .background(HighlighterShape().fill(station.ink.opacity(0.3)))
                        .lineLimit(1)
                    Spacer(minLength: Space.xs)
                    if onBoard == true {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .opacity(0.45)
                            .help("On your sticky board on Today")
                    }
                    Text(countdown.uppercased())
                        .font(.receipt(10.5, weight: .bold))
                        .foregroundStyle(PaperDue.ink(due: due, undated: undated, now: now))
                        .lineLimit(1)
                }
                DashedRule()

                if writing {
                    if onRewrite == nil {
                        // A task from school keeps its title; you're writing your note under it.
                        Text(group.title)
                            .font(.receipt(13, weight: .semibold))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    NoteTextEditor(text: $draft, ink: Ink.print, bottom: 2,
                                   hint: onRewrite != nil ? "First line is the title" : "Your note on this task",
                                   font: .receipt(12.5), onSave: finishWriting)
                        .frame(height: 138)
                        .background(Color(hex: 0xFFFEF8).opacity(0.7), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Ink.print.opacity(0.18), lineWidth: 1))
                } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(group.title)
                        .font(.receipt(14, weight: .semibold))
                        .multilineTextAlignment(.leading)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(metaLine(group.course, undated ? sourceLabel : dueText, group.repeatRule.map { "↻ " + $0.label }))
                        .font(.receipt(10.5))
                        .opacity(0.62)
                        .lineLimit(2)
                }

                Group {
                if detailLine != nil || sourceNote != nil {
                    VStack(alignment: .leading, spacing: 3) {
                        if let d = detailLine {
                            Text(d).font(.receipt(10.5, weight: .medium)).opacity(0.78).lineLimit(2)
                        }
                        if let n = sourceNote {
                            Text(n).font(.receipt(10.5)).opacity(0.7).lineLimit(4)
                        }
                    }
                }
                if let n = note, !n.isEmpty {
                    // Your own note, in blue pen.
                    Text(n)
                        .font(.hand(13.5))
                        .foregroundStyle(Ink.blue)
                        .multilineTextAlignment(.leading)
                        .lineLimit(5)
                        .rotationEffect(.degrees(-1), anchor: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !late, let review = reviewLine(due: due) {
                    Label(review, systemImage: "book")
                        .font(.receipt(10.5, weight: .medium))
                        .foregroundStyle(Ink.blue)
                }
                if group.conflict != nil {
                    Label("Dates differ between sources", systemImage: "exclamationmark.triangle")
                        .font(.receipt(10.5))
                        .foregroundStyle(Ink.soon)
                }
                }
                }

                if !steps.isEmpty { stepList }

                if let f = fired {
                    HStack(spacing: Space.xs) {
                        FlickerFlame()
                        Text("COOKING · \(fmt.time(f).uppercased())")
                        Spacer(minLength: 0)
                        Button(action: onFire) { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                            .buttonStyle(.plain)
                            .help("Stop")
                    }
                    .font(.receipt(10, weight: .bold))
                    .foregroundStyle(Ink.soon)
                }

                if let stamp {
                    // Stamped by hand in the space above the tear-off line, never over the printing.
                    HStack {
                        Spacer(minLength: 0)
                        RubberStamp(text: stamp, angle: stamp == "LATE" ? -8 : 6)
                            .padding(.trailing, 8)
                    }
                    .padding(.vertical, -2)
                }

                DashedRule()

                HStack(spacing: Space.s) {
                    HandCheckButton(ink: Ink.print, tickInk: Ink.red, size: 21, help: "Done", action: {
                        // Anything being written on it is kept first.
                        finishWriting()
                        onServe()
                    })
                    .padding(.leading, -6)
                    Spacer(minLength: 0)
                    if fired == nil {
                        Button(action: onFire) { Image(systemName: "flame") }
                            .buttonStyle(PrintedIconStyle())
                            .help("Start cooking (you're working on it)")
                            .accessibilityLabel("Start cooking")
                    } else {
                        Button(action: onCook) { Image(systemName: "timer") }
                            .buttonStyle(PrintedIconStyle(tint: Ink.soon))
                            .help("Focus timer")
                            .accessibilityLabel("Focus timer")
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
                    .help("More")
                }
            }
            .padding(EdgeInsets(top: 15, leading: 14, bottom: 17, trailing: 14))
            .frame(width: Self.width, alignment: .leading)
            .foregroundStyle(Ink.print)
            .background(ReceiptPaper(seed: seed))
            .contentShape(Rectangle())
            // One click on the ticket (anywhere but its buttons) to write on it.
            .gesture(TapGesture().onEnded { startWriting() }, including: writing ? .subviews : .all)
            .help(writing ? "" : (onRewrite != nil ? "Click to edit" : "Click to write a note"))
            .onReceive(NotificationCenter.default.publisher(for: .listyStopWriting)) { _ in finishWriting() }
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

    /// Where it's from, when that adds something (a course name, a section, who sent the email).
    var detailLine: String? {
        let skip: Set<String> = ["Added by you", "AnimoSpace", "Read-only calendar address", "Canvas notification"]
        guard let d = group.entries.compactMap({ $0.detail }).map(Rail.plain).first(where: { !$0.isEmpty && !skip.contains($0) }) else { return nil }
        if let c = group.course, d.caseInsensitiveCompare(c) == .orderedSame { return nil }
        return d
    }

    /// The description or status the source gave (a quiz's instructions, "Turned in").
    var sourceNote: String? {
        group.entries.compactMap { $0.note }.map(Rail.plain).first { !$0.isEmpty }
    }

    func spokenLabel(late: Bool) -> String {
        if group.undated { return group.title + ", no due date" }
        let state: String = late ? "missed" : "due"
        return group.title + ", " + state + " " + dueText
    }

    var sourceLabel: String {
        switch group.lead.source {
        case .canvas: return "AnimoSpace"
        case .classroom: return "Classroom"
        case .gmail: return "Starred email"
        case .manual: return "Added by you"
        default: return group.lead.source.shortLabel
        }
    }

    var stepList: some View {
        let done = steps.filter { $0.done }.count
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(steps.prefix(6)) { st in
                Button { onToggleStep(st.id) } label: {
                    HStack(alignment: .center, spacing: 6) {
                        ZStack {
                            HandBox().stroke(Ink.print.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                            if st.done {
                                HandTick().stroke(Ink.red, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                            }
                        }
                        .frame(width: 11, height: 11)
                        Text(st.text)
                            .font(.receipt(11))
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
                Text("+\(steps.count - 6) more").font(.receipt(10)).opacity(0.6)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Ink.print.opacity(0.1))
                    Capsule().fill(Ink.red.opacity(0.75))
                        .frame(width: geo.size.width * CGFloat(done) / CGFloat(max(steps.count, 1)))
                }
            }
            .frame(height: 2)
            .padding(.top, 2)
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 80)
    }
}

/// The counter at the bottom of the Tasks page: how many are done, held and missed. Only what there is any of.
struct CounterBar: View {
    let served: Int
    let held: Int
    let missed: Int
    let openServed: () -> Void
    let openHeld: () -> Void
    let openMissed: () -> Void

    var body: some View {
        if served + held + missed > 0 {
            HStack(spacing: 0) {
                counter("done", served, "checkmark.circle.fill", Theme.accent, action: openServed)
                counter("held", held, "pause.circle.fill", Theme.gold, action: openHeld)
                counter("missed", missed, "exclamationmark.circle.fill", Theme.late, action: openMissed)
            }
            .padding(.horizontal, Space.s)
            .frame(height: 38)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.hairline))
            .shadow(color: .black.opacity(0.08), radius: 10, y: 3)
        }
    }

    @ViewBuilder
    func counter(_ label: String, _ n: Int, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        if n > 0 {
            Button(action: action) {
                HStack(spacing: 5) {
                    Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(color)
                    Text("\(n)").font(.system(size: 13, weight: .semibold).monospacedDigit())
                }
                .padding(.horizontal, Space.s)
                .frame(height: 38)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("\(n) \(label): see them")
            .accessibilityLabel("\(n) \(label)")
        }
    }
}

struct ToastView: View {
    var label: String = "ORDER UP!"
    var color: Color = Color(hex: 0x7BE0A8)
    let text: String
    let undo: () -> Void
    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(color)
            Text(label).font(.system(size: 13, weight: .semibold))
            Text(text).font(.callout).opacity(0.8).lineLimit(1)
            Button(action: undo) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.16), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Undo")
            .accessibilityLabel("Undo")
        }
        .foregroundStyle(.white)
        .padding(.leading, Space.l)
        .padding(.trailing, Space.s)
        .frame(height: 40)
        .background(Color(hex: 0x1C1C1E).opacity(0.94), in: Capsule())
        .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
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
            if engine.syncing {
                ProgressView().controlSize(.small).frame(width: 18)
            } else if hasError {
                Label("Needs attention", systemImage: "exclamationmark.arrow.circlepath")
                    .foregroundStyle(Theme.late)
            } else {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .help(hasError ? "A source needs attention" : "Refresh (⌘R) · " + engine.subtitle)
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            VStack(spacing: 0) {
                List {
                    SourceStatusSection()
                    if !engine.undated.isEmpty {
                        Section("Starred emails with no date found") {
                            ForEach(engine.undated) { e in
                                HStack {
                                    Text(e.title).lineLimit(2)
                                    Spacer()
                                    if let u = safeLink(e.webURL) { Link("Open", destination: u).font(.caption) }
                                }
                            }
                        }
                    }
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


/// A small flame that flickers while a ticket is cooking.
struct FlickerFlame: View {
    @State private var on = false

    var body: some View {
        Image(systemName: "flame.fill")
            .scaleEffect(x: on ? 0.94 : 1.04, y: on ? 1.14 : 0.9, anchor: .bottom)
            .opacity(on ? 1 : 0.82)
            .animation(.easeInOut(duration: 0.32).repeatForever(autoreverses: true), value: on)
            .onAppear { on = true }
    }
}
