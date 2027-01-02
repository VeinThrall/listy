import SwiftUI
import UserNotifications

// MARK: - The Get cooking focus timer

/// The time that's left on the focus timer, by itself: it changes every second, and only what shows it is drawn again then.
/// (Everything else about the timer is in CookTimer, and changes when you press something.)
@MainActor
final class CookSeconds: ObservableObject {
    @Published fileprivate(set) var left: Int

    fileprivate init(_ left: Int) { self.left = left }
}

/// The time that's left, counting down.
struct TimeLeft: View {
    @ObservedObject var seconds: CookSeconds

    var body: some View { Text(CookTimer.clock(seconds.left)).monospacedDigit() }
}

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
    private(set) var left: Int {
        get { seconds.left }
        set { seconds.left = newValue }
    }
    let seconds: CookSeconds
    @Published private(set) var running = false
    @Published private(set) var finished = false
    @Published var showing = false

    private var endAt: Date?
    private var ticker: Timer?
    weak var completions: CompletionStore? {
        didSet {
            // However a task is finished, its timer stops first: its minutes print on the receipt, and no notice says
            // "Mark it done" about it later.
            completions?.finishing = { [weak self] key in
                guard let self, self.ticketKey == key else { return }
                self.putAway()
                // (The next round isn't for a task that's done.)
                self.pick(key: nil, title: nil)
            }
        }
    }
    /// What time it is. (The tests move it along by hand.)
    var now: () -> Date = { Date() }

    init(minutes: Int = 50) {
        let m = max(1, min(240, minutes))
        self.minutes = m
        total = m * 60
        seconds = CookSeconds(m * 60)
    }

    var started: Bool { running || (left < total && !finished) }
    var isIdle: Bool { !started && !finished }

    /// Opens the timer page, for this ticket or for none. A timer that's already going keeps its ticket.
    func open(for g: DeadlineGroup?) {
        if isIdle { pick(key: g?.taskKey, title: g?.title) }
        showing = true
    }

    func pick(key: String?, title: String?) {
        guard !running else { return }
        // Paused, and on to another ticket: the minutes so far are the old one's, and the new one gets the time that's left.
        // (Started on nothing, it's for the ticket you pick now, minutes so far included.)
        if started, let old = ticketKey, old != key {
            let cooked = (total - left) / 60
            completions?.logCooked(key: old, minutes: cooked)
            total -= cooked * 60
        }
        ticketKey = key
        ticketTitle = title
    }

    /// The task it's on goes by another key now (a repeating one that moved to another day).
    func follow(_ old: String, to new: String) {
        guard ticketKey == old, old != new else { return }
        ticketKey = new
        // (The notice for when the time is up has the key in it.)
        if running { scheduleEndNotice() }
    }

    /// The task it's on has another title now.
    func rename(_ key: String, to title: String) {
        guard ticketKey == key, ticketTitle != title else { return }
        ticketTitle = title
        // (The notice for when the time is up has the title in it.)
        if running { scheduleEndNotice() }
    }

    /// Starts on a task straight away, wherever you pressed it (nil: on nothing in particular). A timer that's going for
    /// something else makes way: its minutes are kept first.
    func begin(key: String?, title: String?) {
        if ticketKey != key || !started {
            putAway()
            pick(key: key, title: title)
        }
        // (On this task already, it goes on if it was paused.)
        start()
    }

    func setLength(_ m: Int) {
        guard !running else { return }
        minutes = max(1, min(240, m))
        total = minutes * 60
        left = total
        finished = false
    }

    /// Starts, or goes on after a pause. When the time is up it's another round, as long as the one you chose.
    func start() {
        guard !running else { return }
        if finished && left == 0 { reset() }
        guard left > 0 else { return }
        finished = false
        running = true
        endAt = now().addingTimeInterval(Double(left))
        Sounds.play(.timerStart)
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
        putAway()
        Sounds.play(.undo)
    }

    /// Keeps the minutes so far, and sets the clock back to where it starts.
    func putAway() {
        if running { tick() }
        // (When the time ran out they were kept already.)
        let cooked = finished ? 0 : (total - left) / 60
        if cooked > 0 { completions?.logCooked(key: ticketKey, minutes: cooked) }
        running = false
        finished = false
        endAt = nil
        stopTicking()
        cancelEndNotice()
        total = minutes * 60
        left = total
    }

    /// Everything you saved was deleted: the timer stops, and nothing of its task is kept.
    func forget() {
        running = false
        total = left
        ticketKey = nil
        ticketTitle = nil
        putAway()
    }

    func addMinutes(_ m: Int) {
        total += m * 60
        left += m * 60
        if let e = endAt { endAt = e.addingTimeInterval(Double(m * 60)) }
        if running { scheduleEndNotice() }
    }

    /// Another short round after time's up. (Or instead of what's left of this one.)
    func again(_ m: Int) {
        if started { putAway() }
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

    /// Once a second, just as the clock changes.
    private func startTicking() {
        stopTicking()
        let left: TimeInterval = endAt.map { $0.timeIntervalSince(now()) } ?? 0
        let t = Timer(fire: Date().addingTimeInterval(Self.untilNextSecond(left)), interval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.03
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    /// How long until the clock shows one second less, with this much time left (a hair more, so it has changed).
    nonisolated static func untilNextSecond(_ left: TimeInterval) -> TimeInterval {
        max(0, left - (left.rounded(.up) - 1)) + 0.02
    }

    private func stopTicking() {
        ticker?.invalidate()
        ticker = nil
    }

    /// Works out what's left. (The tests do this by hand.)
    func tick() {
        guard running, let e = endAt else { return }
        let remaining = max(0, Int(ceil(e.timeIntervalSince(now()))))
        if remaining > left + 1 {
            // The Mac's clock was set back: there's as long to go as there was.
            endAt = now().addingTimeInterval(Double(left))
            return
        }
        if remaining != left { left = remaining }
        if remaining == 0 { finish() }
    }

    private func finish() {
        running = false
        finished = true
        endAt = nil
        stopTicking()
        completions?.logCooked(key: ticketKey, minutes: total / 60)
        Sounds.play(.timerDone)
    }

    // A notice for when the time is up, because you're nearly always in another app then.
    private func scheduleEndNotice() {
        guard let e = endAt, let center = Notice.center else { return }
        let content = UNMutableNotificationContent()
        content.title = "Time's up"
        let lead: String = ticketTitle.map { "“\($0)”: " } ?? ""
        content.body = lead + Self.words(total / 60) + " of focus. Mark it done, or take another round."
        content.sound = .default
        // Its buttons: Done (when it's for a task), and ten minutes more.
        content.categoryIdentifier = ticketKey == nil ? Notice.round : Notice.taskRound
        var info: [String: String] = ["tab": "cook"]
        if let ticketKey { info["task"] = ticketKey }
        content.userInfo = info
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, e.timeIntervalSince(now())), repeats: false)
        center.removePendingNotificationRequests(withIdentifiers: [Notice.timeUp])
        center.add(UNNotificationRequest(identifier: Notice.timeUp, content: content, trigger: trigger))
    }

    private func cancelEndNotice() {
        Notice.center?.removePendingNotificationRequests(withIdentifiers: [Notice.timeUp])
    }

    /// "50 minutes", "1 minute".
    nonisolated static func words(_ minutes: Int) -> String { minutes == 1 ? "1 minute" : "\(minutes) minutes" }

    static func clock(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

/// The timer where you are: how long is left, pause, five minutes more, stop. It's on a task's card, in its details and on
/// the menu bar's ticket, and there's nothing of it while no timer is going.
struct TimerStrip: View {
    @ObservedObject var cook: CookTimer
    /// Only the timer on this task. Nil: whichever is going, with the name of its task.
    var key: String? = nil
    @Environment(\.onPaper) private var onPaper
    @Environment(\.railLook) private var look

    /// Whether there's a timer to show for this task (or for any, with nil).
    nonisolated static func shows(_ key: String?, ticket: String?, going: Bool) -> Bool {
        going && (key == nil || key == ticket)
    }

    var body: some View {
        if Self.shows(key, ticket: cook.ticketKey, going: cook.started || cook.finished) {
            VStack(alignment: .leading, spacing: 9) {
                if onPaper { TicketRule() }
                HStack(spacing: onPaper ? 7 : Space.s) {
                    clock
                    Spacer(minLength: 0)
                    knobs
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Focus timer")
        }
    }

    private var tint: Color { onPaper ? look.ticket.soon : Theme.soon }

    private var clock: some View {
        HStack(spacing: 7) {
            Symbol(cook.finished ? "bell.fill" : (cook.running ? "timer" : "pause.fill"))
                .font(.system(size: 13, weight: .semibold))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Group { if cook.finished { Text("Time's up") } else { TimeLeft(seconds: cook.seconds) } }
                    .font(onPaper ? look.ticket.font(17, weight: .bold) : .system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                if key == nil, let title = cook.ticketTitle {
                    Text(title)
                        .font(onPaper ? look.ticket.font(9.5) : .caption)
                        .foregroundStyle(onPaper ? look.ticket.print.opacity(0.65) : Theme.quiet)
                        .lineLimit(1)
                }
            }
        }
        .foregroundStyle(tint)
    }

    @ViewBuilder private var knobs: some View {
        if cook.finished {
            ToolButton(text: "+10", name: "10 more minutes") { cook.again(10) }
            ToolButton(symbol: "xmark", name: "Put the timer away") { cook.reset() }
        } else {
            ToolButton(symbol: cook.running ? "pause.fill" : "play.fill", name: cook.running ? "Pause" : "Go on", tint: tint) {
                if cook.running { cook.pause() } else { cook.start() }
            }
            ToolButton(text: "+5", name: "5 more minutes") { cook.addMinutes(5) }
            ToolButton(symbol: "stop.fill", name: "Stop, and keep the minutes so far") { cook.stop() }
        }
    }
}

/// The page Get cooking opens: just the timer, the ticket on the stove, and round buttons.
struct CookView: View {
    @EnvironmentObject var cook: CookTimer
    /// (For its clock: how long there's left until the ticket is due.)
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @State private var picking = false

    private let cream = Color(hex: 0xFBEFDF)
    private let orange = Color(hex: 0xF29F05)

    var body: some View {
        let cal = store.calendar
        let open = Rail.tickets(groups: engine.groups, completions: completions, config: store.config, cal: cal)
            + engine.anytime.filter { !completions.isDone($0) && !completions.isParked($0) }
        let cookedToday = completions.cookedMinutes(on: Date(), cal: cal)

        VStack(spacing: 0) {
            HStack {
                CookButton(symbol: "chevron.left", name: cook.running ? "Back. The timer keeps running." : "Back", size: 36) {
                    // (With the list of tickets up, Esc puts that away first.)
                    if picking { picking = false } else { cook.showing = false }
                }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if cookedToday > 0 {
                    Label(Report.duration(cookedToday), systemImage: "frying.pan.fill")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(orange)
                        .help("Focused today")
                        .accessibilityLabel("Focused today: " + Report.duration(cookedToday))
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)

            Spacer(minLength: 10)

            // (Not disabled while it runs: that would grey the ticket out, and it's what you're working on.)
            Button { if !cook.running { picking.toggle() } } label: {
                currentSlip(open: open)
            }
            .buttonStyle(.plain)
            .help(cook.running ? "Pause the timer to change the ticket" : "Change ticket")
            .accessibilityLabel("Ticket: " + (cook.ticketTitle ?? "None"))
            .popover(isPresented: $picking, arrowEdge: .bottom) {
                TicketPicker(open: open, selected: cook.ticketKey) { g in
                    cook.pick(key: g?.taskKey, title: g?.title)
                    if let g, !completions.isFired(g) { completions.toggleFire(g) }
                    picking = false
                }
                .environmentObject(store)
                .environmentObject(completions)
            }

            CookDial(cook: cook, seconds: cook.seconds)
                .padding(.top, 26)

            if cook.isIdle { lengthControls.padding(.top, 24) }

            HStack(spacing: 18) { actions }
                .padding(.top, 26)

            Spacer(minLength: 20)
        }
        .foregroundStyle(cream)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RadialGradient(colors: [Color(hex: 0x2B1E14), Color(hex: 0x15100C)], center: UnitPoint(x: 0.5, y: 0.3), startRadius: 0, endRadius: 700)
            .ignoresSafeArea())
        // The timer starts at the length you used last.
        .onChange(of: cook.minutes) { _, m in if store.config.cookMinutes != m { store.config.cookMinutes = m } }
    }

    /// The ticket you're cooking, drawn as a paper slip. Click it to pick another.
    func currentSlip(open: [DeadlineGroup]) -> some View {
        let stations = Stations.list(store.config)
        let g = cook.ticketKey.flatMap { key in (engine.groups + engine.anytime).first { $0.taskKey == key } }
        return HStack(spacing: 14) {
            if let g {
                TicketSlip(group: g, station: Rail.station(g, stations), steps: completions.steps(g),
                           cooked: completions.cookedMinutes(g.taskKey), cal: store.calendar, now: Date(), big: true)
            } else {
                Text("Pick a ticket")
                    .font(.system(size: 17, weight: .semibold))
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
        .frame(width: g == nil ? 220 : 440)
        .background(g.map { Rail.station($0, stations).paper } ?? Color(hex: 0x2E231A))
        .overlay(alignment: .top) { Rectangle().fill(g.map { Rail.station($0, stations).ink } ?? orange).frame(height: 5) }
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .shadow(color: .black.opacity(0.45), radius: 12, y: 8)
        .rotationEffect(.degrees(-0.6))
        .contentShape(Rectangle())
    }

    /// Less, three usual lengths, more.
    var lengthControls: some View {
        HStack(spacing: 10) {
            CookButton(symbol: "minus", name: "5 minutes less", size: 32) { cook.setLength(cook.minutes - 5) }
            ForEach([25, 50, 90], id: \.self) { m in
                let on = cook.minutes == m
                Button { cook.setLength(m) } label: {
                    Text("\(m)")
                        .font(.system(size: 14, weight: .semibold).monospacedDigit())
                        .frame(width: 48, height: 32)
                        .foregroundStyle(on ? Color(hex: 0x2A1A00) : cream)
                        .background(on ? cream : cream.opacity(0.08), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("\(m) minutes")
                .accessibilityLabel("\(m) minutes")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            CookButton(symbol: "plus", name: "5 minutes more", size: 32) { cook.setLength(cook.minutes + 5) }
        }
    }

    @ViewBuilder var actions: some View {
        if cook.finished {
            if let key = cook.ticketKey, let g = (engine.groups + engine.anytime).first(where: { $0.taskKey == key }), !completions.isDone(g) {
                CookButton(symbol: "checkmark", name: "Done", primary: true) {
                    completions.toggle(g, cal: store.calendar, spike: AppModel.shared.hasRail)
                    cook.reset()
                    cook.showing = false
                }
            }
            CookButton(text: "+10", name: "10 more minutes", size: 48) { cook.again(10) }
            CookButton(symbol: "xmark", name: "Close", size: 48) {
                cook.reset()
                cook.showing = false
            }
        } else if cook.running {
            CookButton(text: "+5", name: "5 more minutes", size: 48) { cook.addMinutes(5) }
            CookButton(symbol: "pause.fill", name: "Pause", primary: true) { cook.pause() }
            CookButton(symbol: "stop.fill", name: "Stop, and log the minutes so far", size: 48) { cook.stop() }
        } else if cook.started {
            CookButton(symbol: "play.fill", name: "Resume", primary: true) { cook.start() }
            CookButton(symbol: "stop.fill", name: "Stop, and log the minutes so far", size: 48) { cook.stop() }
        } else {
            CookButton(symbol: "play.fill", name: "Start", primary: true) { cook.start() }
        }
    }
}

/// The ring, and the clock in the middle of it: all of the timer's page that changes every second.
struct CookDial: View {
    @ObservedObject var cook: CookTimer
    @ObservedObject var seconds: CookSeconds

    private let cream = Color(hex: 0xFBEFDF)
    private let orange = Color(hex: 0xF29F05)

    /// Whether the ring glides from one second to the next. On a longer timer that's a point or less: nobody sees it, and it
    /// would keep your Mac drawing half of the time.
    nonisolated static func glides(_ total: Int) -> Bool { total <= 600 }

    var body: some View {
        let tint = cook.finished ? Color(hex: 0x7BE0A8) : orange
        let time = CookTimer.clock(cook.isIdle ? cook.total : seconds.left)
        ZStack {
            Circle().stroke(cream.opacity(0.1), lineWidth: 14)
            Circle()
                .trim(from: 0, to: cook.isIdle ? 0 : CGFloat(1 - Double(seconds.left) / Double(max(cook.total, 1))))
                .stroke(tint, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // (It always glides when you start over, or make it longer.)
                .animation(.linear(duration: 0.5), value: [cook.total, cook.isIdle ? 1 : 0, cook.finished ? 1 : 0])
                .animation(Self.glides(cook.total) ? .linear(duration: 0.5) : nil, value: seconds.left)
            VStack(spacing: 4) {
                Text(time)
                    .font(.system(size: 84, weight: .light, design: .rounded).monospacedDigit())
                    .accessibilityLabel("Time left")
                    .accessibilityValue(time)
                if let stateLine {
                    Text(stateLine)
                        .font(.system(size: 14, weight: .semibold))
                        .tracking(1.5)
                        .foregroundStyle(tint)
                }
            }
        }
        .frame(width: 320, height: 320)
    }

    /// Only when the clock alone doesn't say it.
    private var stateLine: String? {
        if cook.finished { return "ORDER UP" }
        return cook.started && !cook.running ? "PAUSED" : nil
    }
}

/// A round knob on the timer's page. Its name shows when you point at it.
struct CookButton: View {
    var symbol: String?
    var text: String?
    let name: String
    var primary = false
    var size: CGFloat = 68
    let action: () -> Void
    @State private var hovering = false

    private let cream = Color(hex: 0xFBEFDF)
    private let orange = Color(hex: 0xF29F05)

    var body: some View {
        Button(action: action) {
            Group {
                if let symbol {
                    Symbol(symbol).font(.system(size: size * 0.36, weight: .bold))
                } else {
                    Text(text ?? "").font(.system(size: size * 0.32, weight: .bold, design: .rounded))
                }
            }
            .frame(width: size, height: size)
            .foregroundStyle(primary ? Color(hex: 0x2A1A00) : cream)
            .background(primary ? orange : cream.opacity(hovering ? 0.18 : 0.1), in: Circle())
            .brightness(primary && hovering ? 0.05 : 0)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .named(name)
    }
}

/// A ticket as a small paper slip: number, station, course, title and its due badge.
struct TicketSlip: View {
    let group: DeadlineGroup
    let station: StationDef
    let steps: [TicketStep]
    let cooked: Int
    let cal: Calendar
    let now: Date
    var big = false

    var body: some View {
        let due = group.due(cal: cal)
        let late = due < now && !group.undated
        let hours = abs(due.timeIntervalSince(now)) / 3600
        let span: String = Rail.span(hours: hours)
        let badge: String = group.undated ? "ANYTIME" : (late ? "LATE " : "DUE ") + span
        let cookedText: String? = cooked > 0 ? "Focused " + Report.duration(cooked) : nil
        let doneSteps: Int = steps.filter { $0.done }.count
        let stepText: String? = steps.isEmpty ? nil : "\(doneSteps)/\(steps.count) steps"
        let meta: String = metaLine(cookedText, stepText)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: big ? 3 : 2) {
                Text(metaLine(Rail.number(PaperTone.seed(group.taskKey)), station.name.uppercased(), group.course))
                    .font(.system(size: (big ? 14 : 13) * 0.8, weight: .semibold))
                    .tracking(1)
                    .opacity(0.8)
                    .lineLimit(1)
                Text(group.title)
                    .font(.system(size: big ? 18 : 14, weight: .semibold))
                    .lineLimit(big ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: true)
                if !meta.isEmpty {
                    Text(meta).font(.system(size: big ? 12 : 11)).opacity(0.7)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(badge)
                .font(.system(size: (big ? 14 : 13) * 0.8, weight: .semibold))
                .tracking(0.6)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Rail.ageColor(late: late, hours: group.undated ? 1000 : due.timeIntervalSince(now) / 3600), in: RoundedRectangle(cornerRadius: 3))
                .foregroundStyle(.white)
        }
        .foregroundStyle(station.text)
    }
}

/// The list that opens from the timer's ticket slip: your tickets grouped like the rail, the ones with no due date last.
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
        let waiting = open.filter { !completions.isFired($0) }
        let missed = waiting.filter { !$0.undated && $0.due(cal: cal) < now }
        let upNext = waiting.filter { !$0.undated && $0.due(cal: cal) >= now }
        let anytime = waiting.filter(\.undated)

        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Button { pick(nil) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "scope")
                            .foregroundStyle(orange)
                            .frame(width: 30, height: 30)
                            .background(orange.opacity(0.18), in: Circle())
                        Text("No ticket, just focus").font(.callout.bold())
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

                group("COOKING", orange, onFire, stations, cal)
                group("NEXT", cream.opacity(0.7), upNext, stations, cal)
                group("MISSED", Color(hex: 0xFF8A80), missed, stations, cal)
                group("NO DUE DATE", cream.opacity(0.7), anytime, stations, cal)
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
            .font(.system(size: (13) * 0.8, weight: .semibold))
            .tracking(2)
            .foregroundStyle(color)
            .padding(.top, 8)
            .padding(.leading, 4)
            ForEach(list) { g in
                let st = Rail.station(g, stations)
                let on = selected == g.taskKey
                Button { pick(g) } label: {
                    HStack(spacing: 10) {
                        TicketSlip(group: g, station: st, steps: completions.steps(g), cooked: completions.cookedMinutes(g.taskKey), cal: cal, now: Date())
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
