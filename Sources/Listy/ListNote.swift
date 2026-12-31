import SwiftUI
import AppKit

// Your sticky notes as one list: a lined sheet with a task on every two lines and a box to tick in front of it. It's a style
// you pick (LookPicker.swift), in place of a note for each task: on the desktop it's one note, on the Tasks page as many
// sheets as it takes.

// MARK: - The style

/// How your sticky notes look.
enum NotesStyle: String, Codable, CaseIterable, Identifiable {
    /// A note for every task.
    case each
    /// One lined note with your tasks on it.
    case list

    var id: String { rawValue }

    var title: String { self == .each ? "One each" : "One list" }
    var symbol: String { self == .each ? "square.on.square" : "list.bullet.rectangle.portrait" }
    var tip: String { self == .each ? "Every task has a sticky note of its own." : "All your tasks are on one lined note." }
}

extension Config {
    /// Whether there are sticky notes anywhere, so their style matters.
    var hasNotes: Bool { paper != .rail || (taskNotesOnDesktop && deskView != .rail) }

    /// Whether Today has the board with your own notes. (Not when you've picked one list instead of notes.)
    var hasBoard: Bool { !(hasNotes && notesStyle == .list) }

    /// Whether the desktop has your tasks as one list.
    var hasDeskList: Bool { taskNotesOnDesktop && deskView != .rail && notesStyle == .list }
}

// MARK: - How it's laid out

/// The sizes of a lined sheet. (No views here, so it can be tested.)
enum ListLayout {
    /// From one line to the next. A task takes two.
    static let line: CGFloat = 22
    static let row: CGFloat = line * 2
    /// Down to the first line, with the tape and the heading, or with only the tape.
    static let heading: CGFloat = 46
    static let plain: CGFloat = 26
    /// Under the last line, where the paper curls up.
    static let end: CGFloat = 16
    static let width: CGFloat = 248
    /// How many tasks the note on the desktop shows, and how short it gets.
    static let most = 8
    static let least = 3

    /// The note on the desktop, with the line to write a new task on.
    static func height(_ count: Int) -> CGFloat { heading + CGFloat(min(max(count, least), most)) * row + line + end }
    static var tallest: CGFloat { height(most) }

    /// The task you clicked, by how far down the sheet that is.
    static func picked(at y: CGFloat, top: CGFloat, count: Int) -> Int? {
        guard y >= top, count > 0 else { return nil }
        let i = Int((y - top) / row)
        return i < count ? i : nil
    }

    /// The tasks in sheets of `size`.
    static func sheets(_ groups: [DeadlineGroup], of size: Int) -> [[DeadlineGroup]] {
        stride(from: 0, to: groups.count, by: max(1, size)).map { Array(groups[$0..<min($0 + max(1, size), groups.count)]) }
    }
}

// MARK: - A line

/// One task on the list: the box to tick, its name, and under it its course and when it's due.
struct ListLine: View {
    let group: DeadlineGroup
    let now: Date
    let cal: Calendar
    var cooking = false
    /// You've ticked it: it's crossed out, and then it goes.
    var crossed = false
    let onTick: () -> Void
    let onOpen: () -> Void
    @State private var hovering = false

    private var due: Date { group.due(cal: cal) }
    private var when: String { group.undated ? "Anytime" : Countdown.text(to: due, now: now) }
    private var urgent: Bool { !group.undated && due.timeIntervalSince(now) < 86_400 }

