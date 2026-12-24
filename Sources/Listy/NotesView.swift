import SwiftUI

/// Sticky Notes: a gallery of your notes, and beside it how the one you picked looks.
struct StickyNotesView: View {
    @EnvironmentObject var notes: NotesStore
    @EnvironmentObject var store: ConfigStore
    @State private var undo: UndoOffer?

    var body: some View {
        HStack(spacing: 0) {
            gallery.frame(maxWidth: .infinity, maxHeight: .infinity)
            if let id = notes.selected, let note = notes.binding(id) {
                NoteInspector(note: note, onDelete: { remove(id) })
                    .id(id)
                    .frame(width: 316)
                    .frame(maxHeight: .infinity)
                    .background(store.cardFill, in: RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.l, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
                    .padding(.vertical, Space.s)
                    .padding(.trailing, Space.s)
            }
        }
        .undoSlip($undo)
    }

    private var gallery: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                if notes.notes.isEmpty {
                    EmptyState(symbol: "note.text", title: "No notes yet", message: "One can show what's next, your exams, the timer, or your own words.",
                               actionTitle: "New note") { notes.add(.upNext) }
                        .frame(minHeight: 360)
                } else {
                    if !store.config.notesOnDesktop { hidden }
                    tiles
                }
            }
            .padding(Space.page)
        }
    }

    /// They're all put away: one button brings them back.
    private var hidden: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "eye.slash").foregroundStyle(Theme.quiet).accessibilityHidden(true)
            Text("Hidden from your desktop").foregroundStyle(Theme.quiet).lineLimit(1)
            Spacer(minLength: Space.s)
            IconButton(symbol: "eye", name: "Show them again", prominent: true) {
                Sounds.play(.toggleOn)
                store.config.notesOnDesktop = true
            }
        }
        .font(.callout)
        .card(padding: Space.m)
    }

    private var tiles: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 260), spacing: Space.l, alignment: .top)],
                  alignment: .leading, spacing: Space.l) {
            ForEach(notes.notes) { n in
                NoteTile(note: n, selected: n.id == notes.selected) { notes.selected = n.id }
            }
            NewNoteTile()
        }
    }

    /// Off it goes, with a few seconds to take it back.
    private func remove(_ id: String) {
        guard let i = notes.notes.firstIndex(where: { $0.id == id }) else { return }
        let note = notes.notes[i]
        Sounds.play(.crumple)
        notes.remove(id)
        undo = UndoOffer(text: note.content.title, symbol: "trash", label: "Deleted", undo: {
            notes.notes.insert(note, at: min(i, notes.notes.count))
            notes.selected = note.id
            Sounds.play(.undo)
        })
    }
}

/// A note in the gallery: click it to change how it looks; the eye puts it on your desktop, or away.
struct NoteTile: View {
    let note: StickyNote
    let selected: Bool
    let pick: () -> Void
    @EnvironmentObject var notes: NotesStore

    var body: some View {
        VStack(spacing: Space.xs) {
            Button(action: pick) {
                NoteCard(note: note)
                    .frame(height: 220)
                    .overlay(RoundedRectangle(cornerRadius: Radius.l, style: .continuous)
                        .strokeBorder(selected ? Theme.ink : Color.clear, lineWidth: 2.5)
                        .padding(5))
                    .contentShape(Rectangle())
            }
            .buttonStyle(RowStyle(radius: Radius.l, wash: false))
            .accessibilityLabel(note.content.title)
            .accessibilityAddTraits(selected ? .isSelected : [])
            IconButton(symbol: note.onDesktop ? "eye" : "eye.slash",
                       name: note.onDesktop ? "On your desktop (click to hide it)" : "Hidden (click to put it on your desktop)",
                       tint: note.onDesktop ? Theme.ink : Theme.quiet, size: 28) {
                Sounds.play(note.onDesktop ? .toggleOff : .toggleOn)
                notes.update(note.id) { $0.onDesktop.toggle() }
            }
            .plated(Circle())
        }
    }
}

struct NewNoteTile: View {
    @EnvironmentObject var notes: NotesStore

