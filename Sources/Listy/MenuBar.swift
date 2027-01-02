import SwiftUI
import AppKit

// The menu bar: Listy's icon with how much is due (or the focus timer, while it runs), and the ticket that hangs from a
// rail when you click it: a line for a new task, what's next to tick off, and a row of symbols for the rest.

// MARK: - The icon

/// The app icon in one color: a ticket on its rail, ticked. A template, so macOS colors it for a light or dark menu bar.
enum MenuBarIcon {
    static let size = NSSize(width: 18, height: 18)

    static let image: NSImage = {
        let i = NSImage(size: size, flipped: true) { _ in
            NSColor.black.setFill()
            rail.fill()
            ticket.fill()
            return true
        }
        i.isTemplate = true
        i.accessibilityDescription = "Listy"
        return i
    }()

    private static var rail: NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: 1, y: 2.1, width: 16, height: 2.3), xRadius: 1.15, yRadius: 1.15)
    }

    /// The ticket, torn along the bottom, with the check mark cut out of it.
    static var ticket: NSBezierPath {
        let left: CGFloat = 4.1, right: CGFloat = 13.9, top: CGFloat = 5.5, bottom: CGFloat = 16.4, tooth: CGFloat = 1.7
        let teeth = 4
        let p = NSBezierPath()
        p.move(to: NSPoint(x: left, y: top))
        p.line(to: NSPoint(x: right, y: top))
        p.line(to: NSPoint(x: right, y: bottom - tooth))
        let step = (right - left) / CGFloat(teeth)
        for i in 0..<teeth {
            p.line(to: NSPoint(x: right - step * (CGFloat(i) + 0.5), y: bottom))
            p.line(to: NSPoint(x: right - step * CGFloat(i + 1), y: bottom - tooth))
        }
        p.close()
        let tick = CGMutablePath()
        tick.move(to: CGPoint(x: 6.55, y: 10.15))
        tick.addLine(to: CGPoint(x: 8.35, y: 12))
        tick.addLine(to: CGPoint(x: 11.6, y: 8.05))
        p.append(NSBezierPath(cgPath: tick.copy(strokingWithWidth: 1.55, lineCap: .round, lineJoin: .round, miterLimit: 10)))
        p.windingRule = .evenOdd
        return p
    }

    /// The icon with a few figures beside it. All of it is one picture, because the menu bar doesn't keep figures the same
    /// width by itself, and as wide as `widest` needs, so the items beside it stay put while the figures change.
    static func image(with figures: String, widest: String? = nil) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .medium)
        let look: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let words = figures as NSString
        let height: CGFloat = words.size(withAttributes: look).height
        let room: CGFloat = max(words.size(withAttributes: look).width, ((widest ?? figures) as NSString).size(withAttributes: look).width)
        let left: CGFloat = size.width + 4
        let i = NSImage(size: NSSize(width: left + room.rounded(.up), height: size.height), flipped: true) { _ in
            NSColor.black.setFill()
            rail.fill()
            ticket.fill()
            words.draw(at: NSPoint(x: left, y: (size.height - height) / 2), withAttributes: look)
            return true
        }
        i.isTemplate = true
        return i
    }
}

/// The focus timer in the menu bar, in minutes and seconds.
enum MenuBarClock {
    static func text(_ left: Int) -> String { String(format: "%02d:%02d", left / 60, left % 60) }

    /// The widest it gets in a run this long. (Every figure is as wide as a zero.)
    static func widest(_ total: Int) -> String {
        String(repeating: "0", count: max(2, String(total / 60).count)) + ":00"
    }
}

/// What the menu bar shows: the icon, and next to it the focus timer while it runs, or how many tasks are due today or
/// late.
struct MenuBarLabel: View {
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var cook: CookTimer
    @EnvironmentObject var gate: AccessGate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    /// How many are due today or late. (One whose time passed this afternoon is both, and counts once.)
    static func soon(today: [DeadlineGroup], missed: [DeadlineGroup]) -> Int {
        Set((today + missed).map(\.id)).count
    }