    var body: some View {
        HStack(alignment: .top, spacing: 2) {
            HandCheckButton(ink: Ink.pen, tickInk: Ink.red, size: 15, help: "Done", action: onTick)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Text(group.title)
                        .font(.hand(15, bold: true))
                        .foregroundStyle(Ink.pen.opacity(crossed ? 0.5 : 1))
                        .lineLimit(1)
                        .overlay(alignment: .leading) { PenStroke(drawn: crossed) }
                    if cooking {
                        Image(systemName: "frying.pan.fill").font(.system(size: 10)).foregroundStyle(Ink.soon).accessibilityLabel("Cooking")
                    }
                }
                .frame(height: ListLayout.line, alignment: .bottomLeading)
                HStack(spacing: 4) {
                    if let c = group.course { Text(c + " ·").foregroundStyle(Ink.pen.opacity(0.55)) }
                    Text(when).foregroundStyle(urgent ? Ink.red : Ink.pen.opacity(0.62))
                }
                .font(.hand(12, bold: urgent))
                .lineLimit(1)
                .frame(height: ListLayout.line, alignment: .bottomLeading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .frame(height: ListLayout.row)
        .background(HighlighterShape().fill(Color(hex: 0xFFE45C).opacity(hovering ? 0.28 : 0)).padding(.horizontal, 6))
        .background(alignment: .bottom) { Ruled(lines: 2) }
        .ridesOnSheet()
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(group.title), \(when)")
        .accessibilityAction(named: "Open", onOpen)
    }
}

/// The printed lines a task is written on.
private struct Ruled: View {
    let lines: Int

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<lines, id: \.self) { _ in
                Color.clear.frame(height: ListLayout.line)
                    .overlay(alignment: .bottom) { Ink.pen.opacity(0.13).frame(height: 1) }
            }
        }
        .padding(.horizontal, 12)
        .accessibilityHidden(true)
    }
}

/// A line through a task, drawn from left to right.
private struct PenStroke: View {
    let drawn: Bool

    var body: some View {
        Squiggle()
            .trim(from: 0, to: drawn ? 1 : 0)
            .stroke(Ink.red.opacity(0.85), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            .frame(height: 5)
            .offset(y: 2)
            .animation(.easeOut(duration: 0.24), value: drawn)
            .accessibilityHidden(true)
    }
}

/// What a right-click on a task's line offers.
struct ListLineMenu: View {
    let group: DeadlineGroup
    let onTick: () -> Void
    let onOpen: () -> Void
    /// Says what it did, with the way back. (On the desktop a slip by the pointer does.)
    var say: ((RailToast) -> Void)? = nil
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let fmt = Fmt(tz: store.timeZone)
        Button(action: onTick) { Label("Done", systemImage: "checkmark") }
        Button(action: onOpen) { Label("Open", systemImage: "info.circle") }
        Button { completions.toggleFire(group) } label: {
            Label(completions.fired[group.taskKey] == nil ? "Start cooking" : "Stop cooking", systemImage: "frying.pan")
        }
        Menu {
            ForEach(Rail.holdOptions(for: group, cal: store.calendar), id: \.self) { o in
                Button(o.label + " · " + fmt.string(o.date, "EEE MMM d")) {
                    guard let say else { return AppModel.shared.hold(group, until: o.date) }
                    completions.hold(group, until: o.date)
                    say(RailToast(kind: .held, key: group.taskKey, text: o.label))
                }
            }
        } label: { Label("Hold until", systemImage: "pause") }
        if DeskPick.mine(group, engine) != nil {
            Button(role: .destructive) { AppModel.shared.delete(group) } label: { Label("Delete", systemImage: "trash") }
        } else {
            Button {
                guard let say else { return AppModel.shared.notForMe(group) }
                completions.void(group)
                say(RailToast(kind: .voided, key: group.taskKey, text: group.title))
            } label: { Label("Not for me", systemImage: "eye.slash") }
        }
    }
}

// MARK: - On the desktop

/// The one note with your tasks on it. Drag it to move it, tick a task and it's crossed out, click one to open it, and write
/// a new one on its last line.
struct DeskListView: View {
    static let place = "list"
    static let seed = 41
    static let tilt = -0.9
    let window: WindowRef
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var kitchen: Kitchen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Ticked a moment ago: crossed out, and on their way off the list.
    @State private var crossed: [String: DeadlineGroup] = [:]
    /// Writing a new task on the last line.
    @State private var writing = false
    @State private var text = ""
    @FocusState private var focused: Bool
    @State private var hovering = false
    @State private var lifted = false
    @State private var pressed = false
    @State private var peel: CGFloat = 0
    /// Carries the note: its window follows your hand and the paper bends and swings from where you hold it.
    @State private var carrier: PaperCarrier
    /// Whether the mouse is down on it. (It goes back to false even if the drag is cut short.)
    @GestureState private var dragging = false

