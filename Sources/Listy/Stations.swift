import SwiftUI
import AppKit

// MARK: - Stations you set up yourself

/// A station on the rail. Tickets go to the first station, top to bottom, that catches them.
/// Edit the list in Settings → Stations.
struct StationDef: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    /// The ticket paper color, as 0xRRGGBB. The chip uses the same color.
    var color: UInt32
    /// Words that send a task here when they appear in its title or type, like "lab" or "midterm".
    var keywords: [String] = []
    /// The last station catches everything the others don't. There is always exactly one.
    var catchAll: Bool = false

    var paper: Color { Color(hex: color) }
    /// A deeper shade of the paper, for the chip dot, the selected chip and the band across the ticket.
    var ink: Color { Color(hex: StationColor.ink(color)) }

    /// The highlighter behind its name on a ticket.
    var marker: Color { Color(hex: StationColor.marker(color)) }
    /// Dark text on light paper, white text on dark paper.
    var text: Color { StationColor.isDark(color) ? .white : Color(red: 0.15, green: 0.14, blue: 0.12) }

    func catches(_ g: DeadlineGroup) -> Bool {
        if catchAll { return true }
        let kind = g.kind.lowercased()
        if kind == name.lowercased() { return true }
        let title = g.title.lowercased()
        return keywords.contains { Stations.says($0, in: title) || Stations.says($0, in: kind) }
    }

    static let defaults: [StationDef] = [
        StationDef(id: "exam", name: "Exam", color: 0xF6DDE0, keywords: ["exam", "midterm", "finals"]),
        StationDef(id: "quiz", name: "Quiz", color: 0xDDE7F4, keywords: ["quiz"]),
        StationDef(id: "assignment", name: "Assignment", color: 0xFAF8F3, keywords: ["assignment"]),
        StationDef(id: "discussion", name: "Discussion", color: 0xDDEEDF, keywords: ["discussion", "forum"]),
        StationDef(id: "deadline", name: "Deadline", color: 0xF8EDCF, keywords: ["deadline"]),
        StationDef(id: "other", name: "Other", color: 0xE9E5F2, catchAll: true)
    ]

    /// Paper colors offered in Settings. Any other color can be picked with the color well.
    static let swatches: [UInt32] = [
        0xFAF8F3, 0xF6DDE0, 0xF7E1CF, 0xF8EDCF, 0xDDEEDF, 0xD7ECE7,
        0xDDE7F4, 0xE9E5F2, 0xF1E0EC, 0xE8E4DC, 0xD5D9DE, 0x3A4750
    ]
}

enum Stations {
    /// The list from Settings, tidied: names filled in and exactly one catch-all, kept last.
    static func list(_ c: Config) -> [StationDef] {
        var s = c.stations.filter { !$0.catchAll }
        for i in s.indices where s[i].name.trimmingCharacters(in: .whitespaces).isEmpty { s[i].name = "Untitled" }
        let other = c.stations.first { $0.catchAll } ?? StationDef.defaults.last!
        return s + [other]
    }

    /// The one you picked for it, if it's still there. Otherwise the first that catches it.
    static func station(for g: DeadlineGroup, in list: [StationDef]) -> StationDef { found(g, in: list).station }

    private static func find(_ g: DeadlineGroup, in list: [StationDef]) -> StationDef {
        picked(g, in: list) ?? list.first { $0.catches(g) } ?? list.last ?? StationDef.defaults.last!
    }

    // MARK: Found before

    /// What decides where a task goes.
    private struct Asked: Hashable {
        let picked: String?
        let kind: String
        let title: String
    }

    private typealias Found = (station: StationDef, exam: Bool)

    /// Every page asks for the same tasks' stations over and over, and each time all the stations' words would be looked for in
    /// the title. So what was found is kept, until you change your stations.
    private final class Memory: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [StationDef] = []
        private var known: [Asked: Found] = [:]

