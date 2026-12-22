import SwiftUI

// MARK: - A task written on a sticky note

/// A task as a sticky note: handwriting on square paper, the due date in red pen, a box to tick.
/// Used on the Today board, the Tasks page and your Mac's desktop.
struct StickyFace: View {
    let paper: UInt32
    /// Small line above the title (the course).
    var header: String? = nil
    let title: String
    var note: String? = nil
    var due: String? = nil
    var dueUrgent: Bool = false
    var cooking: Bool = false
    var lifted: Bool = false
    var hovering: Bool = false
    /// Typing in the note: the binding to type into, and what the first line means.
    var editing: Bool = false
    var text: Binding<String>? = nil
    var editHint: String = "First line is the title"
    var onSave: () -> Void = {}
    var onEdit: (() -> Void)? = nil
    /// Smaller writing, for the small notes on Today's board.
    var compact: Bool = false
    /// While writing your note on a task from school, its title stays in view (you can't change it).
    var titleWhileWriting: Bool = false
    let onDone: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            if editing, let text {
                VStack(alignment: .leading, spacing: 0) {
                    if titleWhileWriting {
                        Text(title)
                            .font(.hand(compact ? 13 : 15, bold: true))
                            .foregroundStyle(Ink.pen.opacity(0.75))
                            .lineLimit(2)
                            .padding(EdgeInsets(top: compact ? 13 : 16, leading: 12, bottom: -6, trailing: 10))
                    }
                    NoteTextEditor(text: text, ink: Ink.pen, bottom: 8, hint: editHint, font: .hand(compact ? 13 : 14), onSave: onSave)
                        .padding(.top, titleWhileWriting || compact ? 0 : 4)
                }
            } else {
                words
            }
        }
        .background(PostItPaper(color: paper, lifted: lifted))
        .overlay(alignment: .topTrailing) {
            if let onEdit, hovering && !editing && !lifted {
                Button(action: onEdit) {
                    Image(systemName: "pencil")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Ink.pen.opacity(0.65))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(5)
                .help("Edit (or double-click the note)")
                .transition(.opacity)
            }
        }
    }

    /// Short titles are written bigger, the way you'd fill a sticky note by hand.
    var titleSize: CGFloat {
        let big: CGFloat = compact ? 17 : 21
        return title.count <= 18 ? big : (title.count <= 34 ? big - 2 : big - 4)
    }

    var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let header, !header.isEmpty {
                Text(header)
                    .font(.hand(compact ? 11.5 : 12.5))
                    .foregroundStyle(Ink.pen.opacity(0.55))
                    .lineLimit(1)
            }
            Text(title.isEmpty ? "New note" : title)
                .font(.hand(titleSize, bold: true))
                .foregroundStyle(Ink.pen)
                .lineLimit(4)
                .minimumScaleFactor(0.75)
                .fixedSize(horizontal: false, vertical: true)
            if let note, !note.isEmpty {
                Text(note)
                    .font(.hand(compact ? 13 : 14))
                    .foregroundStyle(Ink.pen.opacity(0.82))
                    .lineLimit(4)
                    .padding(.top, 1)
            }
            Spacer(minLength: 0)
            // A real Done button on every note. When the due time and "Done" don't fit side by side,
            // the due time goes on its own line above.
            ViewThatFits(in: .horizontal) {
                bottomRow(labelled: true)
                VStack(alignment: .leading, spacing: 0) {
                    dueLine
                    bottomRow(labelled: true, showDue: false)
                }
            }
        }
        // (The writing starts just below the tape.)
        .padding(EdgeInsets(top: compact ? 14 : 17, leading: 13, bottom: 7, trailing: 7))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension StickyFace {
    /// When it's due, underlined in red when it's soon.
    @ViewBuilder var dueLine: some View {
        if let due {
            VStack(alignment: .leading, spacing: -2) {
                Text(due)
                    .font(.hand(compact ? 12.5 : 14, bold: dueUrgent))
                    .foregroundStyle(dueUrgent ? Ink.red : Ink.pen.opacity(0.72))
                    .lineLimit(1)
                if dueUrgent {
                    Squiggle()
                        .stroke(Ink.red.opacity(0.8), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                        .frame(width: 54, height: 5)
                }
            }
        }
    }

    func bottomRow(labelled: Bool, showDue: Bool = true) -> some View {
        HStack(alignment: .bottom, spacing: 6) {
            if showDue { dueLine }
            if cooking {
                Image(systemName: "flame.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Ink.soon)
                    .help("Cooking")
            }
            Spacer(minLength: 2)
            HandCheckButton(ink: Ink.pen, tickInk: Ink.red, size: compact ? 16 : 19, label: labelled ? "Done" : nil,
                            labelFont: .hand(compact ? 13 : 15, bold: true), help: "Done", action: onDone)
        }
    }
}

// MARK: - A task printed on a small ticket

/// A task as a small kitchen ticket (the "Order tickets" look for notes): printed, torn off, ticked when done.
struct ReceiptNoteFace: View {
    let seed: Int
    let station: StationDef
    let title: String
    var note: String? = nil
    var countdown: String? = nil
    var countdownInk: Color = Ink.print
    var stamp: String? = nil
    var hovering: Bool = false
    var editing: Bool = false
    var text: Binding<String>? = nil
    var editHint: String = "First line is the title"
    var onSave: () -> Void = {}
    var onEdit: (() -> Void)? = nil
    let onDone: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            if editing, let text {
                NoteTextEditor(text: text, ink: Ink.print, bottom: 14, hint: editHint, font: .receipt(12.5), onSave: onSave)
            } else {
                printed
            }
        }
        .background(ReceiptPaper(seed: seed))
        .overlay(alignment: .top) { RailBall().offset(y: -5) }
        .overlay(alignment: .topTrailing) {
            if let onEdit, hovering && !editing {
                Button(action: onEdit) {
                    Image(systemName: "pencil")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Ink.print.opacity(0.6))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
                .padding(.trailing, 6)
                .help("Edit (or double-click the ticket)")
            }
        }
    }

    var printed: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(String(format: "#%03ld", seed % 1000))
                    .font(.receipt(9.5, weight: .semibold))
                    .foregroundStyle(Ink.print.opacity(0.5))
                Text(station.name.uppercased())
                    .font(.receipt(9.5, weight: .bold))
                    .foregroundStyle(Ink.print)
                    .padding(.horizontal, 3)
                    .background(HighlighterShape().fill(station.ink.opacity(0.32)))
                    .lineLimit(1)
                Spacer(minLength: 2)
                if let countdown {
                    Text(countdown.uppercased())
                        .font(.receipt(9.5, weight: .bold))
                        .foregroundStyle(countdownInk)
                        .lineLimit(1)
                }
            }
            DashedRule()
            Text(title.isEmpty ? "New note" : title)
                .font(.receipt(13, weight: .semibold))
                .foregroundStyle(Ink.print)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if let note, !note.isEmpty {
                Text(note)
                    .font(.hand(13))
                    .foregroundStyle(Ink.blue)
                    .lineLimit(3)
                    .rotationEffect(.degrees(-1.2), anchor: .leading)
            }
            Spacer(minLength: 0)
            if let stamp {
                HStack {
                    Spacer(minLength: 0)
                    RubberStamp(text: stamp, angle: stamp == "LATE" ? -8 : 6)
                        .padding(.trailing, 6)
                }
                .padding(.vertical, -2)
            }
            DashedRule()
            HandCheckButton(ink: Ink.print, tickInk: Ink.red, size: 16, label: "DONE", labelFont: .receipt(11.5, weight: .bold),
                            help: "Done: the ticket burns", action: onDone)
                .padding(.leading, -4)
        }
        .padding(EdgeInsets(top: 13, leading: 12, bottom: 12, trailing: 12))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Countdown wording for paper

enum PaperDue {
    /// The ink for a countdown printed or written on paper (paper stays light in dark mode).
    static func ink(due: Date, undated: Bool, now: Date) -> Color {
        if undated { return Ink.violet }
        let left = due.timeIntervalSince(now)
        if left < 0 { return Ink.red }
        if left < 86_400 { return Ink.red }
        if left < 3 * 86_400 { return Ink.soon }
        return Ink.print.opacity(0.7)
    }

    /// RUSH within a day, LATE once it's past due.
    static func stamp(due: Date, undated: Bool, now: Date) -> String? {
        guard !undated else { return nil }
        let left = due.timeIntervalSince(now)
        if left < 0 { return "LATE" }
        if left < 86_400 { return "RUSH" }
        return nil
    }
}