    init(window: WindowRef) {
        self.window = window
        let c = PaperCarrier(paper: CGSize(width: ListLayout.width, height: ListLayout.tallest), room: DeskWindows.noteRoom,
                             lean: PaperSwing.noteLean, curl: PaperSwing.noteCurl)
        c.tilt = Self.tilt
        c.keep = 20
        _carrier = State(initialValue: c)
    }

    private var way: TapeWay { store.config.tapeWay }
    private var paper: UInt32 { store.config.listPaper }

    var body: some View {
        let all = DeskPick.list(kitchen.open + kitchen.anytime, config: store.config)
        let shown = Array(all.prefix(ListLayout.most))
        let height = ListLayout.height(shown.count)
        let scale: CGFloat = lifted ? 1.04 : (pressed ? 0.98 : 1)
        // One click opens the task under the pointer, or starts a new one; press and drag moves the note.
        let click = SpatialTapGesture().onEnded { tap($0.location, shown, more: all.count - shown.count, height: height) }
        sheet(shown, count: all.count)
            .frame(width: ListLayout.width, height: height, alignment: .top)
            .background(PostItPaper(color: paper, lifted: lifted))
            .overlay(alignment: .top) {
                // (If you peel it, its end lifts a little under your pointer.)
                CarriedTape(carrier: carrier, seed: Self.seed, lift: hovering ? max(peel, way.hover) : peel, way: way)
            }
            .modifier(HeldSheet(carrier: carrier, scale: scale))
            .rotationEffect(.degrees(lifted ? Self.tilt * 0.3 : Self.tilt))
            .contentShape(Rectangle())
            .gesture(moveGesture.exclusively(before: click))
            .onChange(of: dragging) { _, down in if !down { putDown() } }
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
            .contextMenu { menu }
            .padding(.top, DeskWindows.noteRoom.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: shown.map(\.id))
            .onChange(of: height, initial: true) { _, h in fit(h) }
            // (What's done stays crossed out until it's off the list.)
            .onChange(of: shown.map(\.taskKey)) { _, keys in crossed = crossed.filter { keys.contains($0.key) || !completions.isDone($0.value) } }
            .onAppear { if DeskWindows.writeOnList { write() } }
            .onReceive(NotificationCenter.default.publisher(for: .listyNewLine)) { _ in write() }
            // Click anywhere else and what you wrote is kept, like putting the pen down.
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { notice in
                if writing, window.sent(notice) { keep() }
            }
            .onDisappear(perform: leave)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in leave() }
            .onReceive(NotificationCenter.default.publisher(for: .listyDemoFinish)) { _ in if engine.demo, let g = shown.first { tick(g) } }
            .onReceive(NotificationCenter.default.publisher(for: .listyDemoWrite)) { _ in if engine.demo { write() } }
            .onReceive(NotificationCenter.default.publisher(for: .listyDemoCarry)) { _ in if engine.demo { demoCarry() } }
    }

    // MARK: What's on it

    private func sheet(_ shown: [DeadlineGroup], count: Int) -> some View {
        let now = Date(), cal = store.calendar
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("To do").font(.hand(19, bold: true)).foregroundStyle(Ink.pen)
                Spacer(minLength: Space.s)
                if count > 0 { Text("\(count)").font(.hand(14)).foregroundStyle(Ink.pen.opacity(0.55)).accessibilityLabel("\(count) tasks") }
            }
            .padding(.horizontal, 14)
            .frame(height: ListLayout.heading, alignment: .bottom)
            .background(alignment: .bottom) { Ruled(lines: 1) }
            .ridesOnSheet()
            if shown.isEmpty { nothing }
            ForEach(shown) { g in
                ListLine(group: g, now: now, cal: cal, cooking: completions.fired[g.taskKey] != nil, crossed: crossed[g.taskKey] != nil,
                         onTick: { tick(g) }, onOpen: { open(g) })
                    .contextMenu {
                        ListLineMenu(group: g, onTick: { tick(g) }, onOpen: { open(g) })
                        Divider()
                        menu
                    }
                    .transition(.opacity)
            }
            if !shown.isEmpty, shown.count < ListLayout.least {
                ForEach(shown.count..<ListLayout.least, id: \.self) { _ in Ruled(lines: 2).ridesOnSheet() }
            }
            foot(more: count - shown.count)
        }
    }

    /// Nothing on it: all clear, or why your tasks aren't there.
    private var nothing: some View {
        let why = EmptyReason.now(engine: engine, store: store)
        return VStack(alignment: .leading, spacing: 4) {
            Text(why.title).font(.hand(16, bold: true)).foregroundStyle(why == .clear || why == .reading ? Ink.pen : Ink.red)
            if !why.detail.isEmpty {
                Text(why.detail).font(.hand(12.5)).foregroundStyle(Ink.pen.opacity(0.7)).lineLimit(3).minimumScaleFactor(0.85)
            }
            if let name = EmptyFix.name(why) {
                Button(name) { EmptyFix.run(why) }.buttonStyle(PillButtonStyle(prominent: true))
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .frame(maxWidth: .infinity, minHeight: ListLayout.row * CGFloat(ListLayout.least), maxHeight: ListLayout.row * CGFloat(ListLayout.least), alignment: .topLeading)
        .background { Ruled(lines: 2 * ListLayout.least) }
        .ridesOnSheet()
    }

    /// The last line: a new task, and how many there's no room for.
    private func foot(more: Int) -> some View {
        HStack(alignment: .bottom, spacing: Space.s) {
            if writing {
                TextField("New task", text: $text, prompt: Text("quiz friday 3pm").foregroundStyle(Ink.pen.opacity(0.35)))
                    .textFieldStyle(.plain)
                    .font(.hand(14, bold: true))
                    .foregroundStyle(Ink.pen)
                    .focused($focused)
                    .onSubmit { add() }
                    .onExitCommand(perform: keep)
            } else {
                Text("+ New task").font(.hand(13)).foregroundStyle(Ink.pen.opacity(0.6))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { write() }
                Spacer(minLength: 0)
                if more > 0 {
                    Text("+\(more) more").font(.hand(13)).foregroundStyle(Ink.pen.opacity(0.6))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { AppModel.shared.show(.orders) }
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: ListLayout.line, alignment: .bottom)
        .ridesOnSheet()
    }

    @ViewBuilder private var menu: some View {
        Button { write() } label: { Label("New task", systemImage: "plus") }
        Menu {
            ForEach(BoardLayout.papers, id: \.self) { c in
                Button(BoardLayout.paperName(c)) { store.config.listPaper = c }
            }
        } label: { Label("Color", systemImage: "paintpalette") }
        DeskSettingsMenu()
    }

    // MARK: Clicks

    private func tap(_ p: CGPoint, _ shown: [DeadlineGroup], more: Int, height: CGFloat) {
        if let i = ListLayout.picked(at: p.y, top: ListLayout.heading, count: shown.count) { return open(shown[i]) }
        guard p.y >= height - ListLayout.line - ListLayout.end else { return }
        if more > 0, !writing, p.x > ListLayout.width * 0.62 { AppModel.shared.show(.orders) } else { write() }
    }

    private func open(_ g: DeadlineGroup) {
        guard crossed[g.taskKey] == nil else { return }
        AppModel.shared.showTask(g.taskKey)
    }

    /// Done: a line goes through it, and then it's off the list.
    private func tick(_ g: DeadlineGroup) {
        guard crossed[g.taskKey] == nil else { return }
        if DeskPick.isMine(g), let mine = DeskPick.mine(g, engine), TaskNotes.isBlank(mine) { return engine.deleteManual(id: mine.id) }
        crossed[g.taskKey] = g
        runAfter(0.5) { done(g.taskKey) }
    }

    private func done(_ key: String) {
        guard let ticked = crossed[key] else { return }
        // (With the title it has now: it may have just been changed.)
        let g = TaskFind.latest(ticked, in: engine.groups + engine.anytime)
        guard !completions.isDone(g) else { return }
        completions.toggle(g, cal: store.calendar, spike: false)
        if engine.demo { Demo.log("desk list ticked") }
        DeskUndo.shared.offer(g.title, list: (window.window as? NotePanel)?.paper) { [completions] in
            // (Taken back before the list had closed up: it isn't crossed out any more, or it couldn't be ticked again.)
            crossed[key] = nil
            completions.undo(g.taskKey)
        }
    }

    /// Listy is closing, or the list goes: what's crossed out is done, and what you wrote is kept.
    private func leave() {
        for key in Array(crossed.keys) { done(key) }
        keep()
        carrier.stop()
    }

    // MARK: Writing on it

    private func write() {
        DeskWindows.writeOnList = false
        window.window?.orderFrontRegardless()
        window.window?.makeKey()
        if let p = window.window as? NotePanel, !carrier.held {
            // The list may have grown past the bottom of the screen: it comes up, so you see what you write. (Its own place
            // stays the one you left it in.)
            let under = DeskWindows.freeScreen(of: p.paper).minY - p.paper.minY
            if under > 0 { p.slide(to: p.frame.offsetBy(dx: 0, dy: under)) }
        }
        writing = true
        if engine.demo { Demo.log("desk list writing") }
        runAfter(0.05) { focused = true }
    }

    /// Return: it's on the list, and the line is free for the next one.
    private func add() {
        guard let t = NewTask.add(text, engine: engine, store: store) else { return keep() }
        say(t)
        text = ""
        runAfter(0.05) { focused = true }
    }

    private func keep() {
        guard writing else { return }
        writing = false
        if let t = NewTask.add(text, engine: engine, store: store) { say(t) }
        text = ""
    }

    /// A task that's far off isn't on the list yet: a slip says from when it is.
    private func say(_ t: ManualTask) {
        guard let later = NewTask.later(t, daysAhead: store.config.daysAhead, cal: store.calendar) else { return }
        DeskUndo.shared.offer(UndoSlip.words(t.title, later), symbol: "clock", label: "Added", list: (window.window as? NotePanel)?.paper) { [engine] in engine.deleteManual(id: t.id) }
    }

    // MARK: Moving it

    /// The paper is as long as the list. Its window stays the same, so nothing jumps while you use it.
    private func fit(_ height: CGFloat) {
        carrier.fit(paper: CGSize(width: ListLayout.width, height: height), room: DeskWindows.noteRoom)
        guard let p = window.window as? NotePanel else { return }
        p.room.bottom = p.frame.height - p.room.top - height
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .updating($dragging) { _, down, _ in down = true }
            .onChanged { _ in
                if !carrier.held { pickUp() }
                carrier.follow()
            }
            .onEnded { _ in putDown() }
    }

    private func pickUp() {
        guard let w = window.window else { return }
        Demo.log("drag " + Self.place)
        // In front of the other paper while you carry it.
        w.orderFrontRegardless()
        carrier.grab(window: w, jolt: way.jolt, clings: way.peels) {
            Sounds.play(.peel)
            peel = TapeSpot.held
        }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) { lifted = true }
    }

    private func putDown() {
        guard carrier.held else { return }
        Demo.log("dropped " + Self.place)
        if Demo.isOn { Demo.log(carrier.everCut ? "note cut off while carried" : "note carried whole") }
        let cameOff = peel > 0.01
        // Stuck up again by its tape; the rest of it flaps against the wall until it's still.
        carrier.letGo(hang: CGPoint(x: ListLayout.width / 2 + TapeSpot.shift(Self.seed), y: 2))
        if let p = window.window as? NotePanel { DeskPlaces.shared.set(Self.place, DeskWindows.spot(ofList: p.frame)) }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.7)) { lifted = false }
        // The tape goes flat against the wall, and your thumb presses it on.
        withAnimation(.easeInOut(duration: 0.16)) { peel = 0 }
        guard cameOff else { return }
        runAfter(0.13) {
            guard !carrier.held else { return }
            Sounds.play(.stick)
            withAnimation(.easeOut(duration: 0.08)) { pressed = true }
            runAfter(0.09) { withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pressed = false } }
        }
    }

    /// Demo screenshots and checks: a pretend hand picks it up near its top, carries it around and puts it down.
    private func demoCarry() {
        guard let p = window.window as? NotePanel else { return }
        let hand = DemoHand(start: NSPoint(x: p.paper.midX - 60, y: p.paper.maxY - 24), mirrored: true)
        carrier.pointer = { hand.now }
        pickUp()
        runAfter(DemoHand.seconds) { putDown() }
        runAfter(DemoHand.seconds + 0.5) { carrier.pointer = { NSEvent.mouseLocation } }
    }
}