        func found(_ asked: Asked, in list: [StationDef], find: () -> Found) -> Found {
            lock.lock()
            defer { lock.unlock() }
            if list != self.list || known.count > 4000 {
                self.list = list
                known = [:]
            }
            if let f = known[asked] { return f }
            let f = find()
            known[asked] = f
            return f
        }
    }

    private static let memory = Memory()

    private static func found(_ g: DeadlineGroup, in list: [StationDef]) -> Found {
        memory.found(Asked(picked: g.first { $0.station }, kind: g.kind, title: g.title), in: list) {
            let station = find(g, in: list)
            return (station, looksLikeExam(g, in: list, station: station))
        }
    }

    /// Whether a station's word is in a title. (In small letters already.)
    static func says(_ keyword: String, in title: String) -> Bool {
        let k = keyword.trimmingCharacters(in: .whitespaces).lowercased()
        return k == "exam" ? saysExam(title) : !k.isEmpty && heard(title, for: k).contains(k)
    }

    private static let tests = ["exam", "quiz", "midterm", "finals", "final test"]
    private static let talk: Set = ["email", "e-mail", "mail", "message", "text", "ask", "tell", "call", "talk", "chat", "reply"]

    /// The part of a title to look for a station's word in. Writing to someone about a quiz or an exam isn't one, so there it's
    /// what comes before "about". (In small letters already.)
    static func heard(_ title: String, for word: String) -> String {
        guard tests.contains(word), let about = title.range(of: " about "),
              let first = title.split(separator: " ").first, talk.contains(String(first)) else { return title }
        return String(title[..<about.lowerBound]) + " "
    }

    /// Whether it says "exam", "exams" or "examination", and not only "example" or "examine".
    static func saysExam(_ title: String) -> Bool {
        let t = heard(title.lowercased(), for: "exam")
        var from = t.startIndex
        while let r = t.range(of: "exam", range: from..<t.endIndex) {
            from = r.upperBound
            if r.lowerBound > t.startIndex, t[t.index(before: r.lowerBound)].isLetter { continue }
            if ["", "s", "ination", "inations"].contains(String(t[r.upperBound...].prefix { $0.isLetter })) { return true }
        }
        return false
    }

    private static let daysOff: Set = ["break", "breaks", "holiday", "holidays", "vacation", "election", "elections"]

    /// Whether an event in your calendar is an exam, so it gets a ticket: "Accounting midterm" and "Finals" too, but not
    /// "Midterm break", and not the semifinals.
    static func isExam(event title: String) -> Bool {
        if saysExam(title) { return true }
        let t = title.lowercased()
        func words(_ s: String) -> [Substring] { s.split { !$0.isLetter } }
        guard daysOff.isDisjoint(with: words(t).map(String.init)) else { return false }
        return ["midterm", "finals", "final test"].contains { test in
            let all = words(heard(t, for: test)).joined(separator: " ")
            return " \(all) ".contains(" \(test) ") || test == "midterm" && (" \(all) ".contains(" midterms ") || " \(all) ".contains(" mid term "))
        }
    }

    private static func picked(_ g: DeadlineGroup, in list: [StationDef]) -> StationDef? {
        guard let id = g.first({ $0.station }) else { return nil }
        return list.first { $0.id == id }
    }

    /// Exams get the review heads-up: a task of type Exam, one in a station named like "Exam",
    /// or one with exam, midterm or finals in its title.
    static func isExam(_ g: DeadlineGroup, in list: [StationDef]) -> Bool { found(g, in: list).exam }

    private static func looksLikeExam(_ g: DeadlineGroup, in list: [StationDef], station: StationDef) -> Bool {
        if g.kind == "Exam" { return true }
        // ("Print exam permit", which you've put with the deadlines, is no exam.)
        if let picked = picked(g, in: list) { return picked.name.lowercased().contains("exam") }
        if station.name.lowercased().contains("exam") { return true }
        let t = g.title.lowercased()
        return saysExam(t) || ["midterm", "finals", "final test"].contains { says($0, in: t) }
    }
}

