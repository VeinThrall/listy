import SwiftUI
import UserNotifications

// MARK: - The Get cooking focus timer

/// One focus timer for the whole app, so it keeps running when you go back to the rail or close the window.
/// It counts down to a fixed end time, so it stays right even if the Mac is busy.
@MainActor
final class CookTimer: ObservableObject {
    @Published private(set) var ticketKey: String?
    @Published private(set) var ticketTitle: String?
    /// The length you chose, in minutes.
    @Published private(set) var minutes: Int
    /// Total seconds for this run (grows with +5 min).
    @Published private(set) var total: Int
    /// Seconds left, kept up to date while running.
    @Published private(set) var left: Int
    @Published private(set) var running = false
    @Published private(set) var finished = false
    @Published var showing = false

    private var endAt: Date?
    private var ticker: Timer?
    weak var completions: CompletionStore?

    init(minutes: Int = 50) {
        let m = max(1, min(240, minutes))
        self.minutes = m
        total = m * 60
        left = m * 60
    }

    var started: Bool { running || (left < total && !finished) }
    var isIdle: Bool { !started && !finished }

    /// Opens the timer page, for a ticket if given. A timer that's already going keeps its ticket.
    func open(for g: DeadlineGroup?) {
        if isIdle {
            if let g { pick(key: g.taskKey, title: g.title) }
        }
        showing = true
    }

    func pick(key: String?, title: String?) {
        guard !running else { return }
        ticketKey = key
        ticketTitle = title
    }

    func setLength(_ m: Int) {
        guard !running else { return }
        minutes = max(1, min(240, m))
        total = minutes * 60
        left = total
        finished = false
    }

    func start() {
        guard !running, left > 0 else { return }
        finished = false
        running = true
        endAt = Date().addingTimeInterval(Double(left))
        Sounds.play(.fire)
        scheduleEndNotice()
        startTicking()
    }

    func pause() {
        guard running else { return }
        tick()
        running = false
        endAt = nil
        stopTicking()
        cancelEndNotice()
    }

    /// Stops early and logs the minutes cooked so far.
    func stop() {
        if running { tick() }
        let cooked = (total - left) / 60
        if cooked > 0 { completions?.logCooked(key: ticketKey, minutes: cooked) }
        running = false
        finished = false
        endAt = nil
        stopTicking()
        cancelEndNotice()
        total = minutes * 60
        left = total
        Sounds.play(.undo)
    }

    func addMinutes(_ m: Int) {
        total += m * 60
        left += m * 60
        if let e = endAt { endAt = e.addingTimeInterval(Double(m * 60)) }
        if running { scheduleEndNotice() }
    }

    /// Another short round after time's up.
    func again(_ m: Int) {
        total = m * 60
        left = total
        finished = false
        start()
    }

    /// Clears a finished timer so the next one starts fresh.
    func reset() {
        guard !running else { return }
        finished = false
        total = minutes * 60
        left = total
    }

