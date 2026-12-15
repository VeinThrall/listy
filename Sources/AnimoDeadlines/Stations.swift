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
    /// Dark text on light paper, white text on dark paper.
    var text: Color { StationColor.isDark(color) ? .white : Color(red: 0.15, green: 0.14, blue: 0.12) }

    func catches(_ g: DeadlineGroup) -> Bool {
        if catchAll { return true }
        let kind = g.kind.lowercased()
        if kind == name.lowercased() { return true }
        let haystack = (g.title + " " + g.kind).lowercased()
        return keywords.contains { k in
            let k = k.trimmingCharacters(in: .whitespaces).lowercased()
            return !k.isEmpty && haystack.contains(k)
        }
    }

    static let defaults: [StationDef] = [
        StationDef(id: "exam", name: "Exam", color: 0xFFD9DF, keywords: ["exam", "midterm", "finals"]),
        StationDef(id: "quiz", name: "Quiz", color: 0xD6E9FF, keywords: ["quiz"]),
        StationDef(id: "assignment", name: "Assignment", color: 0xFBFAF5, keywords: ["assignment"]),
        StationDef(id: "discussion", name: "Discussion", color: 0xD9F2D2, keywords: ["discussion", "forum"]),
        StationDef(id: "deadline", name: "Deadline", color: 0xFFF0A3, keywords: ["deadline"]),
        StationDef(id: "other", name: "Other", color: 0xE9E2FF, catchAll: true)
    ]

    /// Paper colors offered in Settings. Any other color can be picked with the color well.
    static let swatches: [UInt32] = [
        0xFBFAF5, 0xFFD9DF, 0xFFD8B8, 0xFFF0A3, 0xD9F2D2, 0xC9EFE6,
        0xD6E9FF, 0xE9E2FF, 0xF6D6F0, 0xE6E1D8, 0xC9CED3, 0x3A4750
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

    static func station(for g: DeadlineGroup, in list: [StationDef]) -> StationDef {
        list.first { $0.catches(g) } ?? list.last ?? StationDef.defaults.last!
    }

    /// Exams get the review heads-up: a task of type Exam, one in a station named like "Exam",
    /// or one with exam, midterm or finals in its title.
    static func isExam(_ g: DeadlineGroup, in list: [StationDef]) -> Bool {
        if g.kind == "Exam" { return true }
        if station(for: g, in: list).name.lowercased().contains("exam") { return true }
        let t = g.title.lowercased()
        return ["exam", "midterm", "finals", "final test"].contains { t.contains($0) }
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

    static func from(_ color: Color) -> UInt32? {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        return hex(Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
    }
}

// MARK: - Settings → Stations

struct StationSettings: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @State private var confirmReset = false

    var body: some View {
        let list = Stations.list(store.config)
        Form {
            Section {
                ForEach(list) { st in
                    StationRow(station: binding(for: st.id), isFirst: st.id == list.first?.id, isLastMovable: st.id == list.dropLast().last?.id,
                               move: { move(st.id, by: $0) }, delete: { delete(st.id) })
                }
                Button {
                    var s = store.config.stations
                    let used = Set(s.map(\.color))
                    let color = StationDef.swatches.first { !used.contains($0) } ?? StationDef.swatches[0]
                    let idx = s.firstIndex { $0.catchAll } ?? s.count
                    s.insert(StationDef(name: "New station", color: color), at: idx)
                    store.config.stations = s
                } label: {
                    Label("Add station", systemImage: "plus")
                }
            } header: {
                Text("Stations")
            } footer: {
                HelpText("A ticket goes to the first station, top to bottom, whose name matches its type (Exam, Quiz, Assignment…) or whose words appear in its title. Anything else goes to the last station. Use the arrows to change the order.")
            }

            Section("Preview") {
                StationPreview(list: list)
            }

            Section {
                Button("Restore the default stations…") { confirmReset = true }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Restore the default stations?", isPresented: $confirmReset) {
            Button("Restore defaults", role: .destructive) { store.config.stations = StationDef.defaults }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your own stations and colors will be replaced with Exam, Quiz, Assignment, Discussion, Deadline and Other.")
        }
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

    func move(_ id: String, by offset: Int) {
        var s = store.config.stations.filter { !$0.catchAll }
        guard let i = s.firstIndex(where: { $0.id == id }) else { return }
        let j = i + offset
        guard s.indices.contains(j) else { return }
        s.swapAt(i, j)
        store.config.stations = s + store.config.stations.filter { $0.catchAll }
    }

    func delete(_ id: String) {
        store.config.stations.removeAll { $0.id == id && !$0.catchAll }
    }
}

struct StationRow: View {
    @Binding var station: StationDef
    let isFirst: Bool
    let isLastMovable: Bool
    let move: (Int) -> Void
    let delete: () -> Void
    @State private var picking = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { picking.toggle() } label: {
                RoundedRectangle(cornerRadius: 6)
                    .fill(station.paper)
                    .overlay(alignment: .top) { Rectangle().fill(station.ink).frame(height: 4) }
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.2)))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .frame(width: 34, height: 40)
            }
            .buttonStyle(.plain)
            .help("Change color")
            .accessibilityLabel("Color for \(station.name)")
            .popover(isPresented: $picking, arrowEdge: .bottom) { ColorChooser(color: $station.color, name: station.name.isEmpty ? "Station" : station.name) }

            VStack(alignment: .leading, spacing: 6) {
                TextField("Name", text: $station.name)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.weight(.semibold))
                if station.catchAll {
                    Text("Catches everything the other stations don't. Always last.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    TextField("Words that send tasks here, separated by commas", text: Binding(
                        get: { station.keywords.joined(separator: ", ") },
                        set: { station.keywords = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.callout)
                }
            }

            if !station.catchAll {
                HStack(spacing: 2) {
                    Button { move(-1) } label: { Image(systemName: "chevron.up") }
                        .disabled(isFirst)
                        .help("Move up")
                    Button { move(1) } label: { Image(systemName: "chevron.down") }
                        .disabled(isLastMovable)
                        .help("Move down")
                    Button(role: .destructive, action: delete) { Image(systemName: "trash") }
                        .help("Delete station")
                }
                .buttonStyle(.borderless)
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Swatches, plus hue and shade sliders and a hex field for any other color, with a live preview.
struct ColorChooser: View {
    @Binding var color: UInt32
    var name: String = "Station"
    @Environment(\.dismiss) private var dismiss
    /// Kept while the popover is open so the hue doesn't jump when the color passes through grey.
    @State private var hue: Double = 0
    @State private var sat: Double = 0.6
    @State private var shade: Double = 0.9
    @State private var hexText = ""
    @State private var hexBad = false
    @State private var showCustom = false

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 14) {
                SectionLabel("Colors")
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 10), count: 7), spacing: 10) {
                    ForEach(StationDef.swatches, id: \.self) { hex in
                        let on = color == hex
                        Button { set(hex) } label: {
                            Circle()
                                .fill(Color(hex: hex))
                                .overlay(Circle().stroke(Color.primary.opacity(0.16)))
                                .overlay {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 12, weight: .heavy))
                                        .foregroundStyle(StationColor.isDark(hex) ? Color.white : Color(red: 0.15, green: 0.14, blue: 0.12))
                                        .opacity(on ? 1 : 0)
                                }
                                .padding(3)
                                .overlay(Circle().stroke(on ? Theme.green : Color.clear, lineWidth: 2))
                                .frame(width: 30, height: 30)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(String(format: "#%06X", hex))
                        .accessibilityLabel(String(format: "Color #%06X", hex))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                    customButton
                }

                if showCustom {
                Divider()
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 12) {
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
                        HStack(spacing: 8) {
                            HStack(spacing: 3) {
                                Text("#").foregroundStyle(.secondary)
                                TextField("RRGGBB", text: $hexText)
                                    .textFieldStyle(.plain)
                                    .frame(width: 64)
                                    .onSubmit(commitHex)
                                    .onChange(of: hexText) { _, _ in commitHex() }
                            }
                            .font(.system(.callout, design: .monospaced))
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(hexBad ? Theme.red : Color.primary.opacity(0.2)))
                            if hexBad { Text("Use 6 digits, 0–9 and A–F").font(.caption2).foregroundStyle(Theme.red) }
                        }
                    }
                }
                }
            }
            .frame(width: 290)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("Preview")
                let st = StationDef(name: name, color: color)
                HStack(spacing: 6) {
                    Circle().fill(st.ink).frame(width: 7, height: 7)
                    Text(name.uppercased()).lineLimit(1)
                }
                .font(Rail.cond(13, .bold))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .foregroundStyle(st.text)
                .background(st.paper, in: Capsule())
                .overlay(Capsule().stroke(st.ink))
                VStack(alignment: .leading, spacing: 4) {
                    Text("#014 · \(name.uppercased())").font(Rail.cond(12, .bold)).lineLimit(1)
                    Text("Sample task").font(.system(size: 12, weight: .bold, design: .monospaced))
                    Line().stroke(st.text.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1)
                    Text("DUE TUE DEC 15").font(.system(size: 10, design: .monospaced))
                }
                .padding(EdgeInsets(top: 12, leading: 10, bottom: 16, trailing: 10))
                .frame(width: 140, alignment: .leading)
                .foregroundStyle(st.text)
                .background(st.paper, in: TicketShape(tooth: 4))
                .overlay(alignment: .top) { Rectangle().fill(st.ink).frame(height: 4) }
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                Spacer(minLength: 0)
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.green)
                    .frame(maxWidth: .infinity)
                    .keyboardShortcut(.defaultAction)
            }
            .frame(width: 150)
        }
        .padding(16)
        .onAppear {
            load(color)
            showCustom = !StationDef.swatches.contains(color)
        }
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
                Circle().stroke(Color.primary.opacity(0.16))
                Circle().fill(Color.white).frame(width: 16, height: 16).shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                Image(systemName: "plus").font(.system(size: 9, weight: .heavy)).foregroundStyle(Color(hex: 0x10231A))
            }
            .padding(3)
            .overlay(Circle().stroke(isCustom ? Theme.green : Color.clear, lineWidth: 2))
            .frame(width: 30, height: 30)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Custom color")
        .accessibilityLabel("Custom color")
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

private struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.caption2.weight(.bold)).tracking(0.6).foregroundStyle(.secondary)
    }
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
                    .overlay(Capsule().stroke(Color.primary.opacity(0.14)))
                    .frame(height: 14)
                Circle()
                    .fill(knob)
                    .overlay(Circle().stroke(Color.white, lineWidth: 3))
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

/// How the chips and a ticket will look.
struct StationPreview: View {
    let list: [StationDef]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(list) { st in
                        HStack(spacing: 6) {
                            Circle().fill(st.ink).frame(width: 8, height: 8)
                            Text(st.name.uppercased())
                        }
                        .font(Rail.cond(14, .semibold))
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .foregroundStyle(st.text)
                        .background(st.paper, in: Capsule())
                        .overlay(Capsule().stroke(st.ink))
                    }
                }
                .padding(2)
            }
            HStack(spacing: 14) {
                ForEach(list.prefix(3)) { st in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("#014 · \(st.name.uppercased())").font(Rail.cond(13))
                        Text("Sample task").font(.system(size: 13, weight: .bold, design: .monospaced))
                    }
                    .padding(EdgeInsets(top: 12, leading: 10, bottom: 14, trailing: 10))
                    .frame(width: 150, alignment: .leading)
                    .foregroundStyle(st.text)
                    .background(st.paper, in: TicketShape(tooth: 5))
                    .overlay(alignment: .top) { Rectangle().fill(st.ink).frame(height: 4) }
                    .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
