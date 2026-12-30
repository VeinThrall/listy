import SwiftUI
import EventKit

/// Your calendars: how they're doing, and one button. The rest of what you can change is behind the sliders.
struct ConnectionsView: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    /// The settings as they were when you came here.
    @State private var before: Config?

    /// Listy only reads, unless you let it add events.
    private var promise: String {
        store.config.appleWriteEnabled ? "Listy reads them, and adds events when you ask it to. Everything stays on this Mac."
                                       : "Listy only reads them. Everything stays on this Mac."
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                CalendarsRow()
                    .card(padding: 0)
                Label(promise, systemImage: "lock.shield")
                    .font(.callout)
                    .foregroundStyle(Theme.quiet)
                    .fixedSize(horizontal: false, vertical: true)
                    .readable()
                    .padding(.horizontal, Space.l)
            }
            .padding(Space.page)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { before = store.config }
        // What you changed here shows when you leave, not at the next sync.
        .onDisappear {
            guard let before, before != store.config else { return }
            Task { await engine.refresh() }
        }
    }
}

// MARK: - A row

/// How a source is doing: a symbol, and a word or two.
private struct SourceMood {
    let symbol: String
    let name: String
    let color: Color

    static func on(_ name: String) -> SourceMood { SourceMood(symbol: "checkmark.circle.fill", name: name, color: Theme.accent) }
    static func off(_ name: String) -> SourceMood { SourceMood(symbol: "circle.dashed", name: name, color: Theme.quiet) }
    static func trouble(_ name: String) -> SourceMood { SourceMood(symbol: "exclamationmark.circle.fill", name: name, color: Theme.late) }
}

/// A source as one row: what it is, how it's doing, the one thing to do next, and the sliders for its options.
private struct ConnectionRow<Action: View, Options: View>: View {
    let symbol: String
    let title: String
    let state: SourceMood
    /// What went wrong.
    var problem: String? = nil
    @Binding var open: Bool
    @ViewBuilder let action: () -> Action
    @ViewBuilder let options: () -> Options

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 36, height: 36)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    HStack(spacing: 5) {
                        Image(systemName: state.symbol).foregroundStyle(state.color)
                        Text(state.name).foregroundStyle(Theme.quiet)
                    }
                    .font(.system(size: 12.5))
                    .accessibilityElement(children: .combine)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.m)
                action()
                IconButton(symbol: "slider.horizontal.3", name: open ? "Hide the options" : "Options", tint: open ? Theme.accent : nil) {
                    withAnimation(.easeOut(duration: 0.18)) { open.toggle() }
                }
            }
            if let problem {
                Text(problem).font(.callout).foregroundStyle(Theme.gold).fixedSize(horizontal: false, vertical: true)
            }
            if open {
                options()
                    .font(.callout)
                    .padding(.top, Space.xs)
                    .transition(.opacity)
            }
        }
        .padding(Space.l)
    }
}

/// An option you turn on or off: its symbol, its name, and one line about it when there's something to know.
private struct OptionSwitch: View {
    let title: String
    let symbol: String
    var detail: String? = nil
    @Binding var on: Bool

    var body: some View {
        Toggle(isOn: $on) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Image(systemName: symbol).foregroundStyle(Theme.ink).frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    if let detail { HelpText(detail) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .tint(Theme.accent)
    }
}

// MARK: - Calendars

struct CalendarsRow: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var apple: AppleCalendarService
    @EnvironmentObject var engine: SyncEngine
    @State private var open = false

    var body: some View {
        ConnectionRow(symbol: "calendar", title: "Calendars", state: state, problem: engine.status[.apple]?.trouble, open: $open, action: { button }) {
            options
        }
    }

    private var denied: Bool { apple.status == .denied || apple.status == .restricted }

