import SwiftUI
import AppKit
import ListyAccess

// The menus at the top of the screen, and the About window.

/// Every page and every everyday action, each with its symbol and its keys: File makes new things, Go opens pages, and
/// Kitchen has the timer, the spike and your paper on the desktop.
struct ListyCommands: Commands {
    /// Nothing here works until someone's signed in.
    @ObservedObject var gate: AccessGate
    let store: ConfigStore
    let completions: CompletionStore

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button { About.show() } label: { MenuLabel("About Listy", "info.circle") }
        }
        CommandGroup(replacing: .newItem) {
            Button { AppModel.shared.newTask() } label: { MenuLabel("New Task", "plus") }
                .keyboardShortcut("n")
                .disabled(!gate.isOpen)
            Button { AppModel.shared.newNote() } label: { MenuLabel("New Note on Your Desktop", "note.text.badge.plus") }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(!gate.isOpen)
            Divider()
            Button { AppModel.shared.refresh() } label: { MenuLabel("Refresh", "arrow.clockwise") }
                .keyboardShortcut("r")
                .disabled(!gate.isOpen)
        }
        CommandMenu("Go") {
            ForEach(Page.everyday) { p in GoItem(page: p) }
                .disabled(!gate.isOpen)
            Divider()
            GoItem(page: .connections)
                .disabled(!gate.isOpen)
        }
        CommandMenu("Kitchen") {
            Button { AppModel.shared.openTimer() } label: { MenuLabel("Focus Timer", "timer") }
                .keyboardShortcut("k")
                .disabled(!gate.isOpen)
            BurnCommand(completions: completions, store: store)
                .disabled(!gate.isOpen)
            Divider()
            PeekCommand()
                .disabled(!gate.isOpen)
            Menu { DeskMenuItems().environmentObject(store) } label: { MenuLabel("On Your Desktop", "menubar.dock.rectangle") }
                .disabled(!gate.isOpen)
        }
        CommandGroup(replacing: .help) {
            if let guide = About.guide {
                Link(destination: guide) { MenuLabel("Listy Guide", "book") }
            }
        }
        // Sample data only: starts each of the motions, to look at them closely.
        if Demo.isOn {
            CommandMenu("Demo") {
                ForEach(DemoMotion.allCases, id: \.self) { m in Button(m.rawValue) { m.play() } }
            }
        }
    }
}

/// A menu item's words with its symbol in front.
private struct MenuLabel: View {
    let title: String
    let symbol: String

    init(_ title: String, _ symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View { Label(title, systemImage: symbol).labelStyle(.titleAndIcon) }
}

/// Opens a page: the same symbol and the same keys as on the rail of symbols in the window.
private struct GoItem: View {
    let page: Page

    var body: some View {
        Button { AppModel.shared.show(page) } label: { MenuLabel(page.title, page.symbol) }
            .keyboardShortcut(KeyEquivalent(Character("\(page.number)")))
    }
}

/// Brings your notes and rail in front of everything, and puts them back. Its keys work in every app, so they're only
/// written here. (A view of its own, so only this follows it.)
private struct PeekCommand: View {
    @ObservedObject private var peek = Peek.shared

    var body: some View {
        Button { Peek.shared.toggle() } label: {
            MenuLabel(peek.up ? "Put Your Paper Back" : "Peek at Your Paper" + keys, peek.up ? "rectangle.stack.badge.minus" : "rectangle.stack")
        }
    }

    /// " (⌃⌥Space)", or nothing when no keys do it.
    private var keys: String { peek.shortcut == .off ? "" : " (" + peek.shortcut.title + ")" }
}

/// What the Demo menu can show (only with `--demo`): a pretend hand does what yours would.
@MainActor
enum DemoMotion: String, CaseIterable {
    case carryNote = "Carry a note"
    case carryDesigned = "Carry a note from the Sticky Notes page"
    case finish = "Done: burn a note, or spike a ticket"
    case newTicket = "Drop a blank ticket on the rail"
    case print = "Print the receipt"
    case carryReceipt = "Rip off the receipt and carry it"
    case spikeReceipt = "Spike a receipt"
    case stretchRail = "Stretch the rail"
    case openRoom = "Open the next look"

    func play() {
        let post = NotificationCenter.default.post(name:object:userInfo:)
        switch self {
        case .carryNote: post(.listyDemoCarry, nil, nil)
        case .carryDesigned:
            AppModel.shared.store?.config.notesOnDesktop = true
            // (There may be none on the desktop yet.)
            if let n = AppModel.shared.notes, n.deskNames == nil, let first = n.notes.first { n.update(first.id) { $0.onDesktop = true } }
            runAfter(0.8) { post(.listyDemoCarryDesigned, nil, nil) }
        case .finish: post(.listyDemoFinish, nil, nil)
        case .newTicket: post(.listyNewTicket, nil, nil)
        case .print: AppModel.shared.receipts?.printReceipt()
        case .carryReceipt: PrinterWindows.shared?.demoCarry()
        case .spikeReceipt: PrinterWindows.shared?.demoSpike()
        case .stretchRail: post(.listyDemoStretch, nil, nil)
        case .openRoom:
            guard let store = AppModel.shared.store, let i = RailLook.allCases.firstIndex(of: store.config.railLook) else { return }
            RoomChange.shared.go(to: RailLook.allCases[(i + 1) % RailLook.allCases.count], in: store)
        }
    }
}

/// Lights the lighter now, if there's anything on the spike. (A view of its own, so only this follows the spike.)
private struct BurnCommand: View {
    @ObservedObject var completions: CompletionStore
    @ObservedObject var store: ConfigStore