/// Small color helpers so any paper color gets a matching deeper shade and readable text.
enum StationColor {
    static func rgb(_ hex: UInt32) -> (Double, Double, Double) {
        (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }

    static func hex(_ r: Double, _ g: Double, _ b: Double) -> UInt32 {
        func c(_ v: Double) -> UInt32 { UInt32(max(0, min(255, (v * 255).rounded()))) }
        return (c(r) << 16) | (c(g) << 8) | c(b)
    }

    static func isDark(_ hex: UInt32) -> Bool {
        let (r, g, b) = rgb(hex)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b < 0.5
    }

    /// Hue in degrees, saturation and lightness from 0 to 1.
    static func hsl(_ hex: UInt32) -> (h: Double, s: Double, l: Double) {
        let (r, g, b) = rgb(hex)
        let mx = max(r, g, b), mn = min(r, g, b), l = (mx + mn) / 2, d = mx - mn
        var h = 0.0, s = 0.0
        if d > 0 {
            s = d / (1 - abs(2 * l - 1))
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h *= 60
            if h < 0 { h += 360 }
        }
        return (h, min(s, 1), l)
    }

    /// Same hue, stronger and darker: hsl(h, max(s, 55%), 38%). Near-greys get a warm grey.
    static func ink(_ hex: UInt32) -> UInt32 {
        if isDark(hex) { return hex }
        let (h, s, _) = hsl(hex)
        let (hh, ss) = s < 0.08 ? (40.0, 0.12) : (h, max(s, 0.55))
        return fromHSL(hh, ss, 0.38)
    }

    /// The same hue as a highlighter pen: light, bright and clear. Greys get the usual yellow one.
    static func marker(_ hex: UInt32) -> UInt32 {
        let (h, s, _) = hsl(hex)
        return s < 0.08 ? fromHSL(50, 1, 0.8) : fromHSL(h, 0.95, 0.85)
    }

    static func fromHSL(_ h: Double, _ s: Double, _ l: Double) -> UInt32 {
        let c = (1 - abs(2 * l - 1)) * s
        let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = l - c / 2
        var r = 0.0, g = 0.0, b = 0.0
        switch h {
        case ..<60: r = c; g = x
        case ..<120: r = x; g = c
        case ..<180: g = c; b = x
        case ..<240: g = x; b = c
        case ..<300: r = x; b = c
        default: r = c; b = x
        }
        return hex(r + m, g + m, b + m)
    }

    /// What to call a color: the ones Listy offers by their own names, any other by its hue.
    static func name(_ hex: UInt32) -> String {
        if let known = names[hex] { return known }
        let (r, g, b) = rgb(hex)
        let (h, _, l) = hsl(hex)
        if max(r, g, b) - min(r, g, b) < 0.06 { return l > 0.93 ? "White" : (l > 0.25 ? "Grey" : "Black") }
        let plain: String
        switch h {
        case ..<15: plain = l > 0.75 ? "Pink" : "Red"
        case ..<42: plain = "Orange"
        case ..<68: plain = "Yellow"
        case ..<166: plain = "Green"
        case ..<196: plain = "Teal"
        case ..<250: plain = "Blue"
        case ..<292: plain = "Purple"
        case ..<346: plain = "Pink"
        default: plain = l > 0.75 ? "Pink" : "Red"
        }
        return l < 0.3 ? "Dark " + plain.lowercased() : plain
    }

    private static let names: [UInt32: String] = [
        // Notes.
        PostIt.canary: "Yellow", PostIt.pink: "Pink", PostIt.blue: "Blue", PostIt.green: "Green", PostIt.orange: "Orange", PostIt.lilac: "Lilac",
        // Tickets.
        0xF6DDE0: "Pink", 0xF7E1CF: "Peach", 0xF8EDCF: "Cream", 0xDDEEDF: "Green", 0xD7ECE7: "Mint", 0xDDE7F4: "Blue", 0xE9E5F2: "Lilac",
        0xF1E0EC: "Rose", 0xE8E4DC: "Sand", 0xD5D9DE: "Silver", 0x3A4750: "Slate",
        0xFAF8F3: "White", 0xFFFFFF: "White"
    ]
}

// MARK: - Settings → Stations

struct StationSettings: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @State private var confirmReset = false
    @State private var undo: UndoOffer?
    /// The last click on an arrow.
    @State private var stepped: StationStep?