    private func startTicking() {
        stopTicking()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func stopTicking() {
        ticker?.invalidate()
        ticker = nil
    }

    private func tick() {
        guard running, let e = endAt else { return }
        let remaining = max(0, Int(ceil(e.timeIntervalSinceNow)))
        if remaining != left { left = remaining }
        if remaining == 0 { finish() }
    }

    private func finish() {
        running = false
        finished = true
        endAt = nil
        stopTicking()
        completions?.logCooked(key: ticketKey, minutes: total / 60)
        Sounds.play(.timer)
    }

    // A notification in case the window is closed or another app is in front.
    private static let noticeID = "cook-end"

    private func scheduleEndNotice() {
        guard let e = endAt else { return }
        let content = UNMutableNotificationContent()
        content.title = "Order up — time's up"
        let lead: String = ticketTitle.map { "“\($0)”: " } ?? ""
        content.body = lead + "\(total / 60) minutes cooked. Serve it, or take another round."
        content.sound = .default
        content.userInfo = ["tab": "cook"]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, e.timeIntervalSinceNow), repeats: false)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.noticeID])
        center.add(UNNotificationRequest(identifier: Self.noticeID, content: content, trigger: trigger))
    }

    private func cancelEndNotice() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.noticeID])
    }

    static func clock(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

/// The page Get cooking opens: just the timer.
struct CookView: View {
    @EnvironmentObject var cook: CookTimer
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @State private var customText = ""
    @State private var picking = false

    private let cream = Color(hex: 0xFBEFDF)
    private let orange = Color(hex: 0xF29F05)

    var body: some View {
        let cal = store.calendar
        let open = Rail.tickets(groups: engine.groups, completions: completions, config: store.config, cal: cal)
        let today = cal.startOfDay(for: Date())
        let cookedToday = completions.cookedMinutes(from: today, to: today.addingTimeInterval(86_400))

        VStack(spacing: 0) {
            HStack {
                Button { cook.showing = false } label: {
                    Text("← Back to the rail")
                        .font(Rail.cond(16, .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .overlay(Capsule().stroke(cream.opacity(0.3)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                Spacer()
                Text("COOKED TODAY " + Report.duration(cookedToday).uppercased())
                    .font(Rail.cond(14))
                    .tracking(1.6)
                    .opacity(0.6)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)

            Spacer(minLength: 10)

            Text(heading)
                .font(Rail.cond(17))
                .tracking(3.5)
                .foregroundStyle(orange)

            Button { picking.toggle() } label: {
                currentSlip(open: open)
            }
            .buttonStyle(.plain)
            .disabled(cook.running)
            .padding(.top, 10)
            .help(cook.running ? "Pause the timer to change the ticket" : "Change ticket")
            .accessibilityLabel("Ticket: " + (cook.ticketTitle ?? "Nothing in particular"))
            .popover(isPresented: $picking, arrowEdge: .bottom) {
                TicketPicker(open: open, selected: cook.ticketKey) { g in
                    cook.pick(key: g?.taskKey, title: g?.title)
                    if let g, !completions.isFired(g) { completions.toggleFire(g) }
                    picking = false
                }
                .environmentObject(store)
                .environmentObject(completions)
            }

            ZStack {
                Circle().stroke(cream.opacity(0.1), lineWidth: 14)
                Circle()
                    .trim(from: 0, to: cook.isIdle ? 0 : CGFloat(1 - Double(cook.left) / Double(max(cook.total, 1))))
                    .stroke(cook.finished ? Color(hex: 0x7BE0A8) : orange, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.5), value: cook.left)
                VStack(spacing: 4) {
                    Text(CookTimer.clock(cook.isIdle ? cook.total : cook.left))
                        .font(.system(size: 92, weight: .bold).width(.condensed).monospacedDigit())
                        .accessibilityLabel("Time left")
                    Text(stateLine)
                        .font(Rail.cond(18))
                        .tracking(2.5)
                        .opacity(0.7)
                }
            }
            .frame(width: 320, height: 320)
            .padding(.top, 20)

            if cook.isIdle { lengthControls.padding(.top, 24) }

            HStack(spacing: 12) { actions(open: open) }
                .padding(.top, 22)

            Text(hint)
                .font(.caption)
                .opacity(0.55)
                .padding(.top, 16)

            Spacer(minLength: 10)
        }
        .foregroundStyle(cream)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RadialGradient(colors: [Color(hex: 0x2B1E14), Color(hex: 0x15100C)], center: UnitPoint(x: 0.5, y: 0.3), startRadius: 0, endRadius: 700)
            .ignoresSafeArea())
        .onAppear { customText = "\(cook.minutes)" }
        .onChange(of: cook.minutes) { _, m in customText = "\(m)" }
    }

    /// The ticket you're cooking, drawn as a paper slip. Click it to pick another.
    func currentSlip(open: [DeadlineGroup]) -> some View {
        let stations = Stations.list(store.config)
        let g = cook.ticketKey.flatMap { key in engine.groups.first { $0.taskKey == key } }
        return HStack(spacing: 14) {
            if let g {
                TicketSlip(group: g, station: Rail.station(g, stations), steps: completions.steps(g),
                           cooked: completions.cookedMinutes(g.taskKey), cal: store.calendar, big: true)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text("FREE COOK").font(Rail.cond(14)).tracking(1.2).opacity(0.85)
                    Text("Nothing in particular").font(.system(size: 19, weight: .bold, design: .monospaced))
                    Text("Pick a ticket to log your time to it").font(.system(size: 12, design: .monospaced)).opacity(0.75)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(cream)
            }
            if !cook.running {
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .heavy))
                    .rotationEffect(.degrees(picking ? 180 : 0))
                    .frame(width: 28, height: 28)
                    .background(Color.black.opacity(0.1), in: Circle())
                    .foregroundStyle(g.map { Rail.station($0, stations).text } ?? cream)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.vertical, 11)
        .frame(width: 440)
        .background(g.map { Rail.station($0, stations).paper } ?? Color(hex: 0x2E231A))
        .overlay(alignment: .top) { Rectangle().fill(g.map { Rail.station($0, stations).ink } ?? orange).frame(height: 5) }
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .shadow(color: .black.opacity(0.45), radius: 12, y: 8)
        .rotationEffect(.degrees(-0.6))
        .contentShape(Rectangle())
    }

    var heading: String {
        if cook.finished { return "ORDER UP — TIME’S UP" }
        return cook.started ? "NOW COOKING" : "GET COOKING"
    }

    var stateLine: String {
        if cook.finished { return "TIME’S UP" }
        if cook.running { return "COOKING" }
        if cook.started { return "PAUSED" }
        return "\(cook.minutes) MINUTES"
    }

    var hint: String {
        if cook.finished { return "Logged to this ticket and to today's report." }
        if cook.running { return "Keeps running if you go back to the rail. A bell rings when time's up." }
        if cook.started { return "Reset logs the minutes you've cooked." }
        return "Starts at \(store.config.cookMinutes) minutes. Pick a preset or set any length from 1 to 240 minutes."
    }

    var lengthControls: some View {
        HStack(spacing: 10) {
            ForEach([25, 50, 90], id: \.self) { m in
                Button { cook.setLength(m) } label: {
                    Text("\(m) MIN")
                        .font(Rail.cond(17))
                        .tracking(1)
                        .padding(.horizontal, 16)
                        .frame(height: 32)
                        .foregroundStyle(cook.minutes == m ? Color(hex: 0x2A1A00) : cream)
                        .background(cook.minutes == m ? cream : Color.clear, in: Capsule())
                        .overlay(Capsule().stroke(cream.opacity(cook.minutes == m ? 1 : 0.35)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(cook.minutes == m ? .isSelected : [])
            }
            Rectangle().fill(cream.opacity(0.25)).frame(width: 1, height: 24).padding(.horizontal, 4)
            Button { cook.setLength(cook.minutes - 5) } label: { Image(systemName: "minus") }
                .buttonStyle(.plain)
                .frame(width: 32, height: 32)
                .overlay(Circle().stroke(cream.opacity(0.3)))
                .accessibilityLabel("5 minutes less")
            HStack(spacing: 4) {
                TextField("50", text: $customText)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 20, weight: .bold).width(.condensed).monospacedDigit())
                    .frame(width: 52, height: 32)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(cream.opacity(0.3)))
                    .onSubmit { if let m = Int(customText) { cook.setLength(m) } else { customText = "\(cook.minutes)" } }
                    .accessibilityLabel("Minutes")
                Text("MIN").font(Rail.cond(16)).tracking(1)
            }
            Button { cook.setLength(cook.minutes + 5) } label: { Image(systemName: "plus") }
                .buttonStyle(.plain)
                .frame(width: 32, height: 32)
                .overlay(Circle().stroke(cream.opacity(0.3)))
                .accessibilityLabel("5 minutes more")
        }
    }

    @ViewBuilder
    func actions(open: [DeadlineGroup]) -> some View {
        if cook.finished {
            if let key = cook.ticketKey, let g = engine.groups.first(where: { $0.taskKey == key }), !completions.isDone(g) {
                bigButton("SERVE TICKET ✓", primary: true) {
                    completions.toggle(g, cal: store.calendar)
                    cook.reset()
                    cook.showing = false
                }
            }
            bigButton("ANOTHER 10 MIN", primary: cook.ticketKey == nil) { cook.again(10) }
            bigButton("BACK TO RAIL", primary: false) {
                cook.reset()
                cook.showing = false
            }
        } else if cook.running {
            bigButton("PAUSE", primary: true) { cook.pause() }
            bigButton("+5 MIN", primary: false) { cook.addMinutes(5) }
            bigButton("STOP", primary: false) { cook.stop() }
        } else if cook.started {
            bigButton("RESUME", primary: true) { cook.start() }
            bigButton("RESET", primary: false) { cook.stop() }
        } else {
            bigButton("START COOKING", primary: true) {
                if let m = Int(customText), m != cook.minutes { cook.setLength(m) }
                cook.start()
            }
        }
    }

    func bigButton(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Rail.cond(20))
                .tracking(2)
                .frame(minWidth: 150)
                .padding(.horizontal, 20)
                .frame(height: 46)
                .foregroundStyle(primary ? Color(hex: 0x2A1A00) : cream)
                .background(primary ? orange : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(primary ? orange : cream.opacity(0.4), lineWidth: 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A ticket as a small paper slip: number, station, course, title and its due badge.
struct TicketSlip: View {
    let group: DeadlineGroup
    let station: StationDef
    let steps: [TicketStep]
    let cooked: Int
    let cal: Calendar
    var big = false

    var body: some View {
        let due = group.due(cal: cal)
        let now = Date()
        let late = due < now
        let hours = abs(due.timeIntervalSince(now)) / 3600
        let span: String = Rail.span(hours: hours)
        let cookedText: String? = cooked > 0 ? "Cooked " + Report.duration(cooked) : nil
        let doneSteps: Int = steps.filter { $0.done }.count
        let stepText: String? = steps.isEmpty ? nil : "\(doneSteps)/\(steps.count) steps"
        let meta: String = metaLine(cookedText, stepText)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: big ? 3 : 2) {
                Text(metaLine(Rail.number(group), station.name.uppercased(), group.course))
                    .font(Rail.cond(big ? 14 : 13))
                    .tracking(1)
                    .opacity(0.8)
                    .lineLimit(1)
                Text(group.title)
                    .font(.system(size: big ? 19 : 15, weight: .bold, design: .monospaced))
                    .lineLimit(big ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: true)
                if !meta.isEmpty {
                    Text(meta).font(.system(size: big ? 12 : 11, design: .monospaced)).opacity(0.75)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(late ? "LATE " + span : "DUE " + span)
                .font(Rail.cond(big ? 14 : 13))
                .tracking(0.6)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Rail.ageColor(late: late, hours: due.timeIntervalSince(now) / 3600), in: RoundedRectangle(cornerRadius: 3))
                .foregroundStyle(.white)
        }
        .foregroundStyle(station.text)
    }
}

/// The list that opens from the timer's ticket slip: your tickets grouped like the rail.
struct TicketPicker: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    let open: [DeadlineGroup]
    let selected: String?
    let pick: (DeadlineGroup?) -> Void

    private let cream = Color(hex: 0xFBEFDF)
    private let orange = Color(hex: 0xF29F05)

    var body: some View {
        let cal = store.calendar
        let now = Date()
        let stations = Stations.list(store.config)
        let onFire = open.filter { completions.isFired($0) }
        let missed = open.filter { !completions.isFired($0) && $0.due(cal: cal) < now }
        let upNext = open.filter { !completions.isFired($0) && $0.due(cal: cal) >= now }

        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Button { pick(nil) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "flame.fill")
                            .foregroundStyle(orange)
                            .frame(width: 30, height: 30)
                            .background(orange.opacity(0.18), in: Circle())
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Nothing in particular").font(.callout.bold())
                            Text("Just focus. The time still counts toward today's report.").font(.caption).opacity(0.6)
                        }
                        Spacer()
                        if selected == nil { Image(systemName: "checkmark").foregroundStyle(orange).font(.body.bold()) }
                    }
                    .padding(10)
                    .background(cream.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected == nil ? orange : Color.clear, lineWidth: 2))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(cream)

                group("ON THE FIRE", orange, onFire, stations, cal)
                group("UP NEXT", cream.opacity(0.7), upNext, stations, cal)
                group("MISSED", Color(hex: 0xFF8A80), missed, stations, cal)
            }
            .padding(12)
        }
        .frame(width: 500, height: min(420, CGFloat(90 + open.count * 66)))
        .background(Color(hex: 0x22180F))
    }

    @ViewBuilder
    func group(_ label: String, _ color: Color, _ list: [DeadlineGroup], _ stations: [StationDef], _ cal: Calendar) -> some View {
        if !list.isEmpty {
            HStack(spacing: 6) {
                Text(label)
                Text("\(list.count)").opacity(0.6)
            }
            .font(Rail.cond(13))
            .tracking(2)
            .foregroundStyle(color)
            .padding(.top, 8)
            .padding(.leading, 4)
            ForEach(list) { g in
                let st = Rail.station(g, stations)
                let on = selected == g.taskKey
                Button { pick(g) } label: {
                    HStack(spacing: 10) {
                        TicketSlip(group: g, station: st, steps: completions.steps(g), cooked: completions.cookedMinutes(g.taskKey), cal: cal)
                        if on {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .heavy))
                                .foregroundStyle(Color(hex: 0x2A1A00))
                                .frame(width: 22, height: 22)
                                .background(orange, in: Circle())
                        }
                    }
                    .padding(.vertical, 9)
                    .padding(.horizontal, 12)
                    .background(st.paper)
                    .overlay(alignment: .leading) { Rectangle().fill(st.ink).frame(width: 6) }
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(on ? orange : Color.clear, lineWidth: 2))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
