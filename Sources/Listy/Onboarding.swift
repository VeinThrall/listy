import SwiftUI
import AppKit

/// The first time Listy opens: connect your calendars, pick a look, and two things to know. Nothing here is required: the
/// arrow always goes on, ✕ skips the rest, and all of it can be changed later.
struct OnboardingView: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var apple: AppleCalendarService
    @ObservedObject private var peek = Peek.shared
    @Environment(\.railLook) private var look

    enum Step: Int, CaseIterable {
        case connect, look, ready

        /// For screenshots: `--demo-onboarding ready`.
        static func shot(_ name: String) -> Step? {
            switch name {
            case "connect": return .connect
            case "look": return .look
            case "ready": return .ready
            default: return nil
            }
        }

        /// The one before (-1) or after (1), if there is one.
        func next(_ by: Int) -> Step? {
            let i = rawValue + by
            return Step.allCases.indices.contains(i) ? Step.allCases[i] : nil
        }

        var title: String {
            switch self {
            case .connect: return "Welcome to Listy"
            case .look: return "How would you like your tasks?"
            case .ready: return "Two things to know"
            }
        }
    }

    @State private var step: Step = .connect

    /// As tall as the page with the most to pick from: both kinds of paper, and all of their looks. (It's no taller than
    /// Listy's smallest window.)
    static let size = CGSize(width: 700, height: 676)
    /// What's left for a page between the title and the arrows. (testTheSetupFitsItsFullestPage)
    static let page: CGFloat = size.height - (Space.xxl + title + Space.xl) - (Space.xl + arrow + Space.xl)
    private static let title: CGFloat = 36, arrow: CGFloat = 40

    var body: some View {
        VStack(spacing: 0) {
            top
            Group {
                switch step {
                case .connect: hung { connect }
                case .look: LookPicker().padding(.horizontal, Space.xxl)
                case .ready: hung { ready }
                }
            }
            .transition(.opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            bottom
        }
        .frame(width: Self.size.width, height: Self.size.height)
        // (A room you pick here changes the colors. Everything's drawn again, and you're still at the same step.)
        .id(store.config.colorsID)
        .modifier(RailLookHere())
        .interactiveDismissDisabled()
        .onAppear {
            if let shot = Demo.argument("--demo-onboarding").flatMap(Step.shot) { step = shot }
        }
    }

    // MARK: Around every step

    /// The pages with little on them: it hangs a little above the middle, and not right under the title.
    private func hung<Few: View>(@ViewBuilder _ few: () -> Few) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            few()
            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
    }

    private var top: some View {
        HStack(alignment: .center, spacing: Space.l) {
            Text(step.title)
                .font(.system(size: 26, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if step != .ready {
                // (Without the Esc key: one stray press skipped all of it.)
                IconButton(symbol: "xmark", name: "Skip the setup", action: finish)
            }
        }
        .frame(minHeight: Self.title)
        .padding(EdgeInsets(top: Space.xxl, leading: Space.xxl, bottom: Space.xl, trailing: Space.xxl))
    }

    private var bottom: some View {
        ZStack {
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { s in
                    Capsule()
                        .fill(s == step ? Theme.accent : Color.primary.opacity(0.15))
                        .frame(width: s == step ? 18 : 6, height: 6)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
            HStack {
                if step != .connect {
                    IconButton(symbol: "chevron.left", name: "Back", size: Self.arrow, action: back)
                }
                Spacer()
                IconButton(symbol: step == .ready ? "checkmark" : "arrow.right", name: forward,
                           prominent: step != .connect || connected, size: Self.arrow, action: next)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, Space.xxl)
        .padding(.vertical, Space.xl)
    }

    /// What the arrow does, when you point at it.
    private var forward: String {
        switch step {
        case .connect: return connected ? "Next" : "Skip for now"
        case .look: return "Next"
        case .ready: return "Start"
        }
    }

    private func back() {
        guard let before = step.next(-1) else { return }
        withAnimation(.easeOut(duration: 0.18)) { step = before }
    }

    private func next() {
        // (One step for a double click: the arrow is at the same place on the next one.)
        if let click = NSApp.currentEvent, click.type == .leftMouseUp, click.clickCount == 2 { return }
        // The look that's picked when you go on is yours, on the Tasks page and on the desktop.
        if step == .look { LookQuestion.answer(&store.config) }
        guard let after = step.next(1) else {
            finish()
            return
        }
        withAnimation(.easeOut(duration: 0.18)) { step = after }
    }

    private func finish() {
        var c = store.config
        // (Skipped before the pictures: Listy doesn't ask again. If you'd picked a look before, it stays.)
        if !c.lookAsked { LookQuestion.answer(&c) }
        c.onboardingDone = true
        store.config = c
        Sounds.play(.serve)
        Task { await engine.refresh() }
    }

    // MARK: Connect

    private var connected: Bool { apple.hasAccess && store.config.appleEnabled }

    private var connect: some View {
        VStack(spacing: Space.xl) {
            SetupRail {
                source("calendar", "Calendars", "iCloud, Google, Outlook", seed: 23, done: connected) { allow }
            }
            Label("Listy only reads them. Everything stays on this Mac.", systemImage: "lock.shield")
                .font(.callout)
                .foregroundStyle(Theme.quiet)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var allow: some View {
        if apple.isDenied {
            Button("Open System Settings") { AppleCalendarService.openPrivacySettings() }
                .buttonStyle(PillButtonStyle())
                .help("Turn on Listy under Privacy & Security, Calendars")
        } else {
            Button("Allow") {
                Task {
                    await apple.requestAccess()
                    if apple.hasAccess { store.config.appleEnabled = true }
                }
            }
            .buttonStyle(PillButtonStyle(prominent: true))
        }
    }

    /// One thing to connect, on a ticket: its symbol, its name and one button. Once it's connected, it's ticked.
    private func source<Action: View>(_ symbol: String, _ name: String, _ what: String, seed: Int, done: Bool,
                                      @ViewBuilder action: () -> Action) -> some View {
        let button = action(), style = look.ticket
        return SetupTicket(seed: seed) {
            Image(systemName: symbol)
                .font(.system(size: 42))
                .foregroundStyle(Theme.ink)
                .frame(height: 74)
                .accessibilityHidden(true)
            VStack(spacing: 3) {
                Text(name).font(style.font(16, weight: .bold))
                Text(what).font(style.font(10.5)).opacity(style.faint(0.65))
            }
            .multilineTextAlignment(.center)
            TicketRule()
            ZStack {
                if done { ConnectedTick() } else { button }
            }
            .frame(minHeight: 40)
        }
    }

    // MARK: Two things to know

    private var ready: some View {
        SetupRail {
            SetupTicket(seed: 8) {
                if peek.shortcut == .off {
                    Image(systemName: "sidebar.right").font(.system(size: 42)).foregroundStyle(Theme.ink).frame(height: 74)
                    lesson("The tab at the screen's edge brings your tasks in front")
                } else {
                    HStack(spacing: 6) {
                        ForEach(peek.shortcut.caps) { KeyCap(cap: $0) }
                    }
                    .frame(height: 74)
                    .accessibilityElement()
                    .accessibilityLabel(peek.shortcut.caps.map(\.spoken).joined(separator: ", "))
                    lesson("Your tasks, in front of everything")
                }
            }
            SetupTicket(seed: 31) {
                MenuBarPicture().frame(height: 74)
                lesson("Always up here, in the menu bar")
            }
        }
    }

    private func lesson(_ words: String) -> some View {
        Text(words)
            .font(look.ticket.font(12.5, weight: .semibold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .top)
    }
}

// MARK: - Its rail

/// The setup's own piece of rail, with a ticket for each thing on it.
private struct SetupRail<Tickets: View>: View {
    @ViewBuilder let pair: () -> Tickets

    var body: some View {
        VStack(spacing: 0) {
            RailBar(inset: Space.xl).frame(height: 24)
            HStack(alignment: .top, spacing: Space.xxl) { pair() }
                // (Their clips sit in the rail's groove.)
                .padding(.top, -14)
        }
    }
}

/// One of its tickets, in its clip.
private struct SetupTicket<Words: View>: View {
    let seed: Int
    @ViewBuilder let words: () -> Words
    @Environment(\.railLook) private var look

    var body: some View {
        VStack(spacing: 0) {
            RailClip().zIndex(1)
            VStack(spacing: Space.m) { words() }
                .padding(EdgeInsets(top: Space.xl, leading: Space.l, bottom: Space.xl, trailing: Space.l))
                .frame(width: 250)
                .foregroundStyle(look.ticket.print)
                .background(TicketPaper(seed: seed))
                // Paper is white in Dark Mode too, and so are the colors on it.
                .environment(\.colorScheme, .light)
                .padding(.top, -6)
        }
    }
}

/// Connected: ticked in red pen, like everything that's done.
private struct ConnectedTick: View {
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.railLook) private var look

    var body: some View {
        ZStack {
            HandBox().stroke(look.ticket.print.opacity(0.7), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            HandTick()
                .trim(from: 0, to: drawn || reduceMotion ? 1 : 0)
                .stroke(look.ticket.pen, style: StrokeStyle(lineWidth: 3.6, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 28, height: 28)
        .contentShape(Rectangle())
        .onAppear { withAnimation(.easeOut(duration: 0.3)) { drawn = true } }
        .help("Connected")
        .accessibilityElement()
        .accessibilityLabel("Connected")
    }
}

// MARK: - Its pictures

extension PeekKey {
    /// One key of a Mac's keyboard: the sign on it, and the word.
    struct Cap: Identifiable {
        let sign: String
        let word: String
        var id: String { sign + word }
        var spoken: String { word.isEmpty ? sign : word }

        static let control = Cap(sign: "\u{2303}", word: "control")
        static let option = Cap(sign: "\u{2325}", word: "option")
        static let shift = Cap(sign: "\u{21E7}", word: "shift")
        static let space = Cap(sign: "", word: "space")
    }

    /// The keys to press together.
    var caps: [Cap] {
        switch self {
        case .space: return [.control, .option, .space]
        case .letter: return [.control, .option, Cap(sign: "L", word: "")]
        case .shiftSpace: return [.shift, .option, .space]
        case .off: return []
        }
    }
}

/// A key, printed the way it is on a Mac: its sign at the top right, its word at the bottom left.
private struct KeyCap: View {
    let cap: PeekKey.Cap

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        ZStack {
            Text(cap.sign)
                .font(.system(size: 13, weight: .medium))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: cap.word.isEmpty ? .center : .topTrailing)
            Text(cap.word)
                .font(.system(size: 9, weight: .medium))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: cap.sign.isEmpty ? .center : .bottomLeading)
        }
        .padding(6)
        .frame(width: cap.sign.isEmpty ? 84 : 48, height: 46)
        .foregroundStyle(Color(hex: 0x2A2D31))
        .background(shape.fill(LinearGradient(colors: [Color.white, Color(hex: 0xECEEF1)], startPoint: .top, endPoint: .bottom)))
        .overlay(shape.strokeBorder(Color.black.opacity(0.16), lineWidth: 0.8))
        .shadow(color: Color.black.opacity(0.24), radius: 0.5, y: 1.6)
    }
}

/// The end of the menu bar, with your pointer on Listy's ticket.
private struct MenuBarPicture: View {
    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                Image(nsImage: MenuBarIcon.image)
                Text("3").font(.system(size: 13, weight: .medium))
            }
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(Theme.accent.opacity(0.2), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "cursorarrow")
                    .font(.system(size: 17, weight: .medium))
                    .shadow(color: Color.white, radius: 1)
                    .offset(x: 6, y: 15)
            }
            Image(systemName: "wifi")
            Image(systemName: "magnifyingglass")
            Text("9:41").monospacedDigit()
        }
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(Color(hex: 0x2A2D31))
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(Color(hex: 0xE6EAEE), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.black.opacity(0.1), lineWidth: 0.8))
        .accessibilityHidden(true)
    }
}