    var body: some View {
        let soon = Self.soon(today: kitchen.today, missed: kitchen.missed)
        Group {
            if !gate.isOpen {
                // (Signed out, it doesn't say anything about your tasks.)
                Image(nsImage: MenuBarIcon.image).accessibilityLabel("Listy")
            } else if cook.running {
                Running(seconds: cook.seconds, total: cook.total)
            } else if soon > 0 {
                Image(nsImage: MenuBarIcon.image(with: "\(soon)")).accessibilityLabel("Listy, \(soon) due today or late")
            } else {
                Image(nsImage: MenuBarIcon.image).accessibilityLabel("Listy")
            }
        }
        .onAppear {
            DemoSpeed.mark("the menu bar is there")
            // The menu bar is always there, so it's the one place that can always open the main window and Settings.
            let window = openWindow, settings = openSettings
            AppModel.shared.openMain = { window(id: "main") }
            AppModel.shared.openSettings = { settings() }
            if AppModel.shared.wantsWindow { AppModel.shared.open() }
        }
    }

    /// The focus timer next to the icon.
    private struct Running: View {
        @ObservedObject var seconds: CookSeconds
        let total: Int

        var body: some View {
            Image(nsImage: MenuBarIcon.image(with: MenuBarClock.text(seconds.left), widest: MenuBarClock.widest(total)))
                .accessibilityLabel("Listy, focus timer, \(CookTimer.clock(seconds.left)) left")
        }
    }
}

// MARK: - The panel