    var body: some View {
        Button { AppModel.shared.burnSpike() } label: { MenuLabel("Burn the Done Tickets", "flame") }
            .disabled(completions.spike.isEmpty || !store.config.hasSpike)
    }
}

// MARK: - About

/// The About window: the version, the people whose recordings Listy's sounds are made from, and who drew the letters in the
/// rooms. (Every recording, its link and its licence is in Support/Sounds/CREDITS.md, the letters are in
/// Support/Rooms/CREDITS.md.)
@MainActor
enum About {
    /// The guide comes with the app and opens in your browser: docs/GUIDE.md, made into a page by scripts/make-guide.py.
    static let guide = Bundle.main.url(forResource: "Guide", withExtension: "html")

    /// One line of thanks: what it is, who made it, and the licence when it asks to be named.
    struct Thanks {
        let what: String
        let who: [(name: String, link: String)]
        var license: (name: String, link: String)?
    }

    private static let by4 = (name: "CC BY 4.0", link: "https://creativecommons.org/licenses/by/4.0/")
    private static let by3 = (name: "CC BY 3.0", link: "https://creativecommons.org/licenses/by/3.0/")

    static let sounds: [Thanks] = [
        Thanks(what: "Crumpled and torn paper",
               who: [("Oculus Audio Pack 1 by Oculus VR, LLC", "https://developers.meta.com/vr/downloads/package/oculus-audio-pack-1/")], license: by4),
        Thanks(what: "Lighter", who: [("Benboncan", "https://freesound.org/s/66457/"), ("Dynamicell", "https://freesound.org/s/17548/")], license: by3),
        Thanks(what: "Cash drawer", who: [("Zott820", "https://freesound.org/s/209578/"), ("UncleSigmund", "https://freesound.org/s/36328/")], license: by4),
        Thanks(what: "Pencil, pages, tape and tools", who: [("Ben Burnes", "https://abstractionmusic.com/")]),
        Thanks(what: "Cards and a book", who: [("Kenney", "https://kenney.nl/")]),
        Thanks(what: "Bells and printers", who: [("AlaskaRobotics", "https://freesound.org/s/221515/"), ("13gkopeckak", "https://freesound.org/s/378911/"),
                                                 ("RobSp1derp1g", "https://freesound.org/s/615419/"),
                                                 ("13F_Panska_Tlolkova_Matilda", "https://freesound.org/s/378331/")]),
        Thanks(what: "Fire and air", who: [("raremess", "https://freesound.org/s/222557/"), ("qubodup", "https://freesound.org/s/60009/")]),
    ]

    static let letters = Thanks(
        what: "The letters in the rooms",
        who: [("Bricolage Grotesque", "https://fonts.google.com/specimen/Bricolage+Grotesque"), ("DM Mono", "https://fonts.google.com/specimen/DM+Mono"),
              ("Fraunces", "https://fonts.google.com/specimen/Fraunces"), ("Jost", "https://fonts.google.com/specimen/Jost")],
        license: (name: "SIL Open Font License 1.1", link: "https://openfontlicense.org"))

    static func show() {
        var options: [NSApplication.AboutPanelOptionKey: Any] = [.credits: credits]
        // (Given the icon, it doesn't ask macOS for it. See BundledIcon.)
        if let icon = BundledIcon.image { options[.applicationIcon] = icon }
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: options)
    }

    /// Small centered lines, with a link on every name.
    static var credits: NSAttributedString {
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        center.paragraphSpacing = 3
        let small = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let plain: [NSAttributedString.Key: Any] = [.font: small, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: center]
        let strong: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold),
                                                     .foregroundColor: NSColor.labelColor, .paragraphStyle: center]
        let out = NSMutableAttributedString()
        func add(_ text: String, _ look: [NSAttributedString.Key: Any], link: String? = nil) {
            var a = look
            if let link, let u = URL(string: link) { a[.link] = u }
            out.append(NSAttributedString(string: text, attributes: a))
        }
        add("Every sound is a real recording, edited for Listy.\n", strong)
        for t in sounds + [letters] {
            add(t.what + ": ", plain)
            for (i, w) in t.who.enumerated() {
                if i > 0 { add(i == t.who.count - 1 ? " and " : ", ", plain) }
                add(w.name, plain, link: w.link)
            }
            if let l = t.license {
                add(" (", plain)
                add(l.name, plain, link: l.link)
                add(")", plain)
            }
            add("\n", plain)
        }
        return out
    }
}