    private var state: SourceMood {
        if denied { return .trouble("Not allowed") }
        if !apple.hasAccess { return .off("Not connected") }
        if !store.config.appleEnabled { return .off("Off") }
        let n = store.config.appleCalendarIDs.count
        return .on(n == 0 ? "All calendars" : (n == 1 ? "1 calendar" : "\(n) calendars"))
    }

    @ViewBuilder private var button: some View {
        if apple.hasAccess {
            Toggle("Show calendar events", isOn: $store.config.appleEnabled)
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(Theme.accent)
                .help("Show your calendar events in Listy")
        } else if denied {
            Button("Open System Settings") { AppleCalendarService.openPrivacySettings() }
                .buttonStyle(PillButtonStyle(prominent: true))
                .help("Turn on Listy under Privacy & Security, Calendars")
        } else {
            Button("Allow") {
                Task {
                    await apple.requestAccess()
                    if apple.hasAccess { store.config.appleEnabled = true }
                    await engine.refresh()
                }
            }
            .buttonStyle(PillButtonStyle(prominent: true))
        }
    }

    private var options: some View {
        let cals = apple.calendars()
        return VStack(alignment: .leading, spacing: Space.m) {
            if apple.hasAccess && store.config.appleEnabled {
                chips(cals)
                OptionSwitch(title: "Let Listy add and edit events", symbol: "square.and.pencil", on: $store.config.appleWriteEnabled)
            }
            Button { addAccount() } label: { Label("Add Google or Outlook", systemImage: "plus") }
                .buttonStyle(PillButtonStyle())
                .help("In System Settings → Internet Accounts. Its calendars show up here by themselves.")
        }
    }

    private func addAccount() {
        guard let u = URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension") else { return }
        NSWorkspace.shared.open(u)
    }

    private func chips(_ cals: [EKCalendar]) -> some View {
        let accounts = Dictionary(grouping: cals) { ($0.source as EKSource?)?.title ?? "Other" }
        let picked = store.config.appleCalendarIDs
        return VStack(alignment: .leading, spacing: Space.s) {
            ForEach(accounts.keys.sorted(), id: \.self) { account in
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(account).font(.caption.weight(.semibold)).foregroundStyle(Theme.quiet)
                    FlowChips(items: accounts[account] ?? []) { c in
                        CalendarChip(name: c.title, color: Color(nsColor: c.color ?? .gray),
                                     on: picked.isEmpty || picked.contains(c.calendarIdentifier)) {
                            toggle(c.calendarIdentifier, all: cals)
                        }
                    }
                }
            }
        }
    }

    /// The first click hides just that calendar; later clicks add or remove. All of them is the same as no choice.
    private func toggle(_ id: String, all: [EKCalendar]) {
        var ids = store.config.appleCalendarIDs
        if ids.isEmpty {
            ids = all.map(\.calendarIdentifier).filter { $0 != id }
        } else if let i = ids.firstIndex(of: id) {
            ids.remove(at: i)
        } else {
            ids.append(id)
        }
        if ids.count == all.count { ids = [] }
        store.config.appleCalendarIDs = ids
    }
}

/// A calendar to show or not: its color, its name, and a check mark when it shows.
private struct CalendarChip: View {
    let name: String
    let color: Color
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(color)
                Text(name).lineLimit(1).truncationMode(.middle)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, Space.s + 2)
            .frame(height: 26)
            .background(on ? Theme.accentSoft : Theme.fill, in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Theme.accent.opacity(0.35) : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Chips that wrap onto new lines.
struct FlowChips<Item: Hashable, Face: View>: View {
    let items: [Item]
    @ViewBuilder let chip: (Item) -> Face

    var body: some View {
        FlowLayout(spacing: Space.s) {
            ForEach(items, id: \.self) { chip($0) }
        }
    }
}

/// Lays children out left to right, wrapping to a new line when the row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += row + spacing
                row = 0
            }
            x += size.width + spacing
            row = max(row, size.height)
        }
        return CGSize(width: width, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += row + spacing
                row = 0
            }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}
