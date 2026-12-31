import SwiftUI

// How your tasks look, picked by picture: a rail, sticky notes or both, which rail, and whether they're on the desktop too.
// It's one choice for the Tasks page and the desktop. The same picker is in Settings, in the setup, in the question asked
// once, and (smaller) behind the button at the top of the Tasks page.

// MARK: - One choice

extension Config {
    /// How your tasks hang, on the Tasks page and on the desktop together.
    var paper: TasksView {
        get { tasksView }
        set {
            tasksView = newValue
            deskView = newValue
        }
    }

    /// Whether they're on the desktop too. Put there, they look the way they do on the Tasks page.
    var paperOnDesktop: Bool {
        get { taskNotesOnDesktop }
        set {
            taskNotesOnDesktop = newValue
            if newValue { deskView = tasksView }
        }
    }

    /// The desktop's menu: how your tasks look there, or off. Picking a look there changes the Tasks page with it.
    var deskPaper: DeskChoice {
        get { deskChoice }
        set {
            deskChoice = newValue
            if newValue != .off { tasksView = deskView }
        }
    }

    /// Whether there's a rail anywhere, so its look matters and done tickets have a spike to go to.
    var hasRail: Bool { paper != .notes || (taskNotesOnDesktop && deskView != .notes) }

    /// Whether there's a spike anywhere to burn: the rail's, or the one on the desktop for the printer's receipts.
    var hasSpike: Bool { hasRail || deskPrinter }

    /// Whether you've been asked how your tasks should look. (It used to be two questions; an answer to either counts.)
    var lookAsked: Bool {
        get { tasksViewAsked || deskAsked }
        set {
            tasksViewAsked = newValue
            deskAsked = newValue
        }
    }
}

extension TasksView {
    /// Its name where there's little room.
    var short: String { self == .both ? "Both" : title }

    /// What it does, for when you point at it.
    var tip: String {
        switch self {
        case .rail: return "Every task is a ticket. Done ones go on the spike."
        case .notes: return "Every task is a sticky note. Done ones burn."
        case .both: return "Your calendars are tickets, your own tasks are sticky notes."
        }
    }
}

extension RailLook {
    /// What it is, for when you point at it.
    var tip: String {
        switch self {
        case .kitchen: return "A steel order rail, with a spike for done tickets."
        case .board: return "A maple board with copper hooks."
        case .whites: return "A chef's jacket, in your school's color."
        case .cafe: return "Birch, brass and morning light. Done tickets become coffee beans in a jar."
        case .tiles: return "Green tiles and a steel rail. Done tickets go on the spike."
        case .pastry: return "A pastry for every kind of task. Done ones go into a box."
        case .evening: return "Walnut and lamplight, always dark. Done tickets are stamps on a coffee card."
        }
    }
}

// MARK: - The picker

/// Short rows of pictures you simply click: how your tasks look, and then which notes and which rail (or a whole room around
/// it). Then a switch for the desktop. A click applies at once.
struct LookPicker: View {
    enum Size { case full, compact }

    var size: Size = .full
    @EnvironmentObject var store: ConfigStore
    @ObservedObject private var change = RoomChange.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private var compact: Bool { size == .compact }

    var body: some View {
        let rail = store.config.hasRail, notes = store.config.hasNotes
        VStack(alignment: .leading, spacing: compact ? Space.m : Space.l) {
            systems
            if notes { styles.transition(slide) }
            if rail { looks.transition(slide) }
            DeskSwitch()
        }
        .animation(.easeOut(duration: 0.2), value: [rail, notes])
        .environment(\.railPlace, .small)
        // (The ring and the check mark are in the room's color.)
        .id(store.config.colorsID)
        // (The other rooms' pictures are only needed here.)
        .onDisappear { RoomArt.keepOnly(store.config.room?.look) }
    }

    /// The rails slide out from under the first row.
    private var slide: AnyTransition {
        reduceMotion ? .opacity : .offset(y: -14).combined(with: .opacity)
    }

