import SwiftUI

// MARK: - Tabs

enum MainTab: String, CaseIterable, Identifiable {
    case orders = "Orders"
    case calendar = "Calendar"
    case report = "Report"
    var id: String { rawValue }
}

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

// MARK: - The Orders tab

struct RailView: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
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
        let open = Rail.tickets(groups: engine.groups, completions: completions, config: store.config, cal: cal, now: now)
        let list = Stations.list(store.config)
        let current = list.first { $0.id == station }
        let shown = current.map { st in open.filter { Rail.station($0, list).id == st.id } } ?? open
        let missedCount = Rail.missed(groups: engine.groups, completions: completions, cal: cal, now: now).count
        let heldCount = engine.groups.filter { $0.isTask && !completions.isDone($0) && completions.isParked($0, now: now) }.count
        let next = open.first { $0.due(cal: cal) >= now }

        VStack(spacing: 0) {
            StationBar(list: list, open: open, current: current) { station = $0?.id ?? "All" }
                .padding(.horizontal, 22)
                .padding(.top, 14)
            SteelRail()
                .padding(.top, 14)
            if shown.isEmpty {
                EmptyRail(text: emptyText(current))
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 22) {
                        ForEach(shown) { g in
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
                    }
                    .padding(.horizontal, 26)
                    .padding(.bottom, 28)
                }
                .padding(.top, -8)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            CounterBar(
                served: completions.servedCount(engine.groups),
                held: heldCount,
                missed: missedCount,
                nextUp: next.map { nextText($0, fmt: fmt, cal: cal, now: now) } ?? "Nothing else due. Kitchen’s clear.",
                openServed: { taskList = .completed },
                openHeld: { taskList = .held },
                openMissed: { taskList = .missing }
            )
        }
        .background(RailWall())
        .overlay(alignment: .bottom) {
            if let t = toast {
                ToastView(label: t.label, color: t.color, text: t.text) { undo(t) }
                    .padding(.bottom, 82)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: toast)
        .animation(.easeInOut(duration: 0.25), value: shown.map(\.id))
        .onReceive(NotificationCenter.default.publisher(for: .animoTaskAdded)) { note in
            if let title = note.userInfo?["title"] as? String, let key = note.userInfo?["id"] as? String {
                show(RailToast(kind: .added, key: key, text: "“\(title)” is on the rail"))
            }
        }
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
        HStack(spacing: 8) {
            Text("STATIONS").font(Rail.cond(13)).tracking(1.8).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(label: "ALL", count: open.count, on: current == nil, dot: Theme.green,
                         fill: AnyShapeStyle(.regularMaterial), onFill: Color(hex: 0x10231A), text: Color.primary, border: Color.primary.opacity(0.12)) { pick(nil) }
                    ForEach(list) { st in
                        let n = open.filter { Rail.station($0, list).id == st.id }.count
                        let on = current?.id == st.id
                        chip(label: st.name.uppercased(), count: n, on: on, dot: st.ink,
                             fill: AnyShapeStyle(st.paper), onFill: st.ink, text: st.text, border: st.ink) { pick(st) }
                            .opacity(n > 0 || on ? 1 : 0.55)
                    }
                }
            }
        }
    }

    func chip(label: String, count: Int, on: Bool, dot: Color, fill: AnyShapeStyle, onFill: Color, text: Color, border: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle().fill(on ? Color.white : dot).frame(width: 8, height: 8)
                Text(label)
                Text("\(count)").opacity(0.65)
            }
            .font(Rail.cond(15, .semibold))
            .tracking(0.6)
            .padding(.horizontal, 13)
            .frame(height: 28)
            .foregroundStyle(on ? Color.white : text)
            .background(on ? AnyShapeStyle(onFill) : fill, in: Capsule())
            .overlay(Capsule().stroke(border, lineWidth: on ? 0 : 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label.capitalized), \(count)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct SteelRail: View {
    var body: some View {
        Rectangle()
            .fill(LinearGradient(colors: [Color(hex: 0xF1F4F6), Color(hex: 0xB9C1C7), Color(hex: 0x8A939A), Color(hex: 0x646D73)], startPoint: .top, endPoint: .bottom))
            .frame(height: 16)
            .shadow(color: .black.opacity(0.25), radius: 3, y: 3)
            .accessibilityHidden(true)
    }
}

/// The wall behind the rail: your dashboard background with tile grout and a soft lamp glow.
struct RailWall: View {
    @EnvironmentObject var store: ConfigStore
    var body: some View {
        ZStack {
            DashboardBackground()
            Canvas { ctx, size in
                var p = Path()
                var x: CGFloat = 0
                while x < size.width { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height)); x += 40 }
                var y: CGFloat = 0
                while y < size.height { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)); y += 40 }
                ctx.stroke(p, with: .color(.gray.opacity(0.16)), lineWidth: 1)
            }
            RadialGradient(colors: [Color(red: 1, green: 0.94, blue: 0.78).opacity(store.config.appearance == .light ? 0.35 : 0.08), .clear],
                           center: .top, startRadius: 0, endRadius: 520)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// A paper rectangle with a torn zigzag bottom edge.