    var body: some View {
        Menu {
            ForEach(NoteContent.allCases) { c in
                Button { notes.add(c) } label: { Label(c.title, systemImage: c.symbol).labelStyle(.titleAndIcon) }
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 192)
                .background(RoundedRectangle(cornerRadius: Radius.l, style: .continuous)
                    .strokeBorder(Theme.ink.opacity(0.45), style: StrokeStyle(lineWidth: 2, dash: [6, 5])))
                .plated(RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
                .padding(NoteCard.edge)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(RowStyle(radius: Radius.l, wash: false))
        .menuIndicator(.hidden)
        .instantName("New note")
    }
}

// MARK: - How a note looks

/// One note's look: what it shows, its paper and its lettering. The finer things are under More.
struct NoteInspector: View {
    @Binding var note: StickyNote
    let onDelete: () -> Void
    @EnvironmentObject var notes: NotesStore
    @EnvironmentObject var store: ConfigStore
    @State private var customPaper = false
    @State private var customSecond = false
    @State private var customInk = false
    @AppStorage("noteMore") private var more = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let stickers = ["📌", "⭐️", "📚", "✏️", "☕️", "🌿", "🎯", "💚", "❤️"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                shows
                paper
                lettering
                moreButton
                if more {
                    if isList { list }
                    finish
                    words
                    touches
                    place
                }
            }
            .padding(Space.xl)
        }
        .scrollIndicators(.never)
        .toggleStyle(.switch)
        .controlSize(.small)
        .safeAreaInset(edge: .bottom, spacing: 0) { foot }
    }

    /// Always in the same place, however far down you've scrolled.
    private var foot: some View {
        HStack {
            IconButton(symbol: "plus.square.on.square", name: "Duplicate") { notes.duplicate(note.id) }
            Spacer()
            IconButton(symbol: "trash", name: "Delete", tint: Theme.late, action: onDelete)
        }
        .padding(.horizontal, Space.xl)
        .padding(.vertical, Space.m)
        // (What the panel above it is made of, so they're one piece.)
        .background(store.cardFill)
        // (Not a Divider: over a row that's one that stands up.)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: Radius.l, bottomTrailingRadius: Radius.l, style: .continuous))
    }

    private var isList: Bool { [.upNext, .today, .anytime].contains(note.content) }

    // MARK: The first three