/// A ticket under a piece of rail: a line to type a new task on, the timer while it's going, and what's next, each with a box
/// to tick. A click on a task opens its card. (Everything here is worked out already, so it opens at once.)
///
/// Nothing that makes it taller or shorter is animated, so its window can follow in one go (`MenuBarWindow.snug`).
struct MenuBarPanel: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var engine: SyncEngine
    @Environment(\.railLook) private var look
    private var style: TicketStyle { look.ticket }
    @State private var list = Listed.next
    @StateObject private var ticks = TickedLines()
    /// What you just ticked, for a few seconds.
    @State private var finished: Finished?

    /// How many show before "more".
    static let shown = 5

    /// Which tasks are listed: what's next, the late ones, or everything.
    enum Listed { case next, late, all }

    private struct Finished: Equatable {
        let keys: [String]
        let title: String
    }

    var body: some View {
        VStack(spacing: Space.m) {
            HungPaper(brackets: false, clips: 58, under: 14) {
                ticket
                    .padding(.horizontal, 12)
                    .padding(.top, -4)
            }
            MenuBarTools()
        }
        .padding(Space.l)
        .frame(width: 348)
        .background(MenuBarWindow.Mark())
    }

    // MARK: The ticket

    private var ticket: some View {
        let now = Date()
        let cal = store.calendar
        let tasks = tasks(now: now, cal: cal)
        return VStack(alignment: .leading, spacing: 9) {
            QuickLine(autofocus: true)
                .transaction { $0.disablesAnimations = true }
            if let cook = AppModel.shared.cook { TimerStrip(cook: cook) }
            // (In a room the line you write on is enough.)
            if look.room == nil { TicketRule() }
            heading
            rows(tasks, now: now, cal: cal)
            // (Under them, so they don't move when it goes.)
            if let finished { undoLine(finished) }
            more(Self.rest(next: tasks.count, anytime: kitchen.anytime.count))
        }
        .foregroundStyle(style.print)
        .environment(\.onPaper, true)
        .padding(EdgeInsets(top: 18, leading: 14, bottom: 19, trailing: 14))
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(TicketPaper(seed: 11))
        // Printed paper is light in Dark Mode too, and so are its buttons.
        .environment(\.colorScheme, .light)
    }

    private func tasks(now: Date, cal: Calendar) -> [DeadlineGroup] {
        switch list {
        case .next: return kitchen.open.filter { $0.due(cal: cal) > now }
        case .late: return kitchen.missed
        case .all: return kitchen.open + kitchen.anytime
        }
    }

    private var heading: some View {
        HStack(spacing: 6) {
            let name: String = list == .late ? "Late" : (list == .all ? "Everything" : "Next")
            Text(style.room == nil ? name.uppercased() : name).font(style.font(12, weight: .heavy))
            Spacer(minLength: 0)
            if list != .next {
                ToolButton(symbol: "arrow.uturn.backward", name: "Back to what's next") { list = .next }
                    .padding(.vertical, -4)
            } else if !kitchen.missed.isEmpty {
                Button { list = .late } label: { lateStamp }
                    .buttonStyle(.plain)
                    .instantName("\(kitchen.missed.count) late: see them")
            }
        }
        .frame(minHeight: 20)
    }

    private var lateStamp: some View {
        Text("\(kitchen.missed.count)" + (style.room == nil ? " LATE" : " late"))
            .font(style.font(10, weight: .bold))
            .foregroundStyle(style.pen)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(style.pen.opacity(0.7), lineWidth: 1))
            .rotationEffect(.degrees(-2))
            .contentShape(Rectangle())
    }

    @ViewBuilder private func rows(_ tasks: [DeadlineGroup], now: Date, cal: Calendar) -> some View {
        if tasks.isEmpty {
            nothing
        } else if list == .next {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(tasks.prefix(Self.shown)) { g in row(g, now: now, cal: cal) }
            }
        } else {
            // All of them, in a list that scrolls when it's long.
            UpTo(height: 340) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 7) {
                        ForEach(tasks) { g in row(g, now: now, cal: cal) }
                    }
                }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    /// What it says when there's nothing on the list. (With late ones it's no break.)
    static func nothingWords(_ list: Listed, late: Int) -> String {
        if list == .late { return "Nothing's late." }
        return late > 0 ? "Nothing else is due." : "Nothing due. Enjoy the break."
    }

    /// How many aren't shown under "what's next": the ones after it, and the ones without a due date.
    static func rest(next: Int, anytime: Int) -> Int { max(0, next - shown) + anytime }

    /// Nothing on the list: there's nothing to do, or your tasks couldn't be read.
    @ViewBuilder private var nothing: some View {
        let why = EmptyReason.now(engine: engine, store: store)
        if why == .clear {
            HStack(spacing: 7) {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(style.pen)
                Text(Self.nothingWords(list, late: kitchen.missed.count)).font(style.font(11.5))
            }
            .padding(.vertical, 6)
        } else {
            PaperWhy(why: why)
        }
    }

    private func row(_ g: DeadlineGroup, now: Date, cal: Calendar) -> some View {
        MenuBarRow(group: g, now: now, cal: cal, fmt: Fmt(tz: store.timeZone)) { ticks.tick(g) { finish($0) } }
            .tickable(g, ticks)
    }

    /// "+ 4 MORE", which lists them right here.
    @ViewBuilder private func more(_ rest: Int) -> some View {
        if list == .next, rest > 0 {
            TicketRule()
            Button { list = .all } label: {
                HStack(spacing: 6) {
                    Text("+ \(rest)" + (style.room == nil ? " MORE" : " more")).font(style.font(10, weight: .bold))
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                    Spacer(minLength: 0)
                }
                .opacity(0.65)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(rest) more: list them")
        }
    }

    // MARK: Done

    /// Ticked. It can be taken back right here for a few seconds.
    private func finish(_ ticked: [DeadlineGroup]) {
        let all = TaskFind.still(ticked, engine: engine, completions: completions)
        guard !all.isEmpty else { return }
        let done = Finished(keys: all.map(\.taskKey), title: UndoSlip.done(all))
        for g in all {
            if let cook = AppModel.shared.cook, cook.ticketKey == g.taskKey { cook.putAway() }
            completions.toggle(g, cal: store.calendar, spike: AppModel.shared.hasRail)
        }
        finished = done
        runAfter(6) { if finished == done { finished = nil } }
    }

    private func undoLine(_ done: Finished) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(style.pen).accessibilityLabel("Done")
            Text(done.title).font(style.font(11.5)).strikethrough().opacity(0.6).lineLimit(1)
            Spacer(minLength: 0)
            ToolButton(symbol: "arrow.uturn.backward", name: "Undo") {
                for key in done.keys { completions.undo(key) }
                finished = nil
            }
        }
    }
}