    private var systems: some View {
        row("How your tasks look") {
            ForEach(TasksView.allCases) { v in
                LookCard(name: v.short, symbol: v.symbol, tip: v.tip, chosen: store.config.paper == v, height: compact ? 66 : 112,
                         compact: compact, action: { pick { $0.paper = v } }) {
                    SystemPicture(system: v, notes: store.config.notesStyle, listPaper: store.config.listPaper)
                }
            }
        }
        .railLook(store.config.railLook, scheme, black: store.config.appearance == .black)
    }

    private var styles: some View {
        row("Your notes") {
            ForEach(NotesStyle.allCases) { s in
                LookCard(name: s.title, symbol: s.symbol, tip: s.tip, chosen: store.config.notesStyle == s, height: compact ? 62 : 100,
                         compact: compact, action: { pick { $0.notesStyle = s } }) {
                    NotesPicture(style: s, listPaper: store.config.listPaper)
                }
            }
        }
        .railLook(store.config.railLook, scheme, black: store.config.appearance == .black)
    }

    /// Another rail, or a whole room around it.
    private var looks: some View {
        VStack(alignment: .leading, spacing: compact ? Space.m : Space.l) {
            row("The rail's look") { ForEach(RailLook.bars) { look($0) } }
            // (Four next to each other would be too narrow for the small picker.)
            ForEach(compact ? [Array(RailLook.rooms.prefix(2)), Array(RailLook.rooms.dropFirst(2))] : [RailLook.rooms], id: \.self) { few in
                row("A room for your tasks") { ForEach(few) { look($0) } }
            }
        }
    }

    private func look(_ l: RailLook) -> some View {
        LookCard(name: l.title, tip: l.tip, chosen: (change.next ?? store.config.railLook) == l, height: compact ? 56 : 92,
                 compact: compact, action: { open(l) }) {
            RailPicture()
        }
        .railLook(l, scheme, black: store.config.appearance == .black)
    }

    private func open(_ l: RailLook) {
        Sounds.play(.toggleOn)
        change.go(to: l, in: store)
    }

    private func row<Cards: View>(_ name: String, @ViewBuilder _ cards: () -> Cards) -> some View {
        HStack(alignment: .top, spacing: compact ? Space.s : Space.m) { cards() }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(name)
    }

    private func pick(_ change: (inout Config) -> Void) {
        Sounds.play(.toggleOn)
        change(&store.config)
    }
}

/// Whether your tasks sit on the desktop too.
private struct DeskSwitch: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        Toggle(isOn: $store.config.paperOnDesktop) {
            SettingLabel("On the desktop", "menubar.dock.rectangle")
                .font(.system(size: 13, weight: .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .tint(Theme.accent)
        .help("Your tasks sit on the desktop too, behind your windows")
        .onChange(of: store.config.taskNotesOnDesktop) { _, on in Sounds.play(on ? .toggleOn : .toggleOff) }
    }
}

// MARK: - A card

/// One look to pick: its picture with its name under it. The one you have wears a ring and a check mark; the others lift a
/// little under your pointer.
private struct LookCard<Art: View>: View {
    let name: String
    var symbol: String? = nil
    let tip: String
    let chosen: Bool
    let height: CGFloat
    let compact: Bool
    let action: () -> Void
    @ViewBuilder let art: () -> Art
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.railLook) private var look