// MARK: - On the Tasks page

/// Your tasks on lined sheets, soonest first: a page of them, or (`strip`) a row under the rail.
struct ListWall: View {
    let groups: [DeadlineGroup]
    let now: Date
    let cal: Calendar
    var strip = false
    let onDone: (DeadlineGroup) -> Void
    let onOpen: (DeadlineGroup) -> Void
    let say: (RailToast) -> Void

    var body: some View {
        if strip {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Space.l) { sheets(of: 3) }
                    .padding(.leading, Space.page)
                    .padding(.trailing, Space.m)
                    .padding(.vertical, Space.m)
            }
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 280, maximum: 420), spacing: Space.xl, alignment: .top)], alignment: .leading,
                          spacing: Space.xl) { sheets(of: 10) }
                    .padding(.horizontal, Space.page)
                    .padding(.top, Space.l)
                    .padding(.bottom, 84)
            }
        }
    }

    private func sheets(of size: Int) -> some View {
        ForEach(Array(ListLayout.sheets(groups, of: size).enumerated()), id: \.offset) { i, list in
            ListSheet(groups: list, index: i, now: now, cal: cal, onDone: onDone, onOpen: onOpen, say: say)
                .frame(width: strip ? 268 : nil)
        }
    }
}

/// One sheet of the list on the Tasks page.
private struct ListSheet: View {
    let groups: [DeadlineGroup]
    let index: Int
    let now: Date
    let cal: Calendar
    let onDone: (DeadlineGroup) -> Void
    let onOpen: (DeadlineGroup) -> Void
    let say: (RailToast) -> Void
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var store: ConfigStore
    @State private var crossed: [String: DeadlineGroup] = [:]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(groups) { g in
                ListLine(group: g, now: now, cal: cal, cooking: completions.fired[g.taskKey] != nil, crossed: crossed[g.taskKey] != nil,
                         onTick: { tick(g) }, onOpen: { onOpen(g) })
                    .onTapGesture { if crossed[g.taskKey] == nil { onOpen(g) } }
                    .contextMenu { ListLineMenu(group: g, onTick: { tick(g) }, onOpen: { onOpen(g) }, say: say) }
                    .transition(.opacity)
            }
        }
        .padding(.top, ListLayout.plain)
        .padding(.bottom, ListLayout.end)
        .background(PostItPaper(color: store.config.listPaper))
        .overlay(alignment: .top) { NoteTape(seed: DeskListView.seed + index * 13) }
        .rotationEffect(.degrees(index % 2 == 0 ? -0.5 : 0.4))
        .onChange(of: groups.map(\.taskKey)) { _, keys in crossed = crossed.filter { keys.contains($0.key) || !completions.isDone($0.value) } }
        // (Taken back before the list had closed up: it isn't crossed out any more, or it couldn't be ticked again.)
        .onReceive(NotificationCenter.default.publisher(for: .listyTaskUnfinished)) { note in
            if let key = note.userInfo?["key"] as? String { crossed[key] = nil }
        }
        // (You went to another page, or Listy is closing: what's crossed out is done.)
        .onDisappear(perform: finish)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in finish() }
    }

    private func tick(_ g: DeadlineGroup) {
        guard crossed[g.taskKey] == nil else { return }
        crossed[g.taskKey] = g
        runAfter(0.5) { done(g.taskKey) }
    }

    private func done(_ key: String) {
        guard let g = crossed[key], !completions.isDone(g) else { return }
        onDone(g)
    }

    private func finish() {
        for key in Array(crossed.keys) { done(key) }
    }
}

extension Notification.Name {
    /// A new task on the desktop's list, written right there.
    static let listyNewLine = Notification.Name("listyNewLine")
}