    var body: some View {
        let list = Stations.list(store.config)
        Form {
            Section {
                ForEach(list) { st in
                    StationRow(station: binding(for: st.id), isFirst: st.id == list.first?.id, isLastMovable: st.id == list.dropLast().last?.id,
                               move: { step(st.id, by: $0) }, delete: { delete(st.id) })
                }
            } footer: {
                HStack(spacing: Space.s) {
                    HelpText("A ticket goes to the first station its words match.")
                    Spacer()
                    IconButton(symbol: "arrow.counterclockwise", name: "Restore the default stations", size: 28) { confirmReset = true }
                    IconButton(symbol: "plus", name: "Add a station", prominent: true, size: 28, action: add)
                }
            }
        }
        .formStyle(.grouped)
        .undoSlip($undo)
        .confirmationDialog("Restore the default stations?", isPresented: $confirmReset) {
            Button("Restore defaults", role: .destructive) { store.config.stations = StationDef.defaults }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your own stations and colors will be replaced with Exam, Quiz, Assignment, Discussion, Deadline and Other.")
        }
    }

    private func add() {
        var s = store.config.stations
        let used = Set(s.map(\.color))
        let color = StationDef.swatches.first { !used.contains($0) } ?? StationDef.swatches[0]
        let idx = s.firstIndex { $0.catchAll } ?? s.count
        s.insert(StationDef(name: "New station", color: color), at: idx)
        store.config.stations = s
    }

    func binding(for id: String) -> Binding<StationDef> {
        Binding(
            get: { current(id) },
            set: { new in
                var s = store.config.stations
                if let i = s.firstIndex(where: { $0.id == id }) {
                    let old = s[i].name
                    s[i] = new
                    store.config.stations = s
                    if old != new.name { engine.renameStation(id: id, to: new.name) }
                } else {
                    s.append(new)
                    store.config.stations = s
                }
            }
        )
    }

    func current(_ id: String) -> StationDef {
        if let s = store.config.stations.first(where: { $0.id == id }) { return s }
        if let s = Stations.list(store.config).first(where: { $0.id == id }) { return s }
        return StationDef.defaults[StationDef.defaults.count - 1]
    }

    /// An arrow was pressed. (With the keyboard or VoiceOver you stay on the same station. Only the mouse stays where it was.)
    private func step(_ id: String, by offset: Int) {
        guard NSApp.currentEvent?.type == .leftMouseUp else { return move(id, by: offset) }
        let now = Date(), place = NSEvent.mouseLocation
        let mine = StationStep.station(id, by: offset, at: now, place: place, after: stepped)
        stepped = StationStep(id: mine, by: offset, at: now, place: place)
        move(mine, by: offset)
    }

    func move(_ id: String, by offset: Int) {
        var s = store.config.stations.filter { !$0.catchAll }
        guard let i = s.firstIndex(where: { $0.id == id }) else { return }
        let j = i + offset
        guard s.indices.contains(j) else { return }
        s.swapAt(i, j)
        store.config.stations = s + store.config.stations.filter { $0.catchAll }
    }

