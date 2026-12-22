import SwiftUI
import AppKit

// The menu bar: Listy's icon with how much is due (or the focus timer, while it runs), and the little ticket that
// hangs from a rail when you click it.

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
}

/// What the menu bar shows: the icon, and next to it the focus timer while it runs, or how many tasks are due today or
/// late.
struct MenuBarLabel: View {
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var cook: CookTimer
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let soon = kitchen.today.count + kitchen.missed.count
        Group {
            if cook.running {
                label(CookTimer.clock(cook.left)).accessibilityLabel("Listy, focus timer, \(CookTimer.clock(cook.left)) left")
            } else if soon > 0 {
                label("\(soon)").accessibilityLabel("Listy, \(soon) due today or late")
            } else {
                Image(nsImage: MenuBarIcon.image).accessibilityLabel("Listy")
            }
        }
        .onAppear {
            // The menu bar is always there, so it's the one place that can always reopen the main window.
            let open = openWindow
            AppModel.shared.openMain = { open(id: "main") }
        }
    }

    private func label(_ text: String) -> some View {
        Label { Text(text).monospacedDigit() } icon: { Image(nsImage: MenuBarIcon.image) }
            .labelStyle(.titleAndIcon)
    }
}

// MARK: - The panel

/// The next few tasks printed on a ticket under a steel rail, each with a check mark, and a row of icons below.
struct MenuBarPanel: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var kitchen: Kitchen

    static let shown = 5

    var body: some View {
        let cal = store.calendar
        let now = Date()
        let coming = kitchen.open.filter { $0.due(cal: cal) > now }
        VStack(spacing: Space.l) {
            VStack(spacing: 0) {
                SteelRail(inset: 0, brackets: false)
                    // The balls that hold the ticket, in the rail's groove.
                    .overlay(alignment: .bottom) {
                        HStack {
                            RailBall()
                            Spacer()
                            RailBall()
                        }
                        .padding(.horizontal, 58)
                        .offset(y: 4)
                    }
                    .zIndex(1)
                ticket(Array(coming.prefix(Self.shown)), more: coming.count - Self.shown, cal: cal, now: now)
                    .padding(.horizontal, 12)
                    .padding(.top, -4)
            }
            buttons
        }
        .padding(Space.l)
        .frame(width: 344)
    }

    // MARK: The ticket

    private func ticket(_ next: [DeadlineGroup], more: Int, cal: Calendar, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            heading
            DashedRule()
            if next.isEmpty {
                Text("Nothing due. Enjoy the break.")
                    .font(.receipt(11.5))
                    .padding(.vertical, 6)
            }
            ForEach(next) { g in
                row(g, cal: cal, now: now).transition(.opacity)
            }
            if more > 0 {
                DashedRule()
                Button { AppModel.shared.show(.orders) } label: {
                    Text("+ \(more) MORE").font(.receipt(10, weight: .bold)).opacity(0.65)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("See every task")
            }
        }
        .foregroundStyle(Ink.print)
        .padding(EdgeInsets(top: 16, leading: 14, bottom: 18, trailing: 14))
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(ReceiptPaper(seed: 11))
        .animation(.easeInOut(duration: 0.22), value: next.map(\.id))
        // Printed paper is light in Dark Mode too, and so are its buttons.
        .environment(\.colorScheme, .light)
    }

    private var heading: some View {
        HStack(spacing: 6) {
            Text("UP NEXT").font(.receipt(12, weight: .heavy))
            if !kitchen.missed.isEmpty {
                Button { AppModel.shared.show(.orders) } label: {
                    Text("\(kitchen.missed.count) LATE")
                        .font(.receipt(10, weight: .bold))
                        .foregroundStyle(Ink.red)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Ink.red.opacity(0.7), lineWidth: 1))
                        .rotationEffect(.degrees(-2))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(kitchen.missed.count) late: see them")
                .accessibilityLabel("\(kitchen.missed.count) late")
            }
            Spacer(minLength: 0)
            if engine.syncing {
                ProgressView().controlSize(.small).frame(width: 28, height: 26)
            } else {
                Button { Task { await engine.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(PrintedIconStyle())
                    .help("Refresh. " + engine.subtitle)
                    .accessibilityLabel("Refresh")
            }
            Button { DeskActions.newNote(engine: engine, store: store, near: nil) } label: { Image(systemName: "plus") }
                .buttonStyle(PrintedIconStyle())
                .help("New note on your desktop")
                .accessibilityLabel("New note on your desktop")
        }
    }

    private func row(_ g: DeadlineGroup, cal: Calendar, now: Date) -> some View {
        let fmt = Fmt(tz: store.timeZone)
        let due = g.due(cal: cal)
        let when = fmt.string(g.start, g.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a")
        return HStack(alignment: .top, spacing: 4) {
            HandCheckButton(ink: Ink.print, tickInk: Ink.red, size: 17, help: "Done") { completions.toggle(g, cal: cal) }
                .disabled(g.done)
                .padding(EdgeInsets(top: -5, leading: -6, bottom: -6, trailing: 0))
            Button { AppModel.shared.showTask(g.taskKey) } label: {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(g.title)
                            .font(.receipt(12, weight: .semibold))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Text(Countdown.text(to: due, now: now).uppercased())
                            .font(.receipt(9.5, weight: .bold))
                            .foregroundStyle(PaperDue.ink(due: due, undated: g.undated, now: now))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    Text(metaLine(g.course, when)).font(.receipt(9.5)).opacity(0.6).lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Details")
        }
    }

    // MARK: Below it

    private var buttons: some View {
        HStack(spacing: Space.s) {
            Button { AppModel.shared.show(.today) } label: { Label("Open Listy", systemImage: "macwindow") }
                .buttonStyle(PillButtonStyle(prominent: true))
            Spacer()
            FocusTimerButton()
            Menu { DeskMenuItems() } label: { icon("menubar.dock.rectangle") }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(RoundIconStyle())
                .fixedSize()
                .help("On your desktop")
                .accessibilityLabel("On your desktop")
            SettingsLink { icon("gearshape") }
                .buttonStyle(RoundIconStyle())
                .help("Settings")
                .accessibilityLabel("Settings")
            IconButton(symbol: "power", name: "Quit Listy", size: 28) { NSApp.terminate(nil) }
        }
    }

    /// Drawn like an IconButton, for controls that can't be one.
    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .frame(width: 28, height: 28)
    }
}

/// Starts the focus timer from the menu bar, or pauses it. (A view of its own, so the ticking redraws only this.)
private struct FocusTimerButton: View {
    @EnvironmentObject var cook: CookTimer

    var body: some View {
        IconButton(symbol: cook.running ? "pause.fill" : "timer", name: name, tint: cook.running ? Theme.accent : nil, size: 28) {
            if cook.running {
                cook.pause()
            } else {
                if cook.finished { cook.reset() }
                cook.start()
            }
        }
    }

    private var name: String {
        if cook.running { return "Pause the focus timer" }
        return cook.started ? "Carry on with the focus timer" : "Start the focus timer (\(cook.minutes) minutes)"
    }
}

/// For the release checks only: the panel as it looks in Light and Dark Mode, and the icon on both menu bars.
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
                HStack(spacing: 4) {
                    Image(nsImage: MenuBarIcon.image)
                    Text("3")
                }
                Image(nsImage: MenuBarIcon.image).resizable().frame(width: 72, height: 72)
            }
            .foregroundStyle(.primary)
            .font(.system(size: 13, weight: .medium))
            MenuBarPanel()
        }
        .padding(30)
        .background(back)
        .environment(\.colorScheme, scheme)
    }
}
