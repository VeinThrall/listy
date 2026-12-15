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
        case .served: return "ORDER UP!"
        case .held: return "ON HOLD"
        case .voided: return "VOIDED"
        case .added: return "NEW ORDER"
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

        VStack(alignment: .leading, spacing: 0) {
            PageHeader("Orders", subtitle: subtitle)
                .padding(.horizontal, Space.page)
                .padding(.top, Space.xl)
            StationBar(list: list, open: kitchen.open + kitchen.anytime, current: current) { station = $0?.id ?? "All" }
                .padding(.horizontal, Space.page)
                .padding(.top, Space.l)
            SteelRail()
                .padding(.top, Space.l)
            if shown.isEmpty && anytime.isEmpty {
                EmptyRail(text: emptyText(current))
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Space.xl) {
                        ForEach(shown) { g in ticket(g, list: list, now: now, cal: cal, fmt: fmt) }
                        if !anytime.isEmpty {
                            LaneMarker(title: "No due date", count: anytime.count)
                            ForEach(anytime) { g in ticket(g, list: list, now: now, cal: cal, fmt: fmt) }
                        }
                    }
                    .padding(.horizontal, Space.page)
                    .padding(.bottom, 110)
                }
                .padding(.top, -10)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            VStack(spacing: Space.s) {
                if let t = toast {
                    ToastView(label: t.label, color: t.color, text: t.text) { undo(t) }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                CounterBar(
                    served: completions.servedCount(engine.groups + engine.anytime),
                    held: kitchen.heldCount,
                    missed: kitchen.missed.count,
                    nextUp: kitchen.next.map { nextText($0, fmt: fmt, cal: cal, now: now) } ?? "Nothing else due. Kitchen’s clear.",
                    openServed: { taskList = .completed },
                    openHeld: { taskList = .held },
                    openMissed: { taskList = .missing }
                )
            }
            .padding(.horizontal, Space.page)
            .padding(.bottom, Space.l)
        }
        .animation(.easeOut(duration: 0.2), value: toast)
        .animation(.easeInOut(duration: 0.25), value: shown.map(\.id))
        .onReceive(NotificationCenter.default.publisher(for: .animoTaskAdded)) { note in
            if let title = note.userInfo?["title"] as? String, let key = note.userInfo?["id"] as? String {
                show(RailToast(kind: .added, key: key, text: "“\(title)” is on the rail"))
            }
        }
    }

    var subtitle: String {
        let n = kitchen.open.count
        let tickets = n == 1 ? "1 ticket on the rail" : "\(n) tickets on the rail"
        return kitchen.anytime.isEmpty ? tickets : tickets + " · \(kitchen.anytime.count) with no due date"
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
                show(RailToast(kind: .held, key: g.taskKey, text: "“\(g.title)” until " + fmt.string(date, "EEE MMM d")))
            },
            onVoid: {
                completions.void(g)
                show(RailToast(kind: .voided, key: g.taskKey, text: "“\(g.title)” is off the rail"))
            }
        )
    }

    func emptyText(_ current: StationDef?) -> String {
        if engine.syncing { return "Syncing…" }
        if let st = current { return "No \(st.name) tickets on the rail." }
        return "Every ticket is served."
    }

    func serve(_ g: DeadlineGroup, cal: Calendar) {
        guard !completions.isDone(g) else { return }
        completions.toggle(g, cal: cal)
        show(RailToast(kind: .served, key: g.taskKey, text: "Served “\(g.title)”"))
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

    func nextText(_ g: DeadlineGroup, fmt: Fmt, cal: Calendar, now: Date) -> String {
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: g.start)).day ?? 0
        let day = days == 0 ? "Today" : days == 1 ? "Tomorrow" : fmt.string(g.start, "EEE MMM d")
        let when = g.allDay ? day : day + ", " + fmt.time(g.start)
        return metaLine(g.course, g.title) + " — " + when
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
                chip(label: "All", count: open.count, on: current == nil, dot: Theme.green, fill: Color.primary.opacity(0.06),
                     onFill: Theme.green, text: Color.primary) { pick(nil) }
                ForEach(list) { st in
                    let n = open.filter { Rail.station($0, list).id == st.id }.count
                    let on = current?.id == st.id
                    chip(label: st.name, count: n, on: on, dot: st.ink, fill: st.paper, onFill: st.ink, text: st.text) { pick(st) }
                        .opacity(n > 0 || on ? 1 : 0.5)
                }
            }
            .padding(.vertical, Space.xxs)
        }
    }

    func chip(label: String, count: Int, on: Bool, dot: Color, fill: Color, onFill: Color, text: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                Circle().fill(on ? Color.white : dot).frame(width: 7, height: 7)
                Text(label)
                Text("\(count)").opacity(0.6)
            }
            .font(.rounded(13, .semibold))
            .padding(.horizontal, Space.m)
            .frame(height: 30)
            .foregroundStyle(on ? Color.white : text)
            .background(on ? onFill : fill, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(on ? 0 : 0.08), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label), \(count)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The steel bar the tickets hang from.