struct TicketShape: Shape {
    var tooth: CGFloat = 7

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
            .font(Rail.cond(16))
            .tracking(1.2)
            .frame(maxWidth: .infinity, minHeight: 32)
            .foregroundStyle(fg)
            .background(fill, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(border, lineWidth: 2))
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

    private let ink = Color(red: 0.15, green: 0.14, blue: 0.12)
    private let fireOrange = Color(hex: 0xF29F05)

    var body: some View {
        let due = group.due(cal: cal)
        let late = due < now
        let hours = due.timeIntervalSince(now) / 3600

        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 3)
                .fill(LinearGradient(colors: [Color(hex: 0x3B4248), Color(hex: 0x1E2328)], startPoint: .top, endPoint: .bottom))
                .frame(width: 34, height: 16)
                .shadow(color: .black.opacity(0.35), radius: 1.5, y: 2)
                .zIndex(1)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("\(Rail.number(group)) · \(station.name.uppercased())").lineLimit(1)
                    Spacer(minLength: 4)
                    Text(age(hours: hours, late: late))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 1)
                        .background(Rail.ageColor(late: late, hours: hours), in: RoundedRectangle(cornerRadius: 3))
                        .foregroundStyle(.white)
                }
                .font(Rail.cond(14))
                .tracking(0.6)

                if late {
                    Text("MISSED")
                        .font(Rail.cond(14))
                        .tracking(1.2)
                        .foregroundStyle(Theme.red)
                        .padding(.horizontal, 6)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.red, lineWidth: 2))
                        .rotationEffect(.degrees(-2))
                } else if let review = reviewLine(due: due) {
                    Text(review)
                        .font(Rail.cond(14))
                        .tracking(0.6)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color(hex: 0x2166CC), in: RoundedRectangle(cornerRadius: 3))
                        .foregroundStyle(.white)
                }

                Text(kindLine)
                    .font(.system(size: 11, design: .monospaced))
                    .tracking(0.8)
                    .opacity(0.75)

                Text(group.title)
                    .font(.system(size: 17, weight: .bold, design: .monospaced))
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)

                Line()
                    .stroke(station.text.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    .frame(height: 2)

                VStack(alignment: .leading, spacing: 3) {
                    (Text("DUE ").bold() + Text(dueText))
                    Text("FROM " + group.sources.map { $0.shortLabel.uppercased() }.joined(separator: " + ")).opacity(0.8)
                    if group.conflict != nil {
                        Text("! DATES DIFFER BY SOURCE").bold().foregroundStyle(Color(hex: 0x8A5A00))
                    }
                }
                .font(.system(size: 12, design: .monospaced))

                if !steps.isEmpty { stepList }

                if let f = fired {
                    HStack(spacing: 4) {
                        Text("ON THE FIRE · SINCE \(fmt.time(f).uppercased())")
                        Spacer(minLength: 0)
                        Button(action: onFire) { Image(systemName: "xmark").font(.system(size: 10, weight: .heavy)) }
                            .buttonStyle(.plain)
                            .help("Take off the fire")
                            .accessibilityLabel("Take off the fire")
                    }
                    .font(Rail.cond(14))
                    .tracking(0.8)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(fireOrange, in: RoundedRectangle(cornerRadius: 3))
                    .foregroundStyle(Color(hex: 0x2A1A00))
                }
                if cookedMinutes > 0 {
                    Text("COOKED " + Report.duration(cookedMinutes).uppercased())
                        .font(.system(size: 11, design: .monospaced))
                        .opacity(0.75)
                }

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        if fired == nil {
                            Button("FIRE", action: onFire)
                                .buttonStyle(TicketButtonStyle(fill: .clear, fg: station.text, border: station.text))
                                .help("Mark as in progress")
                        } else {
                            Button("GET COOKING ▸", action: onCook)
                                .buttonStyle(TicketButtonStyle(fill: fireOrange, fg: ink, border: fireOrange))
                                .help("Open the focus timer for this ticket")
                        }
                        Button("SERVE ✓", action: onServe)
                            .buttonStyle(TicketButtonStyle(fill: Theme.green, fg: .white, border: Theme.green))
                            .help("Mark as done")
                    }
                    .padding(.top, 2)

                    HStack(spacing: 6) {
                        Button(action: onOpen) { linkText("Details") }
                            .buttonStyle(.plain)
                        Text("·").opacity(0.4)
                        Menu {
                            ForEach(Rail.holdOptions(for: group, cal: cal, now: now), id: \.self) { o in
                                Button(o.label + " (" + fmt.string(o.date, "EEE MMM d") + ")") { onHold(o.date) }
                            }
                        } label: {
                            linkText("Hold")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Take it off the rail until a later date")
                        Text("·").opacity(0.4)
                        Button(action: onVoid) { linkText("Void") }
                            .buttonStyle(.plain)
                            .help("Take it off the rail for good. You can bring it back from Held.")
                    }
                    .font(.system(size: 12, design: .monospaced))
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(EdgeInsets(top: 16, leading: 18, bottom: 22, trailing: 18))
            .frame(width: 272, alignment: .leading)
            .foregroundStyle(station.text)
            .background(station.paper, in: TicketShape())
            .overlay(alignment: .top) { Rectangle().fill(station.ink).frame(height: 5) }
            .shadow(color: .black.opacity(0.22), radius: 8, y: 5)
            .padding(.top, -6)
        }
        .rotationEffect(.degrees(Rail.tilt(group)), anchor: .top)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(group.title), \(late ? "missed" : "due") \(dueText)")
    }

    var stepList: some View {
        let done = steps.filter(\.done).count
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(steps.prefix(6)) { st in
                Button { onToggleStep(st.id) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Image(systemName: st.done ? "checkmark.square.fill" : "square")
                            .font(.system(size: 12, weight: .bold))
                        Text(st.text)
                            .strikethrough(st.done, color: Theme.red)
                            .opacity(st.done ? 0.6 : 1)
                            .multilineTextAlignment(.leading)
                    }
                    .font(.system(size: 13, design: .monospaced))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(st.done ? .isSelected : [])
            }
            if steps.count > 6 {
                Text("+\(steps.count - 6) more in Details").font(.system(size: 11, design: .monospaced)).opacity(0.7)
            }
            HStack(spacing: 8) {
                ProgressView(value: Double(done), total: Double(max(steps.count, 1)))
                    .tint(Theme.green)
                Text("\(done)/\(steps.count)").font(.system(size: 11, weight: .bold, design: .monospaced))
            }
            .padding(.top, 2)
        }
    }

    func linkText(_ s: String) -> some View {
        Text(s).underline().opacity(0.75).contentShape(Rectangle())
    }


    var kindLine: String {
        var parts = [(group.course ?? "No course").uppercased()]
        if ["Exam", "Quiz"].contains(group.kind) { parts.append("RUSH") }
        if let r = group.repeatRule { parts.append("↻ " + r.label.uppercased()) }
        return parts.joined(separator: " · ")
    }

    var dueText: String {
        fmt.string(group.start, group.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a").uppercased()
    }

    /// "HEADS-UP · REVIEW FROM TUE DEC 15", or "REVIEW NOW" once that day comes.
    func reviewLine(due: Date) -> String? {
        guard headsUpDays > 0, let from = cal.date(byAdding: .day, value: -headsUpDays, to: cal.startOfDay(for: group.start)) else { return nil }
        if now >= from { return "REVIEW NOW · EXAM " + age(hours: due.timeIntervalSince(now) / 3600, late: false).replacingOccurrences(of: "DUE", with: "IN") }
        return "HEADS-UP · REVIEW FROM " + fmt.string(from, "EEE MMM d").uppercased()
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
        VStack(spacing: 4) {
            Text("RAIL’S CLEAR").font(Rail.cond(34)).tracking(2)
            Text(text).font(Rail.cond(17, .medium))
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct CounterBar: View {
    @EnvironmentObject var store: ConfigStore
    let served: Int
    let held: Int
    let missed: Int
    let nextUp: String
    let openServed: () -> Void
    let openHeld: () -> Void
    let openMissed: () -> Void

    var wood: LinearGradient {
        switch store.config.appearance {
        case .light: return LinearGradient(colors: [Color(hex: 0x7A5236), Color(hex: 0x5A3A25)], startPoint: .top, endPoint: .bottom)
        case .dark: return LinearGradient(colors: [Color(hex: 0x4A3222), Color(hex: 0x33221A)], startPoint: .top, endPoint: .bottom)
        case .black: return LinearGradient(colors: [Color(hex: 0x1C1C1C), Color(hex: 0x0E0E0E)], startPoint: .top, endPoint: .bottom)
        }
    }

    var body: some View {
        let cream = Color(hex: 0xFBEFDF)
        HStack(spacing: 16) {
            Button(action: openServed) {
                Label("SERVED \(served)", systemImage: "tray.full.fill")
                    .font(Rail.cond(17))
                    .tracking(1.2)
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.25)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("The spike: everything you’ve served")

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("NEXT UP").font(Rail.cond(14)).tracking(2).opacity(0.7)
                Text(nextUp).font(Rail.cond(19, .semibold)).lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: .infinity)

            Button(action: openHeld) {
                Text("HELD \(held)")
                    .font(Rail.cond(17))
                    .tracking(1.2)
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.25)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Held and voided tickets")

            Button(action: openMissed) {
                Text("MISSED \(missed)")
                    .font(Rail.cond(17))
                    .tracking(1.2)
                    .padding(.horizontal, 16)
                    .frame(height: 38)
                    .background(missed > 0 ? Theme.red : Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Tasks past due and not served")
        }
        .foregroundStyle(cream)
        .padding(.horizontal, 18)
        .frame(height: 64)
        .background(wood)
        .shadow(color: .black.opacity(0.18), radius: 4, y: -2)
    }
}

struct ToastView: View {
    var label: String = "ORDER UP!"
    var color: Color = Color(hex: 0x7BE0A8)
    let text: String
    let undo: () -> Void
    var body: some View {
        HStack(spacing: 14) {
            Text(label).font(Rail.cond(16)).tracking(1.2).foregroundStyle(color)
            Text(text).font(.callout).lineLimit(1)
            Button("Undo", action: undo)
                .buttonStyle(.plain)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.16), in: Capsule())
        }
        .foregroundStyle(.white)
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(Color(hex: 0x10231A), in: Capsule())
        .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
    }
}

// MARK: - Toolbar: plates served and sync status

/// "Goal plates" for the range from the setup quiz. Click for the full overview.
struct PlatesButton: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @Binding var taskList: TaskListKind?
    @State private var showing = false

    var body: some View {
        let o = Overview.compute(groups: engine.groups, completions: completions, config: store.config, cal: store.calendar)
        Button { showing.toggle() } label: {
            HStack(spacing: 8) {
                HStack(spacing: 3) {
                    ForEach(Array(plates(o).prefix(14).enumerated()), id: \.offset) { _, p in
                        Circle()
                            .strokeBorder(p.ring, lineWidth: 2)
                            .background(Circle().fill(p.fill))
                            .frame(width: 9, height: 9)
                    }
                }
                Text("\(o.completed.count) of \(o.total) served").font(.caption.weight(.semibold))
                Text(store.config.overviewRange.short).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
        }
        .help("\(o.completed.count) served, \(o.pending.count) pending, \(o.missing.count) missed · \(store.config.overviewRange.title)")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            OverviewCard(showing: Binding(get: { taskList }, set: { k in showing = false; taskList = k }))
                .frame(width: 340)
                .padding(.vertical, 6)
                .environmentObject(engine)
                .environmentObject(store)
                .environmentObject(completions)
        }
    }

    func plates(_ o: OverviewResult) -> [(fill: Color, ring: Color)] {
        let served: [(fill: Color, ring: Color)] = o.completed.map { _ in (fill: Theme.green, ring: Theme.green) }
        let missed: [(fill: Color, ring: Color)] = o.missing.map { _ in (fill: Color.clear, ring: Theme.red) }
        let pending: [(fill: Color, ring: Color)] = o.pending.map { _ in (fill: Color.clear, ring: Color.secondary.opacity(0.6)) }
        return served + missed + pending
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