/// One task on the menu bar's ticket: a box to tick, and what it is. A click on it opens its card.
private struct MenuBarRow: View {
    let group: DeadlineGroup
    let now: Date
    let cal: Calendar
    let fmt: Fmt
    let done: () -> Void
    @State private var hovering = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.railLook) private var look

    var body: some View {
        let due = group.due(cal: cal)
        let when: String = group.undated ? "No due date" : fmt.string(group.start, group.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a")
        let style = look.ticket
        let words: String = group.undated ? "Anytime" : Countdown.text(to: due, now: now)
        let countdown: String = style.room == nil ? words.uppercased() : words
        HStack(alignment: .top, spacing: 4) {
            HandCheckButton(ink: style.print, tickInk: style.pen, size: 17, help: "Done", action: done)
                .padding(EdgeInsets(top: -5, leading: -6, bottom: -6, trailing: 0))
            Button(action: open) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(group.title)
                            .font(style.font(12, weight: .semibold))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .crossedWhenTicked()
                        Spacer(minLength: 0)
                        Text(countdown)
                            .font(style.font(9.5, weight: .bold))
                            .foregroundStyle(style.countdown(due: due, undated: group.undated, now: now))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    Text(metaLine(group.course, when)).font(style.font(9.5)).opacity(style.faint(0.62)).lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens it")
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(style.print.opacity(hovering ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        .padding(.horizontal, -4)
        .onHover { hovering = $0 }
    }

    /// Its card takes over from the ticket. (macOS 27 leaves the ticket open, and over the card, if it isn't told.)
    private func open() {
        MenuBarWindow.goUnder(TaskCard.level)
        AppModel.shared.showTask(group.taskKey)
        // (After the card: with the ticket gone first, Listy's own window could have the keyboard, and it'd open there.)
        dismiss()
    }
}

/// The window macOS keeps the menu bar's ticket in.
@MainActor
enum MenuBarWindow {
    private static weak var window: NSWindow?

    /// If it's still there, it's under what opens now.
    static func goUnder(_ level: NSWindow.Level) {
        guard let window, window.level.rawValue >= level.rawValue else { return }
        window.level = NSWindow.Level(rawValue: level.rawValue - 1)
    }

    /// macOS makes the window taller for a longer ticket, but not shorter again for a shorter one, which then hung in the middle
    /// of it, away from the menu bar. This is the window without the empty room, its top where it was, or nil when it fits.
    static func snug(_ window: NSRect, to ticket: NSSize) -> NSRect? {
        let height = ticket.height.rounded(.up)
        // (Only a window that's just for the ticket. In the pictures of it, it's part of a bigger one.)
        guard height > 0, abs(window.width - ticket.width) < 1, window.height > height + 0.5 else { return nil }
        return NSRect(x: window.minX, y: window.maxY - height, width: window.width, height: height)
    }

    /// Behind the ticket and as big as it: knows which window it's in, and keeps that as tall as the ticket.
    struct Mark: NSViewRepresentable {
        final class Finder: NSView {
            private var waiting = false

            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                let opened = NSWindow.didBecomeKeyNotification
                NotificationCenter.default.removeObserver(self, name: opened, object: nil)
                guard let window else { return }
                MenuBarWindow.window = window
                // (It can get shorter while it's closed, too.)
                NotificationCenter.default.addObserver(self, selector: #selector(fitSoon), name: opened, object: window)
            }

            override func setFrameSize(_ newSize: NSSize) {
                super.setFrameSize(newSize)
                fitSoon()
            }

            /// Right after SwiftUI has put everything in its place.
            @objc private func fitSoon() {
                guard !waiting else { return }
                waiting = true
                DispatchQueue.main.async { [weak self] in
                    self?.waiting = false
                    self?.fit()
                }
            }

            private func fit() {
                guard let window, window.isVisible, let frame = MenuBarWindow.snug(window.frame, to: bounds.size) else { return }
                window.setFrame(frame, display: true)
            }

            override func hitTest(_ point: NSPoint) -> NSView? { nil }
        }

        func makeNSView(context: Context) -> Finder { Finder() }
        func updateNSView(_ view: Finder, context: Context) {}
    }
}

// MARK: - The symbols under it

/// Your paper forward and the timer on the left; Listy itself on the right.
private struct MenuBarTools: View {
    @EnvironmentObject var engine: SyncEngine
    /// What opens takes over from the ticket, which would stay in front of it.
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: Space.s) {
            PeekTool()
            if let cook = AppModel.shared.cook { StartTimerTool(cook: cook) }
            Spacer(minLength: 0)
            IconButton(symbol: "arrow.clockwise", name: "Refresh. " + engine.subtitle, size: 30) { AppModel.shared.refresh() }
            IconButton(symbol: "macwindow", name: "Open Listy", size: 30) {
                AppModel.shared.open()
                dismiss()
            }
            IconButton(symbol: "gearshape", name: "Settings", size: 30) {
                AppModel.shared.settings()
                dismiss()
            }
            IconButton(symbol: "power", name: "Quit Listy", size: 30) { AppModel.shared.quit() }
        }
    }
}

/// Brings your paper in front of everything, or puts it back.
private struct PeekTool: View {
    @ObservedObject private var peek = Peek.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        IconButton(symbol: peek.up ? "square.stack.3d.up.fill" : "square.stack.3d.up",
                   name: peek.up ? "Put your paper back" : "Bring your paper forward",
                   keys: peek.shortcut == .off ? nil : peek.shortcut.title, prominent: true, size: 30) {
            peek.toggle()
            dismiss()
        }
    }
}