    private var shows: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            PictureChoice(title: "Shows", choices: NoteContent.allCases, selection: $note.content, name: { $0.title }) { c in
                Image(systemName: c.symbol).font(.system(size: 13, weight: .medium))
            }
            if note.content == .text {
                TextEditor(text: $note.text)
                    .font(.callout)
                    .frame(height: 90)
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .padding(Space.xs)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
                    .accessibilityLabel("What it says")
            }
        }
    }

    private var paper: some View {
        group("Paper") {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: Space.s), count: 7), alignment: .leading, spacing: Space.s) {
                ForEach(NoteStyle.papers, id: \.self) { hex in
                    dot(hex, on: note.style.paper == hex, size: 24) { note.style.paper = hex }
                }
                anyColor(24) { customPaper = true }
                    .popover(isPresented: $customPaper) { ColorChooser(color: $note.style.paper, name: "Note") }
            }
        }
    }

    private var lettering: some View {
        group("Lettering") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s), count: 3), spacing: Space.s) {
                ForEach(NoteFont.allCases) { f in font(f) }
            }
        }
    }

    private func font(_ f: NoteFont) -> some View {
        let on: Bool = note.style.font == f
        let shape = RoundedRectangle(cornerRadius: Radius.s, style: .continuous)
        return Button { note.style.font = f } label: {
            Text(f.title)
                .font(f.font(12))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(on ? Theme.ink : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(on ? Theme.accentSoft : Theme.fill, in: shape)
                .overlay(shape.strokeBorder(on ? Theme.ink : Color.clear, lineWidth: 1.5))
        }
        .buttonStyle(RowStyle(radius: Radius.s))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var moreButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { more.toggle() }
        } label: {
            HStack(spacing: Space.xs) {
                Text(more ? "Less" : "More")
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(more ? 180 : 0))
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, Space.s)
            .frame(height: 26)
        }
        .buttonStyle(RowStyle(radius: Radius.s))
        .padding(.leading, -Space.s)
    }

    // MARK: Under More

    private var list: some View {
        group("List") {
            Stepper("Up to \(note.style.maxItems)", value: $note.style.maxItems, in: 1...8)
            Toggle("Course and time", isOn: $note.style.details)
            if note.style.align == .leading {
                PictureChoice(title: "Bullets", choices: NoteBullet.allCases, selection: $note.style.bullet, name: { $0.title }) { b in
                    Image(systemName: bulletSymbol(b)).font(.system(size: 9, weight: .bold))
                }
            }
        }
    }

    private func bulletSymbol(_ b: NoteBullet) -> String {
        switch b {
        case .dot: return "circle.fill"
        case .circle: return "circle"
        case .dash: return "minus"
        case .blank: return "nosign"
        }
    }

    private var finish: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            PictureChoice(title: "Finish", choices: NoteFinish.allCases, selection: $note.style.finish, name: { $0.title }) { f in
                sample(f)
            }
            if note.style.finish == .gradient { secondColor }
            PictureChoice(title: "Pattern", choices: NotePattern.allCases, selection: $note.style.pattern, name: { $0.title }) { p in
                Image(systemName: patternSymbol(p)).font(.system(size: 13, weight: .regular))
            }
            slider("See-through", value: $note.style.seeThrough, range: 0...0.8, show: "\(Int(note.style.seeThrough * 100))%")
        }
    }

    /// A scrap of this note's paper, finished this way.
    private func sample(_ f: NoteFinish) -> some View {
        var s = note.style
        s.finish = f
        s.pattern = .plain
        s.corner = 4
        s.seeThrough = 0
        s.border = true
        return NotePaper(style: s).frame(width: 32, height: 20)
    }

    private func patternSymbol(_ p: NotePattern) -> String {
        switch p {
        case .plain: return "rectangle"
        case .lines: return "line.3.horizontal"
        case .grid: return "squareshape.split.3x3"
        case .dots: return "circle.grid.3x3.fill"
        }
    }

    private var secondColor: some View {
        HStack(spacing: Space.s) {
            Text("Second color").font(.callout)
            Spacer()
            automatic(on: note.style.paper2 == nil, size: 22) { note.style.paper2 = nil }
            dot(note.style.gradientEnd, on: note.style.paper2 != nil, size: 22) { customSecond = true }
                .popover(isPresented: $customSecond) { ColorChooser(color: secondBinding, name: "Second color") }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            group("Text") {
                slider("Size", value: $note.style.size, range: 11...22, show: "\(Int(note.style.size)) pt")
                HStack(spacing: Space.s) {
                    // The first dot is automatic: dark ink on light paper, white on dark.
                    automatic(on: note.style.inkColor == nil, size: 20) { note.style.inkColor = nil }
                    ForEach(NoteStyle.inks, id: \.self) { hex in
                        dot(hex, on: note.style.inkColor == hex, size: 20) { note.style.inkColor = hex }
                    }
                    anyColor(20) { customInk = true }
                        .popover(isPresented: $customInk) { ColorChooser(color: inkBinding, name: "Text") }
                }
            }
            PictureChoice(title: "Lines", choices: NoteSpacing.allCases, selection: $note.style.spacing, name: { $0.title }) { sp in
                VStack(spacing: 9 * sp.factor) {
                    ForEach(0..<3, id: \.self) { _ in Capsule().frame(width: 18, height: 1.5) }
                }
            }
            PictureChoice(title: "Align", choices: NoteAlign.allCases, selection: $note.style.align, name: { $0.title }) { a in
                Image(systemName: a.symbol).font(.system(size: 13, weight: .medium))
            }
        }
    }

    private var touches: some View {
        group("Finishing touches") {
            slider("Corners", value: $note.style.corner, range: 0...24, show: "\(Int(note.style.corner))")
            slider("Tilt", value: $note.style.tilt, range: -6...6, show: String(format: "%.1f°", note.style.tilt))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: Space.s) {
                Toggle("Tape", isOn: $note.style.tape)
                Toggle("Shadow", isOn: $note.style.shadow)
                Toggle("Title", isOn: $note.style.header)
                Toggle("Border", isOn: $note.style.border)
            }
            stickers
        }
    }

    private var stickers: some View {
        HStack(spacing: Space.xxs) {
            ForEach(Self.stickers, id: \.self) { e in
                let on: Bool = note.style.sticker == e
                Button { note.style.sticker = on ? "" : e } label: {
                    Text(e).font(.system(size: 15))
                        .frame(width: 27, height: 28)
                        .background(on ? Theme.accentSoft : Color.clear, in: Circle())
                        .overlay(Circle().strokeBorder(on ? Theme.ink : Color.clear, lineWidth: 1.5))
                }
                .buttonStyle(RowStyle(radius: 14))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sticker")
    }

    private var place: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            PictureChoice(title: "Place", choices: NotePlacement.allCases, selection: $note.style.placement, name: { $0.title }) { p in
                Image(systemName: p == .desktop ? "menubar.dock.rectangle" : "square.stack.3d.up").font(.system(size: 13, weight: .medium))
            }
            HStack(spacing: Space.s) {
                Text("Size").font(.system(size: 13, weight: .semibold))
                Spacer()
                ForEach(NotesStore.sizes, id: \.self) { preset in
                    Button(preset.name) { notes.setSize(note.id, preset.size) }
                        .buttonStyle(PillButtonStyle())
                        .instantName(sizeName(preset.name))
                }
            }
        }
    }

    private func sizeName(_ letter: String) -> String {
        switch letter {
        case "S": return "Small"
        case "M": return "Medium"
        default: return "Large"
        }
    }

    private var secondBinding: Binding<UInt32> {
        Binding(get: { note.style.gradientEnd }, set: { note.style.paper2 = $0 })
    }

    private var inkBinding: Binding<UInt32> {
        Binding(get: { note.style.inkColor ?? (StationColor.isDark(note.style.paper) ? 0xFFFFFF : 0x2A2722) },
                set: { note.style.inkColor = $0 })
    }

    // MARK: Small parts

    private func group<C: View>(_ title: String, @ViewBuilder _ choices: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(title).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
            choices()
        }
    }

    /// A color to pick, with a ring around the one that's picked.
    private func dot(_ hex: UInt32, on: Bool, size: CGFloat, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            Circle()
                .fill(Color(hex: hex))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.18)))
                .frame(width: size, height: size)
                .padding(2)
                .overlay(Circle().strokeBorder(on ? Theme.ink : Color.clear, lineWidth: 2).padding(-1))
        }
        .buttonStyle(RowStyle(radius: size, wash: false))
        .instantName(StationColor.name(hex))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Lets the paper decide.
    private func automatic(on: Bool, size: CGFloat, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            Image(systemName: "circle.lefthalf.filled")
                .font(.system(size: size * 0.94))
                .frame(width: size, height: size)
                .padding(2)
                .overlay(Circle().strokeBorder(on ? Theme.ink : Color.clear, lineWidth: 2).padding(-1))
        }
        .buttonStyle(RowStyle(radius: size, wash: false))
        .instantName("Automatic")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func anyColor(_ size: CGFloat, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            Circle()
                .fill(AngularGradient(colors: ColorChooser.rainbow.map { Color(hex: $0) }, center: .center))
                .overlay(Image(systemName: "plus").font(.system(size: size * 0.4, weight: .heavy)).foregroundStyle(Color(hex: 0x23262E)))
                .frame(width: size, height: size)
                .padding(2)
        }
        .buttonStyle(RowStyle(radius: size, wash: false))
        .instantName("Any color")
    }

    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, show: String) -> some View {
        HStack(spacing: Space.m) {
            Text(label).font(.callout).frame(width: 80, alignment: .leading)
            Slider(value: value, in: range).accessibilityLabel(label)
            Text(show).font(.caption.monospacedDigit()).foregroundStyle(Theme.quiet).frame(width: 40, alignment: .trailing)
        }
    }
}
