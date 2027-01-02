import SwiftUI
import AppKit

// The rail on your desktop: every task a ticket, on one to four rails that hang under each other. Pull an end to make them
// longer, the cord to hang another, the grip to move it all. Done sends a ticket flying onto the spike.

// MARK: - What it remembers while it's drawn

/// Where each ticket hangs in its window, for the moment it flies off. (Not published: nothing is redrawn for it.)
@MainActor
private final class TicketSpots {
    var frames: [String: CGRect] = [:]
}

/// Which tickets were on the rail already. One that wasn't is printed onto it; one that only moves to another rail isn't.
@MainActor
private final class RailArrivals {
    var known: Set<String> = []
}

/// How far down the tickets hang in their window, for keeping the lowest of them on the screen. (Not published either.)
@MainActor
private final class RailReach {
    /// Where each ticket ends, on each rail.
    var ends: [Int: [String: CGFloat]] = [:]
    /// The end of the lowest one, when that was last looked at.
    var down: CGFloat = 0
    /// It has only just been hung.
    var new = true
    /// How often something changed. (It's looked at once that stops.)
    var turn = 0
}

// MARK: - The rail

struct DeskRailView: View {
    let window: WindowRef
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var kitchen: Kitchen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.roomLight) private var light

    /// How many rails hang under each other.
    @State private var rows = DeskPlaces.shared.railRows
    /// Tickets on their way to the spike.
    @State private var leaving: Set<String> = []
    /// Places that stay free for a moment after that: with the others closing up at once, a quick second tick would land on
    /// the wrong ticket.
    @StateObject private var places = TickedLines()
    /// The ticket the line was last sent to. (With its turn: it can be sent to the same one again, after you swiped it away.)
    @State private var target: Target?
    private struct Target: Equatable {
        let id: String
        let turn: Int
    }
    @State private var line = RailLine()
    /// A blank ticket to write a new task on.
    @State private var writing = false
    /// The pointer is somewhere on it.
    @State private var near = false
    @State private var spots = TicketSpots()
    @State private var arrivals = RailArrivals()
    @State private var reach = RailReach()
    /// It's going up by itself: a click now would be meant for what was there before.
    @State private var rising = false
    /// Moves the rail and swings the hanging tickets, like paper on a moving line. (Only the swing redraws while
    /// you move it; the tickets themselves don't.)
    @State private var carrier = PaperCarrier(paper: CGSize(width: TicketView.width, height: 300), room: CGSize(width: 200, height: 200), lean: 4.6, curl: 0)
    /// Pulls its ends.
    @StateObject private var puller = RailPuller()
    /// How many whole tickets show at the length you've pulled it to.
    @State private var fits = 4
    /// Whether it's in your hand. (It goes back to false even if the drag is cut short.)
    @GestureState private var dragging = false

    var body: some View {
        let tickets = DeskWindows.railGroups(kitchen: kitchen, config: store.config)
        let all = places.hung(tickets)
        let hung = RailStretch.hung(all, rows: rows, per: fits)
        rails(hung, empty: all.isEmpty)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .topLeading) { blank }
        .environment(\.railPlace, .desk)
        .onHover { h in withAnimation(.easeOut(duration: 0.14)) { near = h } }
        // (A whole number, so pulling the rail only redraws it when one more ticket fits.)
        .onGeometryChange(for: Int.self) { proxy in RailStretch.fits(proxy.size.width) } action: { n in fits = n }
        .onReceive(NotificationCenter.default.publisher(for: .listyDemoStretch)) { _ in
            if engine.demo, let w = window.window { puller.demo(window: w, carrier: carrier) }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: all.map(\.id))
        .onAppear {
            arrivals.known = Set(tickets.map(\.id))
            // (Read again: with another look or other colors all of this starts over, from the number there was when the rail
            // came up. And fewer may fit on this screen than on the one you hung them on.)
            rows = min(DeskPlaces.shared.railRows, RailStretch.most(on: screen))
        }
        // A ticket that arrives prints. With the printer's sound when you put it there (a new one, or Undo): nobody wants to
        // hear a printer at midnight, or when a calendar is read again.
        .onChange(of: tickets.map(\.id)) { old, new in
            if !Set(new).subtracting(old).isEmpty, Sounds.broughtByYou() { Sounds.play(.printLine) }
            arrivals.known = Set(new)
        }
        .onReceive(NotificationCenter.default.publisher(for: .listyNewTicket)) { _ in write() }
        .onReceive(NotificationCenter.default.publisher(for: .listyRailRows)) { notice in
            if let n = notice.userInfo?["rows"] as? Int { rows = n }
            // (It's on another screen, or on the same one with less room.)
            reach.new = true
            look(after: 0.3)
        }
        .onReceive(NotificationCenter.default.publisher(for: .listyDemoFinish)) { _ in
            if engine.demo, store.config.deskView == .rail, let g = tickets.first { serve(g, cal: store.calendar) }
        }
        // Click anywhere else and what you wrote on a ticket is kept.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { notice in
            if window.sent(notice) { NotificationCenter.default.post(name: .listyStopWriting, object: nil) }
        }
    }

    /// Between the tickets of one rail and the next rail.
    private static let between: CGFloat = 10

    /// All of them, one under the other.
    private func rails(_ hung: [[DeadlineGroup]], empty: Bool) -> some View {
        VStack(alignment: .leading, spacing: Self.between) {
            ForEach(0..<rows, id: \.self) { row in
                rail(row, hung[row], empty: empty)
                    // The rails above are in front, so a new one drops out from behind.
                    .zIndex(Double(rows - row))
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
    }

    // MARK: One rail

    /// A rail with its tickets. The last one holds whatever doesn't fit on the others, and slides.
    private func rail(_ row: Int, _ tickets: [DeadlineGroup], empty: Bool) -> some View {
        let last = row == rows - 1
        return VStack(spacing: 0) {
            bar(first: row == 0)
            if empty && row == 0 {
                clean
            } else if tickets.isEmpty {
                // An empty rail, waiting for more.
                Color.clear.frame(height: 44)
            } else if last {
                sliding(tickets, on: row)
            } else {
                still(tickets, on: row)
            }
        }
        // In front of the tickets, so all of the bar can be caught, and the whole of an end.
        .overlay(alignment: .top) { grasp(first: row == 0) }
        .overlay(alignment: .top) { ends(tickets, first: row == 0, last: last) }
        .overlay(alignment: .topTrailing) { if last && most > 1 { cord.padding(.top, 33).padding(.trailing, 3) } }
        .background { if !last { ties } }
    }

    /// The bar, with a grip plate near the middle of the first one. (Only what you see: `grasp` is what you hold.)
    private func bar(first: Bool) -> some View {
        RailBar(inset: 12, brackets: false)
            .padding(.vertical, 10)
            .overlay { if first { RailGripPlate().offset(x: beside, y: -1.5) } }
    }

    /// Where the grip plate is. (With an odd number of tickets the middle one's clip is in the middle, so it sits in the gap
    /// beside it.)
    private var beside: CGFloat {
        guard fits % 2 == 1 else { return 0 }
        return fits == 1 ? 62 : (TicketView.width + RailStretch.gap) / 2
    }

    /// Hold the bar anywhere and drag to move the rail. It lies in front of the tickets: they hang in a line that slides, and
    /// that line reaches up over the bar and took every press on it. (Not so far down that it covers anything on a ticket.)
    private func grasp(first: Bool) -> some View {
        Color.black.opacity(0.01)
            .frame(height: RailStretch.grasp)
            // (Under the grip plate's, which comes up at once.)
            .help("Drag to move the rail")
            .overlay(alignment: .top) {
                if first {
                    Color.clear.frame(width: 32, height: 20)
                        .contentShape(Rectangle())
                        .accessibilityElement()
                        .instantName("Drag to move the rail")
                        .offset(x: beside, y: 6.5)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .updating($dragging) { _, down, _ in down = true }
                    .onChanged { _ in carry() }
                    .onEnded { _ in putDown() }
            )
            .onChange(of: dragging) { _, down in if !down { putDown() } }
            .contextMenu { menu }
    }

    /// What ties a rail to the next one below.
    private var ties: some View {
        HStack {
            RailTie()
            Spacer(minLength: 0)
            RailTie()
        }
        .padding(.horizontal, 15)
        .padding(.top, 30)
        .padding(.bottom, -Self.between - 4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var cord: some View {
        RailCord(rows: rows, most: most, hang: hang)
    }

    @ViewBuilder private var menu: some View {
        Button(action: write) { Label("New task", systemImage: "plus") }
        Button { hang(rows + 1) } label: { Label("Another rail", systemImage: "rectangle.stack.badge.plus") }
            .disabled(rows >= most)
        if rows > 1 {
            Button { hang(rows - 1) } label: { Label("One rail fewer", systemImage: "rectangle.stack.badge.minus") }
        }
        Button { AppModel.shared.show(.orders) } label: { Label("Open Listy", systemImage: "macwindow") }
        Divider()
        DeskSettingsMenu()
    }

    /// The ends you pull to make the rail longer or shorter. On the first rail a knob for a new task; on the last, when
    /// there are more tickets than fit, two that slide them along.
    private func ends(_ tickets: [DeadlineGroup], first: Bool, last: Bool) -> some View {
        HStack(spacing: 5) {
            RailCap(end: .left, window: window, puller: puller, carrier: carrier)
            if first { RailKnob(symbol: "plus", help: "New task", action: write) }
            Spacer(minLength: 0)
            if last && tickets.count > fits {
                RailKnob(symbol: "chevron.left", help: "Back") { slide(-1, tickets) }
                RailKnob(symbol: "chevron.right", help: "More tickets") { slide(1, tickets) }
            }
            RailCap(end: .right, window: window, puller: puller, carrier: carrier)
        }
        .frame(height: 36)
        .brightness(near ? 0.03 : 0)
    }

    // MARK: The tickets

    /// Nothing to hang, or what's in the way.
    private var clean: some View {
        let why = EmptyReason.now(engine: engine, store: store)
        return Group {
            if why == .clear {
                // (Your own may still be on the notes beside it.)
                let others = (kitchen.open + kitchen.anytime).contains { !completions.isDone($0) }
                VStack(spacing: 4) {
                    Text(others ? "NOTHING ELSE HERE" : "KITCHEN'S CLEAN")
                        .font(.receipt(12, weight: .bold))
                    Text(others ? "The rest is on your notes." : "Nothing cooking.")
                        .font(.hand(15))
                        .foregroundStyle(store.config.railLook.ticket.hand)
                }
            } else {
                PaperWhy(why: why).frame(width: 260)
            }
        }
        .foregroundStyle(store.config.railLook.ticket.print)
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(TicketPaper(seed: 7))
        .padding(.top, -9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 40)
    }

    /// A full rail: as many tickets as fit, side by side.
    private func still(_ tickets: [DeadlineGroup], on row: Int) -> some View {
        let shared = Shared(store)
        return HStack(alignment: .top, spacing: RailStretch.gap) {
            ForEach(tickets) { g in hanging(g, shared, on: row) }
        }
        .padding(.horizontal, RailStretch.ends / 2)
        // (It may be narrower than its tickets for a moment: without that they'd hold the window open, and pulling an end in
        // would never make the rail shorter.)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        // (Their clips sit on the rail.)
        .padding(.top, Self.up)
    }

    /// The last rail: the tickets in a line that slides.
    private func sliding(_ tickets: [DeadlineGroup], on row: Int) -> some View {
        let shared = Shared(store)
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: RailStretch.gap) {
                    ForEach(tickets) { g in hanging(g, shared, on: row).fadesAtTheEnd() }
                }
                // (Room at the ends for the first and last tickets to swing, and at the top for the hooks.)
                .padding(.horizontal, RailStretch.ends / 2)
                .padding(.top, Self.hooks)
                .padding(.bottom, 34)
                .onGeometryChange(for: Int.self) { proxy in
                    RailStretch.first(slid: -proxy.frame(in: .scrollView(axis: .horizontal)).minX)
                } action: { n in line.first = n }
            }
            // No scroll bar hanging under the tickets: slide with the knobs, a trackpad or Shift-scroll.
            .scrollIndicators(.never)
            .modifier(FirstClickCounts())
            .onChange(of: target) { _, to in
                guard let id = to?.id else { return }
                // Where the first ticket hangs at the start, clear of the end cap.
                let room = max(1, (window.window?.frame.width ?? RailStretch.length(tickets: 5)) - TicketView.width)
                let spot = UnitPoint(x: RailStretch.ends / 2 / room, y: 0)
                withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.85)) { proxy.scrollTo(id, anchor: spot) }
            }
            // Fewer tickets than there were, or room for more: the line closes up, with no empty place at its end.
            .onChange(of: max(0, tickets.count - fits)) { old, new in
                guard new < old else { return }
                line.turn += 1
                let turn = line.turn
                // (Once the others have moved up. Not if you've sent it somewhere meanwhile, or another one's done.)
                runAfter(0.35) {
                    if line.turn == turn, let to = RailStretch.closed(at: line.first, fits: fits, of: tickets.count) { slideOn(to: to, tickets) }
                }
            }
        }
        .padding(.top, Self.up - Self.hooks)
    }

    /// How far the tickets come up onto the rail.
    private static let up: CGFloat = -19
    /// How far a hook reaches above its ticket.
    private static let hooks: CGFloat = 10

    /// What every ticket needs, worked out once for all of them.
    @MainActor
    private struct Shared {
        let now = Date()
        let cal: Calendar
        let fmt: Fmt
        let list: [StationDef]

        init(_ store: ConfigStore) {
            cal = store.calendar
            fmt = Fmt(tz: store.timeZone)
            list = Stations.list(store.config)
        }
    }

    /// A ticket on its clip. Each swings a little differently.
    private func hanging(_ g: DeadlineGroup, _ shared: Shared, on row: Int) -> some View {
        let key = g.taskKey
        let share = 0.75 + Double(PaperTone.seed(key) % 50) / 100
        let gone = leaving.contains(key) || places.isFree(key)
        return ticket(g, shared)
            .environment(\.tickLine, TickLine(key: key, crossed: false, list: places))
            .allowsHitTesting(!gone && !places.closing && !rising)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spots.frames[key] = $0 }
            // (The ticket itself: the line it hangs in is as tall as the window until its tickets are there.)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY.rounded() } action: { y in ends(key, on: row, at: y) }
            .opacity(gone ? 0 : 1)
            .accessibilityHidden(gone)
            .modifier(HeldTurn(carrier: carrier, share: share, anchor: .top))
            // A new ticket prints onto the rail; one that only moves to another rail doesn't.
            .transition(arrivals.known.contains(g.id) || reduceMotion ? .opacity : .feedIn)
            .id(g.id)
    }

    private func ticket(_ g: DeadlineGroup, _ shared: Shared, hung: Bool = true) -> TicketView {
        TicketView(
            group: g, station: Rail.station(g, shared.list), fired: completions.fired[g.taskKey],
            steps: completions.steps(g), cookedMinutes: completions.cookedMinutes(g.taskKey),
            headsUpDays: Stations.isExam(g, in: shared.list) ? store.config.examHeadsUpDays : 0,
            now: shared.now, cal: shared.cal, fmt: shared.fmt,
            onFire: { completions.toggleFire(g) },
            onCook: { AppModel.shared.focus(on: g) },
            onServe: { serve(g, cal: shared.cal) },
            onOpen: { AppModel.shared.showTask(g.taskKey) },
            onToggleStep: { completions.toggleStep(g, $0) },
            onHold: { AppModel.shared.hold(g, until: $0) },
            onVoid: { AppModel.shared.notForMe(g) },
            note: completions.note(g),
            onNote: { completions.setNote(g, $0) },
            onBoard: store.config.hasBoard ? engine.manualTask(for: g).map { $0.board != nil } : nil,
            onPin: { pin in
                guard let t = engine.manualTask(for: g) else { return }
                let taken = engine.manualTasks.compactMap(\.board)
                engine.setBoardSpot(t.id, pin ? BoardLayout.free(among: taken, seed: engine.manualTasks.count + taken.count) : nil)
            },
            onRewrite: Rail.rewrite(g, engine: engine),
            // Typing on the desktop: the rail takes the keyboard while you write.
            onStartWriting: { window.window?.makeKey() },
            writeOnSignal: engine.demo && g.id == DeskWindows.railGroups(kitchen: kitchen, config: store.config).first?.id,
            hung: hung
        )
    }

    /// Slides on by as many tickets as show, so you see the next ones.
    private func slide(_ direction: Int, _ tickets: [DeadlineGroup]) {
        guard !tickets.isEmpty else { return }
        // (From where it is, or where it's still going when you press twice.)
        slideOn(to: RailStretch.slid(from: line.at, by: direction, fits: fits, of: tickets.count), tickets)
        Sounds.play(.peel)
    }

    /// Slides the line until this ticket is the first one.
    private func slideOn(to n: Int, _ tickets: [DeadlineGroup]) {
        guard tickets.indices.contains(n) else { return }
        line.turn += 1
        Demo.log("rail: to ticket \(n + 1) of \(tickets.count)")
        if let stop = line.head(for: RailLine.Stop(index: n, id: tickets[n].id)) { setOff(to: stop) }
    }

    /// Off it goes, and then on to where you've sent it meanwhile.
    private func setOff(to stop: RailLine.Stop) {
        line.slides += 1
        target = Target(id: stop.id, turn: line.slides)
        runAfter(reduceMotion ? 0.05 : 0.6) { if let next = line.reached(stop) { setOff(to: next) } }
    }

    // MARK: Done

    /// Done: the ticket comes off the rail, flies across the desktop and goes down on the spike.
    func serve(_ g: DeadlineGroup, cal: Calendar) {
        // (With the title it has now: you may have just changed it.)
        let g = TaskFind.latest(g, in: engine.groups + engine.anytime)
        let key = g.taskKey
        guard !leaving.contains(key), !completions.isDone(g) else { return }
        let from = spot(of: key)
        // (Where its box is. The Undo slip comes up there, not over the next box your pointer is on its way to.)
        let box = from.map { NSPoint(x: $0.minX + 24, y: $0.minY + 33) }
        guard !reduceMotion, let from, TicketTrip.fly(key, flying(g), from: from, arrived: { landed(g, cal: cal, box: box) }) else {
            landed(g, cal: cal, box: box)
            return
        }
        Sounds.play(.peel)
        // (Its place on the rail stays free until it has landed and you've stopped ticking, then the others close up.)
        leaving.insert(key)
    }

    private func landed(_ g: DeadlineGroup, cal: Calendar, box: NSPoint?) {
        let key = g.taskKey
        places.leaveFree(g, among: places.hung(DeskWindows.railGroups(kitchen: kitchen, config: store.config)))
        if !completions.isDone(g) { completions.toggle(g, cal: cal, spike: true) }
        // (It's a moment before the rail knows it's done. Until then the ticket would be back on it.)
        runAfter(0.4) { leaving.remove(key) }
        if engine.demo { Demo.log("desk ticket spiked") }
        DeskUndo.shared.offer(g.title, at: box) { [completions] in
            leaving.remove(key)
            completions.undo(key)
        }
    }

    /// Where a ticket hangs on the screen.
    private func spot(of key: String) -> NSRect? {
        guard let w = window.window, let f = spots.frames[key], f.width > 1 else { return nil }
        return NSRect(x: w.frame.minX + f.minX, y: w.frame.maxY - f.maxY, width: f.width, height: f.height)
    }

    /// The same ticket off its clip and ticked, for the little window it flies in.
    private func flying(_ g: DeadlineGroup) -> AnyView {
        let paper = ticket(g, Shared(store), hung: false)
            .environment(\.onFire, true)
            .environment(\.railLook, store.config.railLook)
            .environment(\.roomLight, light)
            .environment(\.railPlace, .desk)
        // (Its timer, if it has one, is drawn by a part of the ticket that needs the clock.)
        guard let cook = AppModel.shared.cook else { return AnyView(EmptyView()) }
        return AnyView(paper.environmentObject(cook))
    }

    // MARK: A new one

    /// The blank ticket hangs in front of the first one while you write on it.
    @ViewBuilder private var blank: some View {
        if writing {
            BlankTicket { stopWriting() }
                .padding(.leading, RailStretch.ends / 2 - 8)
                .padding(.top, 36 + Self.up)
                .transition(reduceMotion ? .opacity : .feedIn)
        }
    }

    private func write() {
        // With sticky notes on the desktop too, a task of your own is one of those.
        guard store.config.deskView == .rail else { return DeskActions.newNote(engine: engine, store: store, near: nil) }
        guard !writing else {
            // (There's one already: the keyboard goes back to it.)
            (window.window as? NotePanel)?.write()
            return
        }
        Sounds.play(.printLine)
        (window.window as? NotePanel)?.write()
        withAnimation(.easeOut(duration: 0.24)) { writing = true }
        Demo.log("blank ticket")
    }

    private func stopWriting() {
        withAnimation(.easeIn(duration: 0.16)) { writing = false }
        (window.window as? NotePanel)?.wrote()
    }

    // MARK: Moving it, and more rails

    private func carry() {
        if !carrier.held, let w = window.window {
            w.stopSliding()
            reach.turn += 1
            // Tickets hang from their clips, at the top.
            carrier.grab(window: w, from: w.tookHold, grip: CGPoint(x: TicketView.width / 2, y: 0))
            Demo.log("drag rail")
        }
        carrier.follow()
    }

    /// Let go: the tickets swing back and settle.
    private func putDown() {
        guard carrier.held else { return }
        carrier.letGo()
        Sounds.play(.stick)
        Demo.log("dropped rail")
        guard let w = window.window else { return }
        // (Behind the menu bar or the Dock you couldn't catch it again: it slides back out.)
        let to = DeskWindows.caught(rail: w.frame)
        DeskPlaces.shared.setRail(to)
        if to != w.frame { Demo.log("rail back in reach") }
        w.slide(to: to)
        // (That's where you want it, whatever shows of it.)
        reach.down = lowest
        reach.new = false
    }

    private var screen: NSRect { window.window?.screen?.visibleFrame ?? DeskWindows.screen }
    private var most: Int { max(rows, RailStretch.most(on: screen)) }

    /// How far down the lowest ticket ends, of those that hang there now.
    private var lowest: CGFloat {
        let hung = RailStretch.hung(places.hung(DeskWindows.railGroups(kitchen: kitchen, config: store.config)), rows: rows, per: fits)
        return hung.enumerated().flatMap { row, tickets -> [CGFloat] in tickets.compactMap { reach.ends[row]?[$0.taskKey] } }.max() ?? 0
    }

    private func ends(_ key: String, on row: Int, at y: CGFloat) {
        guard reach.ends[row]?[key] != y else { return }
        reach.ends[row, default: [:]][key] = y
        look(after: reach.new ? 0.15 : 1.5)
    }

    /// Once nothing changes any more: if the lowest ticket doesn't show, the rail goes up until it does, or you couldn't tick it.
    /// (Had you put the rail that low yourself, it stays.)
    private func look(after wait: Double) {
        reach.turn += 1
        let turn = reach.turn
        runAfter(wait) {
            guard reach.turn == turn, let w = window.window else { return }
            // (Not out of your hand, and not while you're ticking.)
            let busy = carrier.held || puller.held != nil || NSEvent.pressedMouseButtons != 0
            guard !busy, leaving.isEmpty, places.crossed.isEmpty, !places.closing else { return look(after: 0.5) }
            let was = reach.down, new = reach.new
            reach.down = lowest
            reach.new = false
            guard new || (reach.down > was && w.frame.maxY - was >= screen.minY - 1) else { return }
            let to = RailStretch.stacked(w.frame, rows: rows, screen: screen, down: reach.down)
            guard to.maxY > w.frame.maxY + 1 else { return }
            Demo.log("rail up by \(Int(to.maxY - w.frame.maxY)), the lowest ticket ends at \(Int(reach.down))")
            rising = true
            w.slide(to: to)
            runAfter(0.4) { rising = false }
        }
    }

    /// Hangs another rail under the last one, or puts one away.
    private func hang(_ n: Int) {
        guard let w = window.window else { return }
        let to = max(1, min(RailStretch.most(on: screen), n))
        guard to != rows else {
            Haptics.tick()
            return
        }
        let more = to > rows
        let frame = RailStretch.stacked(w.frame, rows: to, screen: screen)
        if more { reach.new = true }
        Sounds.play(more ? .notch : .peel)
        // The window is taller before a new rail drops into it, and shorter only once one has gone.
        if more { w.setFrame(NSRect(x: w.frame.minX, y: w.frame.maxY - frame.height, width: w.frame.width, height: frame.height), display: true) }
        withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.34, dampingFraction: 0.72)) { rows = to }
        (w as? NotePanel)?.room.bottom = RailStretch.below(rows: to)
        DeskPlaces.shared.hung(frame, rows: to)
        Demo.log("rails: \(to)")
        if more {
            w.slide(to: frame)
            look(after: 0.4)
        } else {
            // (You may have moved it meanwhile.)
            runAfter(0.36) { if rows == to { w.slide(to: RailStretch.stacked(w.frame, rows: to, screen: screen, down: lowest)) } }
        }
    }
}