/// Starts the focus timer. While one is going it's on the ticket, with buttons of its own, so this steps aside. (A view of
/// its own, so the timer redraws only this.)
private struct StartTimerTool: View {
    @ObservedObject var cook: CookTimer

    var body: some View {
        if cook.isIdle {
            IconButton(symbol: "timer", name: "Start the focus timer (" + CookTimer.words(cook.minutes) + ")", size: 30) { AppModel.shared.startTimer() }
        }
    }
}

// MARK: - For the release checks

/// The panel as it looks in Light and Dark Mode, and the icon on both menu bars, with a count
/// and with the timer.
struct MenuBarFrames: View {
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            side(.light, back: Color(hex: 0xECEDEF))
            side(.dark, back: Color(hex: 0x26292D))
        }
    }

    private func side(_ scheme: ColorScheme, back: Color) -> some View {
        VStack(spacing: 24) {
            HStack(spacing: 22) {
                Image(nsImage: MenuBarIcon.image)
                Image(nsImage: MenuBarIcon.image(with: "3"))
                Image(nsImage: MenuBarIcon.image(with: MenuBarClock.text(2984), widest: MenuBarClock.widest(3000)))
                Image(nsImage: MenuBarIcon.image).resizable().frame(width: 72, height: 72)
            }
            .foregroundStyle(.primary)
            MenuBarPanel()
        }
        .padding(30)
        .background(back)
        .modifier(RailLookHere())
        .environment(\.colorScheme, scheme)
    }
}