    /// Gone, with a few seconds to take it back.
    func delete(_ id: String) {
        // (Not with the second half of a double click: by then the next station has moved up under the pointer.)
        guard !TaskListSheet.isSecondClickNow else { return }
        guard let i = store.config.stations.firstIndex(where: { $0.id == id && !$0.catchAll }) else { return }
        let gone = store.config.stations.remove(at: i)
        undo = UndoOffer(text: gone.name, symbol: "trash", label: "Deleted", undo: {
            store.config.stations.insert(gone, at: min(i, store.config.stations.count))
        })
    }
}

/// A click on a station's arrow: what it moved, which way, when and where.
struct StationStep {
    let id: String
    let by: Int
    let at: Date
    let place: CGPoint

    /// The station a click on an arrow is for: the one the arrow belongs to. But go on clicking at the same place and it's still the one
    /// you're moving, although that has gone a row further and the next one has come up under the pointer.
    static func station(_ id: String, by: Int, at: Date, place: CGPoint, after last: StationStep?) -> String {
        guard let last, last.by == by, at.timeIntervalSince(last.at) < 1,
              hypot(place.x - last.place.x, place.y - last.place.y) < 5 else { return id }
        return last.id
    }
}

struct StationRow: View {
    @Binding var station: StationDef
    let isFirst: Bool
    let isLastMovable: Bool
    let move: (Int) -> Void
    let delete: () -> Void
    @State private var picking = false
    /// Its words, the way you typed them.
    @State private var typed: String?

    var body: some View {
        HStack(alignment: .center, spacing: Space.m) {
            swatch
            VStack(alignment: .leading, spacing: Space.xs) {
                TextField("Name", text: $station.name, prompt: Text("Name"))
                    .font(.body.weight(.semibold))
                if station.catchAll {
                    Text("Everything else").font(.callout).foregroundStyle(Theme.quiet)
                } else {
                    TextField("Words", text: words, prompt: Text("Words that send tasks here"))
                        .font(.callout)
                        .foregroundStyle(Theme.quiet)
                }
            }
            .labelsHidden()
            .textFieldStyle(.plain)
            .multilineTextAlignment(.leading)

            if !station.catchAll {
                HStack(spacing: Space.xs) {
                    IconButton(symbol: "chevron.up", name: "Move up", size: 26) { move(-1) }
                        .disabled(isFirst)
                    IconButton(symbol: "chevron.down", name: "Move down", size: 26) { move(1) }
                        .disabled(isLastMovable)
                    IconButton(symbol: "trash", name: "Delete", tint: Theme.late, size: 26, action: delete)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(station.name)
            }
        }
        .padding(.vertical, Space.xs)
    }

    /// Its paper, with the band across the top. Click it for another color.
    private var swatch: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.s, style: .continuous)
        return Button { picking.toggle() } label: {
            shape
                .fill(station.paper)
                .overlay(alignment: .top) { Rectangle().fill(station.ink).frame(height: 4) }
                .overlay(shape.strokeBorder(Color.primary.opacity(0.2)))
                .clipShape(shape)
                .frame(width: 34, height: 40)
        }
        .buttonStyle(RowStyle(radius: Radius.s, wash: false))
        .instantName("Color: " + StationColor.name(station.color))
        .popover(isPresented: $picking, arrowEdge: .bottom) { ColorChooser(color: $station.color, name: station.name.isEmpty ? "Station" : station.name) }
    }

    private var words: Binding<String> {
        Binding(get: { Self.shown(station.keywords, typed: typed) },
                set: { typed = $0; station.keywords = Self.list($0) })
    }

    static func list(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The way you typed it, as long as it says the same: the comma you've just typed doesn't go away again.
    static func shown(_ keywords: [String], typed: String?) -> String {
        if let typed, list(typed) == keywords { return typed }
        return keywords.joined(separator: ", ")
    }
}

/// Swatches, plus hue and shade sliders and a hex field for any other color, and a small ticket that shows it.
struct ColorChooser: View {
    @Binding var color: UInt32
    var name: String = "Station"
    /// Kept while the popover is open so the hue doesn't jump when the color passes through grey.
    @State private var hue: Double = 0
    @State private var sat: Double = 0.6
    @State private var shade: Double = 0.9
    @State private var hexText = ""
    @State private var hexBad = false
    @State private var showCustom = false