// MARK: - A new ticket

/// A blank ticket to write a new task on: "Quiz 3 FDNACCT fri 3pm", Return, and it's on the rail.
struct BlankTicket: View {
    let close: () -> Void
    static let width: CGFloat = 300
    @State private var words = ""
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @Environment(\.railLook) private var look

    var body: some View {
        VStack(spacing: 0) {
            TicketClip(width: Self.width).zIndex(1)
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("NEW").font(.receipt(10, weight: .bold))
                        .padding(.horizontal, 3)
                        .background(HighlighterShape().fill(look.room == nil ? Color(hex: 0xFFE66B) : Color.clear))
                    Spacer(minLength: 0)
                    Button(action: drop) {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                            .frame(width: 28, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, -6)
                    .instantName("Put it back")
                }
                TicketRule()
                QuickLine(autofocus: true, onAdded: { _ in close() }, words: $words)
            }
            .padding(EdgeInsets(top: 15, leading: 14, bottom: 18, trailing: 14))
            .frame(width: Self.width, alignment: .leading)
            .foregroundStyle(look.ticket.print)
            .background(TicketPaper(seed: 5))
            .padding(.top, -6)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 9, y: 6)
        .onExitCommand(perform: drop)
        // Click anywhere else and it's put away, like putting the pen down. What you wrote is on your list.
        .onReceive(NotificationCenter.default.publisher(for: .listyStopWriting)) { _ in
            _ = NewTask.add(words, engine: engine, store: store)
            drop()
        }
    }

    /// Put away without what's on it. (The words go first: closing gives the keyboard back to Listy's window, and the rail
    /// hears that as a click elsewhere, which would put them on your list after all.)
    private func drop() {
        words = ""
        close()
    }
}