struct SteelRail: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(LinearGradient(colors: [Color(hex: 0xF3F5F7), Color(hex: 0xC3CAD0), Color(hex: 0x8E979E)], startPoint: .top, endPoint: .bottom))
            .frame(height: 10)
            .shadow(color: .black.opacity(0.18), radius: 2, y: 2)
            .padding(.horizontal, Space.l)
            .accessibilityHidden(true)
    }
}

/// Where the tickets with no due date start.
struct LaneMarker: View {
    let title: String
    let count: Int

    var body: some View {
        VStack(spacing: Space.s) {
            Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1, height: 60)
            Image(systemName: "infinity")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.purple)
                .frame(width: 30, height: 30)
                .background(Theme.purple.opacity(0.12), in: Circle())
            Text(title.uppercased())
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .tracking(1)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(width: 70)
            Text("\(count)").font(.rounded(13, .bold)).foregroundStyle(Theme.purple)
            Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1, height: 60)
        }
        .padding(.top, Space.xl)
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

struct TicketButtonStyle: ButtonStyle {
    var fill: Color
    var fg: Color
    var border: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.rounded(13, .bold))
            .frame(maxWidth: .infinity, minHeight: 30)
            .foregroundStyle(fg)
            .background(fill, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).strokeBorder(border, lineWidth: 1.5))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

struct TicketView: View {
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

    private let fireOrange = Color(hex: 0xF29F05)