    var body: some View {
        HStack(alignment: .top, spacing: Space.l + Space.xs) {
            VStack(alignment: .leading, spacing: Space.m) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 10), count: 7), spacing: 10) {
                    ForEach(StationDef.swatches, id: \.self) { hex in swatch(hex) }
                    customButton
                }
                if showCustom {
                    Divider()
                    anyOther
                }
            }
            .frame(width: 290)
            preview.frame(width: 140)
        }
        .padding(Space.l)
        .onAppear {
            load(color)
            showCustom = !StationDef.swatches.contains(color)
        }
    }

    private func swatch(_ hex: UInt32) -> some View {
        let on: Bool = color == hex
        return Button { set(hex) } label: {
            Circle()
                .fill(Color(hex: hex))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.18)))
                .overlay {
                    if on {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(StationColor.isDark(hex) ? Color.white : Color(hex: 0x26241F))
                    }
                }
                .padding(3)
                .overlay(Circle().strokeBorder(on ? Theme.ink : Color.clear, lineWidth: 2))
                .frame(width: 30, height: 30)
        }
        .buttonStyle(RowStyle(radius: 15, wash: false))
        .instantName(StationColor.name(hex))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Any other color: its hue, how deep it is, and its code.
    private var anyOther: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: Space.m) {
            GridRow {
                Text("Hue").font(.caption)
                GradientSlider(value: hueBinding, colors: hueColors, knob: Color(hex: color))
                    .accessibilityLabel("Hue")
            }
            GridRow {
                Text("Shade").font(.caption)
                GradientSlider(value: shadeBinding, colors: shadeColors, knob: Color(hex: color))
                    .accessibilityLabel("Shade, from deep to pale")
            }
            GridRow {
                Text("Hex").font(.caption)
                hexField
            }
        }
    }

    private var hexField: some View {
        HStack(spacing: Space.s) {
            HStack(spacing: 3) {
                Text("#").foregroundStyle(Theme.quiet)
                TextField("RRGGBB", text: $hexText)
                    .textFieldStyle(.plain)
                    .frame(width: 64)
                    .onSubmit(commitHex)
                    .onChange(of: hexText) { _, _ in commitHex() }
            }
            .font(.system(.callout, design: .monospaced))
            .padding(.horizontal, Space.s)
            .frame(height: 26)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).strokeBorder(hexBad ? Theme.late : Color.primary.opacity(0.2)))
            if hexBad { Text("6 digits, 0–9 and A–F").font(.caption2).foregroundStyle(Theme.late) }
        }
    }

    /// A ticket in this color.
    private var preview: some View {
        let st = StationDef(name: name, color: color)
        return VStack(alignment: .leading, spacing: Space.xs) {
            Text(name.uppercased()).font(.system(size: 9.5, weight: .semibold)).tracking(0.7).opacity(0.7).lineLimit(1)
            Text("Sample task").font(.system(size: 12, weight: .semibold))
            Text("Tue Dec 15").font(.system(size: 10)).opacity(0.7)
        }
        .padding(EdgeInsets(top: 12, leading: 10, bottom: 16, trailing: 10))
        .frame(width: 140, alignment: .leading)
        .foregroundStyle(st.text)
        .background(st.paper, in: TicketShape(tooth: 4))
        .overlay(alignment: .top) { Rectangle().fill(st.ink).frame(height: 3) }
        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
        .accessibilityHidden(true)
    }

    /// One extra circle after the swatches. It opens the hue, shade and hex controls,
    /// and wears your custom color once you've picked one.
    var customButton: some View {
        let isCustom = !StationDef.swatches.contains(color)
        return Button { showCustom.toggle() } label: {
            ZStack {
                if isCustom {
                    Circle().fill(Color(hex: color))
                } else {
                    Circle().fill(AngularGradient(colors: Self.rainbow.map { Color(hex: $0) }, center: .center))
                }
                Circle().strokeBorder(Color.primary.opacity(0.18))
                Circle().fill(Color.white).frame(width: 16, height: 16).shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                Image(systemName: "plus").font(.system(size: 9, weight: .heavy)).foregroundStyle(Color(hex: 0x10231A))
            }
            .padding(3)
            .overlay(Circle().strokeBorder(isCustom ? Theme.ink : Color.clear, lineWidth: 2))
            .frame(width: 30, height: 30)
        }
        .buttonStyle(RowStyle(radius: 15, wash: false))
        .instantName("Any color")
        .accessibilityAddTraits(isCustom ? .isSelected : [])
    }

    var hueBinding: Binding<Double> {
        Binding(get: { hue / 360 }, set: { v in
            hue = v * 360
            sat = max(sat, 0.45)
            apply()
        })
    }

    var shadeBinding: Binding<Double> {
        Binding(get: { (shade - 0.22) / 0.74 }, set: { v in
            shade = 0.22 + v * 0.74
            apply()
        })
    }

    var hueColors: [Color] {
        let s: Double = max(sat, 0.45)
        let l: Double = min(shade, 0.8)
        return [0.0, 60.0, 120.0, 180.0, 240.0, 300.0, 360.0].map { h in hsl(h, s, l) }
    }

    var shadeColors: [Color] {
        [hsl(hue, sat, 0.22), hsl(hue, sat, 0.55), hsl(hue, sat, 0.96)]
    }

    static let rainbow: [UInt32] = [0xFF8A8A, 0xFFD38A, 0xFFF59A, 0xA8E6A1, 0x9AD4FF, 0xB9A8FF, 0xF5A8E6, 0xFF8A8A]

    func set(_ hex: UInt32) {
        color = hex
        load(hex)
        showCustom = false
    }

    func load(_ hex: UInt32) {
        let v = StationColor.hsl(hex)
        if v.s > 0.02 { hue = v.h }
        sat = v.s
        shade = min(max(v.l, 0.22), 0.96)
        hexText = String(format: "%06X", hex)
        hexBad = false
    }

    func apply() {
        color = StationColor.fromHSL(hue, sat, shade)
        hexText = String(format: "%06X", color)
        hexBad = false
    }

    func commitHex() {
        let cleaned = hexText.uppercased().filter { "0123456789ABCDEF".contains($0) }
        if cleaned.count == 6, let v = UInt32(cleaned, radix: 16) {
            hexBad = false
            if v != color {
                color = v
                let h = StationColor.hsl(v)
                if h.s > 0.02 { hue = h.h }
                sat = h.s
                shade = min(max(h.l, 0.22), 0.96)
            }
        } else {
            hexBad = !hexText.isEmpty
        }
    }

    func hsl(_ h: Double, _ s: Double, _ l: Double) -> Color { Color(hex: StationColor.fromHSL(h.truncatingRemainder(dividingBy: 360), s, l)) }
}

/// A slider drawn on a color gradient, with a round knob showing the current color.
struct GradientSlider: View {
    @Binding var value: Double   // 0...1
    let colors: [Color]
    let knob: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, k: CGFloat = 20
            let x = CGFloat(min(max(value, 0), 1)) * (w - k)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.14)))
                    .frame(height: 14)
                Circle()
                    .fill(knob)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .frame(width: k, height: k)
                    .offset(x: x)
            }
            .frame(height: k)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                value = Double(min(max((g.location.x - k / 2) / (w - k), 0), 1))
            })
        }
        .frame(height: 20)
        .accessibilityElement()
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: value = min(1, value + 0.05)
            case .decrement: value = max(0, value - 0.05)
            @unknown default: break
            }
        }
    }
}