// MARK: - On its way to the spike

/// A done ticket crossing the desktop, in a small window of its own.
@MainActor
enum TicketTrip {
    /// Room around it to swing in.
    private static let room = CGSize(width: 90, height: 60)
    private static var flying: [String: (panel: NotePanel, arrived: @MainActor () -> Void)] = [:]

    /// Listy is closing: what's still in the air counts as done.
    static func land() {
        let all = flying
        flying = [:]
        for f in all.values { f.arrived() }
    }

    /// Flies a ticket that hangs at `spot` (on the screen) onto the spike. False when there's no spike to go to.
    static func fly(_ key: String, _ ticket: AnyView, from spot: NSRect, arrived: @escaping @MainActor () -> Void) -> Bool {
        let frame = spot.insetBy(dx: -room.width, dy: -room.height)
        guard flying[key] == nil, let to = SpikeTrip.landing(for: frame.size, room: room) else { return false }
        let p = NotePanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.level = DeskLevel.paper
        // (There's nothing to click on it while it flies, and it passes over the next ticket: a quick second tick has to get there.)
        p.ignoresMouseEvents = true
        p.title = "Listy ticket"
        p.room = NSEdgeInsets(top: room.height, left: room.width, bottom: room.height, right: room.width)
        let carrier = PaperCarrier(paper: spot.size, room: room, lean: 9, curl: 0)
        let trip = SpikeTrip.flight(hypot(to.x - frame.minX, to.y - frame.minY))
        let seconds = trip.seconds * Demo.slow
        let tips = max(0, seconds - Skewered.seconds * Demo.slow + 0.04)
        p.contentView = DeskHosting(rootView: FlyingTicket(ticket: ticket, size: spot.size, room: room, carrier: carrier, tips: tips))
        p.orderFrontRegardless()
        flying[key] = (p, arrived)
        SpikeAim.shared.set(true)
        carrier.fly(window: p, to: to, seconds: seconds, arc: trip.arc) {
            SpikeAim.shared.set(false)
            runAfter(0.08) {
                carrier.stop()
                p.orderOut(nil)
                flying.removeValue(forKey: key)?.arrived()
            }
        }
        return true
    }
}

/// The ticket in that window: it swings as it goes, then tips flat over the point and is pushed down.
private struct FlyingTicket: View {
    let ticket: AnyView
    let size: CGSize
    let room: CGSize
    let carrier: PaperCarrier
    /// When it starts to tip.
    let tips: Double
    @State private var down = false

    var body: some View {
        ticket
            .frame(width: size.width, height: size.height, alignment: .top)
            .modifier(Skewered(on: down))
            .modifier(HeldTurn(carrier: carrier, anchor: .top))
            .padding(.horizontal, room.width)
            .padding(.vertical, room.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                runAfter(tips) { withAnimation(.easeIn(duration: Skewered.seconds * Demo.slow)) { down = true } }
            }
    }
}