    var body: some View {
        let undated = group.undated
        let due = group.due(cal: cal)
        let late = !undated && due < now
        let hours = due.timeIntervalSince(now) / 3600

        VStack(spacing: 0) {
            Capsule()
                .fill(Color(hex: 0x30363C))
                .frame(width: 30, height: 10)
                .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
                .zIndex(1)

            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: Space.s) {
                    Text(Rail.number(group)).font(.system(size: 11, weight: .semibold, design: .monospaced)).opacity(0.5)
                    Text(station.name.uppercased()).font(.system(size: 11, weight: .heavy, design: .rounded)).tracking(0.8).opacity(0.7).lineLimit(1)
                    Spacer(minLength: Space.xs)
                    Text(undated ? "ANYTIME" : age(hours: hours, late: late))
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .padding(.horizontal, Space.s)
                        .frame(height: 20)
                        .background(undated ? Theme.purple : Rail.ageColor(late: late, hours: hours), in: Capsule())
                        .foregroundStyle(.white)
                }

                if late {
                    Text("MISSED")
                        .font(.system(size: 12, weight: .black, design: .rounded))
                        .tracking(1.5)
                        .foregroundStyle(Theme.red)
                        .padding(.horizontal, Space.s)
                        .padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.red, lineWidth: 2))
                        .rotationEffect(.degrees(-3))
                } else if let review = reviewLine(due: due) {
                    Label(review, systemImage: "book")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .padding(.horizontal, Space.s)
                        .frame(height: 22)
                        .background(Theme.blue, in: Capsule())
                        .foregroundStyle(.white)
                }

                Text(group.title)
                    .font(.rounded(17, .bold))
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(metaLine(group.course ?? "No course", group.repeatRule.map { "↻ " + $0.label }))
                        .font(.caption.weight(.semibold))
                        .opacity(0.75)
                    Text(undated ? "No due date · " + sourceLabel : "Due " + dueText)
                        .font(.caption)
                        .opacity(0.7)
                    if group.conflict != nil {
                        Text("Dates differ between sources").font(.caption2.weight(.semibold)).foregroundStyle(Color(hex: 0x8A5A00))
                    }
                }

                if !steps.isEmpty { stepList }

                if let f = fired {
                    HStack(spacing: Space.xs) {
                        Image(systemName: "flame.fill")
                        Text("On the fire since \(fmt.time(f))")
                        Spacer(minLength: 0)
                        Button(action: onFire) { Image(systemName: "xmark").font(.system(size: 9, weight: .heavy)) }
                            .buttonStyle(.plain)
                            .help("Take off the fire")
                    }
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .padding(.horizontal, Space.s)
                    .frame(height: 24)
                    .background(fireOrange, in: Capsule())
                    .foregroundStyle(Color(hex: 0x2A1A00))
                }
                if cookedMinutes > 0 {
                    Text("Cooked " + Report.duration(cookedMinutes)).font(.caption).opacity(0.7)
                }

                Line()
                    .stroke(station.text.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .frame(height: 2)

                VStack(spacing: Space.s) {
                    HStack(spacing: Space.s) {
                        if fired == nil {
                            Button("Fire", action: onFire)
                                .buttonStyle(TicketButtonStyle(fill: .clear, fg: station.text, border: station.text.opacity(0.5)))
                                .help("Mark as in progress")
                        } else {
                            Button("Cook ▸", action: onCook)
                                .buttonStyle(TicketButtonStyle(fill: fireOrange, fg: Color(hex: 0x2A1A00), border: fireOrange))
                                .help("Open the focus timer for this ticket")
                        }
                        Button("Serve ✓", action: onServe)
                            .buttonStyle(TicketButtonStyle(fill: Theme.green, fg: .white, border: Theme.green))
                            .help("Mark as done")
                    }
                    HStack(spacing: Space.m) {
                        Button("Details", action: onOpen).buttonStyle(.plain)
                        Menu {
                            ForEach(Rail.holdOptions(for: group, cal: cal, now: now), id: \.self) { o in
                                Button(o.label + " (" + fmt.string(o.date, "EEE MMM d") + ")") { onHold(o.date) }
                            }
                        } label: {
                            Text("Hold").font(.caption.weight(.semibold))
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Take it off the rail until a later date")
                        Button("Void", action: onVoid)
                            .buttonStyle(.plain)
                            .help("Take it off the rail for good. You can bring it back from Held.")
                    }
                    .font(.caption.weight(.semibold))
                    .opacity(0.75)
                }
            }
            .padding(EdgeInsets(top: 18, leading: Space.l, bottom: 20, trailing: Space.l))
            .frame(width: 256, alignment: .leading)
            .foregroundStyle(station.text)
            .background(station.paper, in: TicketShape())
            .overlay(alignment: .top) { Rectangle().fill(station.ink).frame(height: 4) }
            .shadow(color: .black.opacity(0.13), radius: 10, y: 6)
            .padding(.top, -5)
        }
        .rotationEffect(.degrees(Rail.tilt(group) * 0.6), anchor: .top)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(spokenLabel(late: late))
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
        return VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(steps.prefix(6)) { st in
                Button { onToggleStep(st.id) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Image(systemName: st.done ? "checkmark.square.fill" : "square")
                            .font(.system(size: 12, weight: .bold))
                        Text(st.text)
                            .strikethrough(st.done)
                            .opacity(st.done ? 0.55 : 1)
                            .multilineTextAlignment(.leading)
                    }
                    .font(.callout)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(st.done ? .isSelected : [])
            }
            if steps.count > 6 {
                Text("+\(steps.count - 6) more in Details").font(.caption).opacity(0.7)
            }
            ProgressView(value: Double(done), total: Double(max(steps.count, 1)))
                .tint(Theme.green)
        }
    }

    var dueText: String {
        fmt.string(group.start, group.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a")
    }

    /// "Review from Tue Dec 15", or "Review now" once that day comes.
    func reviewLine(due: Date) -> String? {
        guard !group.undated, headsUpDays > 0,
              let from = cal.date(byAdding: .day, value: -headsUpDays, to: cal.startOfDay(for: group.start)) else { return nil }
        if now >= from { return "Review now · exam in " + Rail.span(hours: due.timeIntervalSince(now) / 3600) }
        return "Review from " + fmt.string(from, "EEE MMM d")
    }

    func age(hours: Double, late: Bool) -> String {
        let prefix: String = late ? "LATE " : "DUE "
        return prefix + Rail.span(hours: hours)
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

/// The floating counter at the bottom of the Orders page.
struct CounterBar: View {
    let served: Int
    let held: Int
    let missed: Int
    let nextUp: String
    let openServed: () -> Void
    let openHeld: () -> Void
    let openMissed: () -> Void

    var body: some View {
        HStack(spacing: Space.l) {
            counter("Served", served, "checkmark.circle.fill", Theme.green, action: openServed)
            counter("Held", held, "pause.circle.fill", Theme.gold, action: openHeld)
            counter("Missed", missed, "exclamationmark.circle.fill", missed > 0 ? Theme.red : .secondary, action: openMissed)
            Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1, height: 22)
            HStack(spacing: Space.s) {
                Text("NEXT UP").font(.system(size: 10, weight: .heavy, design: .rounded)).tracking(1).foregroundStyle(.secondary)
                Text(nextUp).font(.rounded(13, .semibold)).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.l)
        .frame(height: 48)
        .frame(maxWidth: 900)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }

    func counter(_ label: String, _ n: Int, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                Image(systemName: symbol).foregroundStyle(color)
                Text("\(n)").font(.rounded(14, .bold))
                Text(label).font(.callout).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show \(label.lowercased()) tickets")
    }
}

struct ToastView: View {
    var label: String = "ORDER UP!"
    var color: Color = Color(hex: 0x7BE0A8)
    let text: String
    let undo: () -> Void
    var body: some View {
        HStack(spacing: Space.m) {
            Text(label).font(.system(size: 12, weight: .heavy, design: .rounded)).tracking(1).foregroundStyle(color)
            Text(text).font(.callout).lineLimit(1)
            Button("Undo", action: undo)
                .buttonStyle(.plain)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, Space.m)
                .frame(height: 24)
                .background(Color.white.opacity(0.16), in: Capsule())
        }
        .foregroundStyle(.white)
        .padding(.leading, Space.l)
        .padding(.trailing, Space.s)
        .frame(height: 40)
        .background(Color(hex: 0x14271D), in: Capsule())
        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
    }
}

/// Source statuses moved off the main screen. The icon turns red when a source has a problem.
struct SyncStatusButton: View {
    @EnvironmentObject var engine: SyncEngine
    @State private var showing = false

    var body: some View {
        let hasError = engine.status.values.contains { $0.isError }
        Button { showing.toggle() } label: {
            Label("Sync status", systemImage: hasError ? "exclamationmark.triangle.fill" : "checkmark.icloud")
                .foregroundStyle(hasError ? Theme.red : Color.secondary)
        }
        .help(hasError ? "A source needs attention" : "Sync status")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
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
            .frame(width: 360, height: 320)
            .environmentObject(engine)
        }
    }
}