    var body: some View {
        Button(action: action) {
            VStack(spacing: compact ? 5 : Space.s) {
                tile
                label
            }
            .contentShape(Rectangle())
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.14)) { hovering = h } }
        .animation(.easeOut(duration: 0.15), value: chosen)
        .help(tip)
        .accessibilityLabel(name)
        .accessibilityHint(tip)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var tile: some View {
        let shape = RoundedRectangle(cornerRadius: compact ? Radius.m : Radius.m + 2, style: .continuous)
        let lifted = hovering && !chosen
        return shape.fill(Theme.page)
            // The same wall the rail hangs on, on the Tasks page. (Its own rounded corners are out of sight.)
            .overlay {
                if let room = look.room {
                    RoomSmall(room: room)
                } else {
                    KitchenPass().padding(.horizontal, -Space.l - Space.m).padding(.vertical, -Space.m)
                }
            }
            .overlay { art() }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(lifted ? 0.22 : 0.1), lineWidth: 0.8))
            .overlay { if chosen { ring } }
            .overlay(alignment: .topTrailing) { if chosen { check } }
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .shadow(color: Color.black.opacity(lifted ? 0.18 : 0), radius: 7, y: 4)
            .offset(y: lifted && !reduceMotion ? -2 : 0)
    }

    private var ring: some View {
        RoundedRectangle(cornerRadius: (compact ? Radius.m : Radius.m + 2) + 1.5, style: .continuous)
            .strokeBorder(Theme.accent, lineWidth: compact ? 2 : 2.5)
            .padding(-1.5)
    }

    private var check: some View {
        Image(systemName: "checkmark.circle.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(Theme.onAccent, Theme.accent)
            .font(.system(size: compact ? 15 : 18, weight: .semibold))
            .padding(1.5)
            .background(Theme.card, in: Circle())
            .offset(x: 6, y: -6)
            .transition(pop)
    }

    private var pop: AnyTransition { reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity) }

    /// (A long name goes onto a second line instead of being cut.)
    private var label: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.system(size: compact ? 10.5 : 12, weight: .medium)) }
            Text(name)
        }
        .font(.system(size: compact ? 11.5 : 13, weight: chosen ? .semibold : .medium))
        .foregroundStyle(chosen ? Theme.ink : Color.primary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - The pictures

/// A drawing made at one size, shown as big as there's room for.
private struct Miniature<Drawing: View>: View {
    let size: CGSize
    @ViewBuilder let drawing: () -> Drawing

    var body: some View {
        GeometryReader { geo in
            // (Never nothing: while a window opens there's no room yet, and a drawing with no size at all has no places.)
            let fit = max(0.1, min(geo.size.width / size.width, geo.size.height / size.height))
            drawing()
                .frame(width: size.width, height: size.height)
                .scaleEffect(fit)
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Each system, made of the real thing: tickets on a rail beside the spike, two notes with one catching fire, or tickets
/// with a note.
private struct SystemPicture: View {
    let system: TasksView
    let notes: NotesStyle
    let listPaper: UInt32

    var body: some View {
        Miniature(size: CGSize(width: 250, height: 140)) {
            switch system {
            case .rail:
                rail { MiniDone().position(x: 213, y: 89) }
            case .notes:
                ZStack {
                    if notes == .list {
                        MiniList(width: 104, rows: 3, color: listPaper).position(x: 125, y: 73)
                    } else {
                        MiniNote(side: 94, color: PostIt.canary, seed: 3, turn: -4).position(x: 73, y: 74)
                        MiniNote(side: 94, color: PostIt.pink, seed: 60, turn: 3.5, burning: true).position(x: 177, y: 73)
                    }
                }
            case .both:
                rail {
                    if notes == .list {
                        MiniList(width: 74, rows: 2, color: listPaper).position(x: 207, y: 90)
                    } else {
                        MiniNote(side: 74, color: PostIt.canary, seed: 40, turn: 4).position(x: 205, y: 92)
                    }
                }
            }
        }
    }

    /// Two tickets on the rail, and what goes with them.
    private func rail<Beside: View>(@ViewBuilder beside: () -> Beside) -> some View {
        ZStack {
            RailBar(inset: 4).frame(width: 250, height: 24).position(x: 125, y: 21)
            HungTicket(x: 59, rail: 21, size: CGSize(width: 70, height: 92), station: 0xFAF8F3, seed: 11)
            HungTicket(x: 141, rail: 21, size: CGSize(width: 70, height: 76), station: 0xDDE7F4, seed: 29, lines: 1)
            beside()
        }
    }
}

/// Each style of notes: some of them side by side, or one list.
private struct NotesPicture: View {
    let style: NotesStyle
    let listPaper: UInt32

    var body: some View {
        Miniature(size: CGSize(width: 250, height: 112)) {
            ZStack {
                if style == .list {
                    MiniList(width: 96, rows: 3, color: listPaper).position(x: 125, y: 57)
                } else {
                    MiniNote(side: 72, color: PostIt.canary, seed: 3, turn: -4).position(x: 46, y: 60)
                    MiniNote(side: 72, color: PostIt.blue, seed: 22, turn: 2.5).position(x: 126, y: 57)
                    MiniNote(side: 72, color: PostIt.pink, seed: 60, turn: -1.5).position(x: 205, y: 60)
                }
            }
        }
    }
}

/// A real piece of a rail, with a ticket on it. (In a room the ticket hangs more to the left, so you can see what stands on
/// the counter.)
private struct RailPicture: View {
    @Environment(\.railLook) private var look

    var body: some View {
        if let room = look.room {
            let y: CGFloat = room.treats ? 42 : 26
            Miniature(size: CGSize(width: 160, height: 112)) {
                ZStack {
                    RailBar(inset: 5).frame(width: 160, height: 24).position(x: 80, y: y)
                    HungTicket(x: 54, rail: y, size: CGSize(width: 84, height: 66), station: 0xFAF8F3, seed: 17, lines: 1, treat: "exam")
                }
            }
        } else {
            Miniature(size: CGSize(width: 210, height: 112)) {
                ZStack {
                    RailBar(inset: 5).frame(width: 210, height: 24).position(x: 105, y: 26)
                    HungTicket(x: 105, rail: 26, size: CGSize(width: 92, height: 74), station: 0xFAF8F3, seed: 17, lines: 1)
                }
            }
        }
    }
}

/// A ticket on its clip, `x` along the rail. (Its clip sits in the rail's groove, just below the rail's middle.)
private struct HungTicket: View {
    let x: CGFloat
    let rail: CGFloat
    let size: CGSize
    let station: UInt32
    let seed: Int
    var lines = 2
    /// What stands over it, where there's room for it.
    var treat: String?

    var body: some View {
        ZStack {
            MiniTicket(size: size, station: station, seed: seed, lines: lines).position(x: x, y: rail + 4 + size.height / 2)
            TicketClip(station: treat, width: size.width).position(x: x, y: rail + 4)
        }
    }
}

/// A ticket with its printing boiled down to lines: its station, when it's due, the task, and the box to tick.
private struct MiniTicket: View {
    let size: CGSize
    /// The station's color, for the highlighter.
    let station: UInt32
    let seed: Int
    let lines: Int
    @Environment(\.railLook) private var look

    var body: some View {
        let style = look.ticket
        VStack(alignment: .leading, spacing: 5.5) {
            HStack(spacing: 0) {
                mark(size.width * 0.34, 3.4, style.print.opacity(0.8))
                    .padding(3)
                    .background(HighlighterShape().fill(style.room == nil ? Color(hex: StationColor.marker(station)) : Color.clear))
                Spacer(minLength: 0)
                mark(size.width * 0.18, 3.4, style.pen.opacity(0.75))
            }
            TicketRule()
            ForEach(0..<lines, id: \.self) { i in
                mark((size.width - 16) * (i == 0 ? 0.92 : 0.58), 5, style.print.opacity(i == 0 ? 0.82 : 0.3))
            }
            Spacer(minLength: 0)
            box
        }
        .padding(EdgeInsets(top: 11, leading: 8, bottom: 11, trailing: 8))
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(TicketPaper(seed: seed))
    }

    private func mark(_ width: CGFloat, _ height: CGFloat, _ color: Color) -> some View {
        Capsule().fill(color).frame(width: width, height: height)
    }

    private var box: some View {
        ZStack {
            HandBox().stroke(look.ticket.print.opacity(0.6), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
            HandTick().stroke(look.ticket.print.opacity(0.28), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 12, height: 12)
    }
}

/// Where done tickets go: the spike, or the room's jar, box or card.
private struct MiniDone: View {
    @Environment(\.railLook) private var look
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let room = look.room, room.done != .spike {
            ZStack {
                if let p = RoomArt.picture(room.done == .card ? "done0" : "done4", look) { Image(decorative: p, scale: 2).fixedSize() }
                if room.done == .card {
                    StampCard(room: room, count: 4).position(StampCard.middle)
                }
            }
            .frame(width: RoomDone.size.width, height: RoomDone.size.height)
            .roomLight(room, scheme)
            .scaleEffect(0.5)
            .frame(width: 72, height: 98)
        } else {
            MiniSpike()
        }
    }
}

/// The spike with two done tickets on it.
private struct MiniSpike: View {
    @Environment(\.railLook) private var look
    /// Where the rod stands.
    private static let x: CGFloat = 36

    var body: some View {
        ZStack {
            SpikeStand(look: look)
                .scaleEffect(0.62)
                .position(x: Self.x, y: 84)
            rod(to: 82)
            slip(seed: 5, station: 0xF6DDE0, turn: -6).position(x: Self.x, y: 64)
            slip(seed: 9, station: 0xDDEEDF, turn: 5).position(x: Self.x, y: 56)
            // In front of them down to its hole in the top one, so they look pierced.
            rod(to: 48)
        }
        .frame(width: 72, height: 98)
    }

    /// The rod, from its point down to `y`.
    private func rod(to y: CGFloat) -> some View {
        ChefSpikeRod().frame(height: y - 4).position(x: Self.x, y: 4 + (y - 4) / 2)
    }

    private func slip(seed: Int, station: UInt32, turn: Double) -> some View {
        let paper = ReceiptShape(seed: seed, tooth: 3)
        return paper.fill(Color(hex: look.room?.paper.0 ?? 0xFFFFFF))
            .overlay(paper.fill(RollCurl.shade))
            .overlay(alignment: .topLeading) {
                Capsule().fill(look.ticket.print.opacity(0.75)).frame(width: 20, height: 3)
                    .padding(2.5)
                    .background(HighlighterShape().fill(Color(hex: StationColor.marker(station))))
                    .padding(EdgeInsets(top: 13, leading: 6, bottom: 0, trailing: 0))
            }
            .frame(width: 54, height: 30)
            .shadow(color: Color.black.opacity(0.22), radius: 1.6, y: 1.2)
            .rotationEffect(.degrees(turn))
    }
}

/// A sticky note with a couple of lines written on it, held up by its tape.
private struct MiniNote: View {
    let side: CGFloat
    let color: UInt32
    let seed: Int
    let turn: Double
    /// Done: a corner has caught fire.
    var burning = false

    var body: some View {
        paper
            .overlay(alignment: .top) { NoteTape(seed: seed, scale: side / 150) }
            .rotationEffect(.degrees(turn))
    }

    @ViewBuilder private var paper: some View {
        if burning { sheet.modifier(CornerFire(side: side)) } else { sheet }
    }

    private var sheet: some View {
        PostItPaper(color: color)
            .overlay(alignment: .topLeading) { words }
            .frame(width: side, height: side)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: side * 0.07) {
            Capsule().fill(Ink.pen.opacity(0.72)).frame(width: side * 0.6, height: side * 0.058)
            Capsule().fill(Ink.pen.opacity(0.34)).frame(width: side * 0.42, height: side * 0.058)
        }
        .padding(.leading, side * 0.14)
        .padding(.top, side * 0.3)
    }
}

/// A lined note with a few tasks on it, each with its box to tick.
private struct MiniList: View {
    let width: CGFloat
    let rows: Int
    let color: UInt32

    var body: some View {
        let line = width * 0.235
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { i in
                HStack(spacing: width * 0.07) {
                    ZStack {
                        HandBox().stroke(Ink.pen.opacity(0.7), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
                        if i == 0 { HandTick().stroke(Ink.red, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)) }
                    }
                    .frame(width: width * 0.12, height: width * 0.12)
                    Capsule().fill(Ink.pen.opacity(i == 0 ? 0.34 : 0.72)).frame(width: width * (i == 1 ? 0.42 : 0.55), height: width * 0.05)
                    Spacer(minLength: 0)
                }
                .frame(height: line)
                .overlay(alignment: .bottom) { Ink.pen.opacity(0.16).frame(height: 1) }
            }
        }
        .padding(EdgeInsets(top: width * 0.18, leading: width * 0.1, bottom: width * 0.1, trailing: width * 0.1))
        .frame(width: width)
        .background(PostItPaper(color: color))
        .overlay(alignment: .top) { NoteTape(seed: DeskListView.seed, scale: width / 190) }
        .rotationEffect(.degrees(-1.5))
    }
}

// MARK: - A corner on fire

/// A note just as it catches, held still: the corner is gone up to a ragged, glowing edge, with flames along it.
private struct CornerFire: ViewModifier {
    let side: CGFloat
    /// Where along the edge each flame stands, how tall it is, and how much it leans.
    private static let flames: [(at: Int, tall: CGFloat, lean: CGFloat)] = [(4, 20, -0.07), (10, 30, 0.05), (16, 24, 0.12), (20, 15, 0.04)]

    func body(content: Content) -> some View {
        content
            .overlay {
                // The paper browns, chars and glows, the way it does when a whole note burns.
                ZStack {
                    BurntEdge().stroke(Color(hex: 0x8A5A2B).opacity(0.5), lineWidth: 20).blur(radius: 8)
                    BurntEdge().stroke(Color(hex: 0x1B120C), lineWidth: 8).blur(radius: 0.7)
                    BurntEdge().stroke(Color(hex: 0xFF8A24), lineWidth: 3.2)
                    BurntEdge().stroke(Color(hex: 0xFFE7A3), lineWidth: 1.2)
                }
                .compositingGroup()
                .blendMode(.sourceAtop)
            }
            .compositingGroup()
            .mask(BurntEdge(sheet: true))
            .overlay { fire }
    }

    private var fire: some View {
        let edge = BurntEdge.points(CGRect(x: 0, y: 0, width: side, height: side))
        return ZStack {
            ForEach(0..<Self.flames.count, id: \.self) { i in
                let f = Self.flames[i]
                FlameSprite(width: f.tall * 0.54, height: f.tall, lean: f.lean)
                    .position(x: edge[f.at].x + 1, y: edge[f.at].y + 3 - f.tall / 2)
            }
        }
    }
}

/// How far a fire has come from a note's bottom right corner: the ragged line itself, or (`sheet`) all it hasn't reached.
private struct BurntEdge: Shape {
    var sheet = false
    private static let steps = 22

    /// Points along it, from the bottom side to the right side.
    static func points(_ r: CGRect) -> [CGPoint] {
        (0...steps).map { i -> CGPoint in
            let t = CGFloat(i) / CGFloat(steps)
            let a = Double.pi * (1 + Double(t) * 0.5)
            let far: CGFloat = 30 + 4.2 * BurnNoise.edge(t, 0.6, seed: 5)
            return CGPoint(x: r.maxX + far * CGFloat(cos(a)), y: r.maxY + far * CGFloat(sin(a)))
        }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        let edge = Self.points(r)
        guard sheet, let first = edge.first, let last = edge.last else {
            p.addLines(edge)
            return p
        }
        // (Well past the note's sides, so its shadow stays.)
        let out: CGFloat = 40
        p.move(to: CGPoint(x: r.minX - out, y: r.minY - out))
        p.addLine(to: CGPoint(x: r.maxX + out, y: r.minY - out))
        p.addLine(to: CGPoint(x: r.maxX + out, y: last.y))
        for q in edge.reversed() { p.addLine(to: q) }
        p.addLine(to: CGPoint(x: first.x, y: r.maxY + out))
        p.addLine(to: CGPoint(x: r.minX - out, y: r.maxY + out))
        p.closeSubpath()
        return p
    }
}

// MARK: - Asked once

/// The one question about looks: after the setup of an earlier version, or after an update, if you were never asked.
enum LookQuestion {
    /// For screenshots: sample data is only asked with one of these.
    private static let shots = ["--demo-look-picker"]

    /// Whether to ask it now. Once you've answered (this one, or either of the two there used to be), it never comes back.
    static func due(_ config: Config, demo: Bool) -> Bool {
        guard !config.lookAsked else { return false }
        return !demo || shots.contains { CommandLine.arguments.contains($0) }
    }

    /// The look that's picked when you press the check mark is yours, on the Tasks page and on the desktop.
    static func answer(_ config: inout Config) {
        let picked = config.paper
        config.paper = picked
        config.lookAsked = true
    }
}

/// The question itself: the picker, and a check mark when you like what you see.
struct DeskChooserSheet: View {
    let done: () -> Void
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            HStack(spacing: Space.l) {
                Text("How would you like your tasks?")
                    .font(.title2.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                SheetButtons(save: "Done", onSave: finish)
            }
            LookPicker()
        }
        .padding(Space.xl)
        .frame(width: 680)
        .id(store.config.colorsID)
        .onExitCommand(perform: finish)
    }

    private func finish() {
        LookQuestion.answer(&store.config)
        Sounds.play(.serve)
        done()
    }
}
