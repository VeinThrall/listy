import SwiftUI
import AppKit

// The menus at the top of the screen, and the About window.

/// Every page and every everyday action, each with its keys: File makes new things, Go opens pages, and Kitchen has the
/// focus timer, the spike and what's on your desktop.
struct ListyCommands: Commands {
    /// Nothing here works until someone's signed in.
    @ObservedObject var gate: AccessGate
    let store: ConfigStore
    let completions: CompletionStore

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Listy") { About.show() }
        }
        CommandGroup(replacing: .newItem) {
            Button("New Task") { AppModel.shared.newTask() }
                .keyboardShortcut("n")
                .disabled(!gate.isOpen)
            Button("New Note on Your Desktop") { AppModel.shared.newNote() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(!gate.isOpen)
            Divider()
            Button("Refresh") { AppModel.shared.refresh() }
                .keyboardShortcut("r")
                .disabled(!gate.isOpen)
        }
        SidebarCommands()
        CommandMenu("Go") {
            ForEach(Array(Page.allCases.enumerated()), id: \.element) { i, page in
                Button(page.title) { AppModel.shared.show(page) }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
            }
            .disabled(!gate.isOpen)
        }
        CommandMenu("Kitchen") {
            Button("Focus Timer") { AppModel.shared.openTimer() }
                .keyboardShortcut("k")
                .disabled(!gate.isOpen)
            BurnCommand(completions: completions)
                .disabled(!gate.isOpen)
            Divider()
            Menu("On Your Desktop") { DeskMenuItems().environmentObject(store) }
                .disabled(!gate.isOpen)
        }
        CommandGroup(replacing: .help) {
            Link("Listy Guide", destination: About.guide)
        }
        // Sample data only: starts each of the motions, to look at them closely.
        if Demo.isOn {
            CommandMenu("Demo") {
                ForEach(DemoMotion.allCases, id: \.self) { m in Button(m.rawValue) { m.play() } }
            }
        }
    }
}

/// What the Demo menu can show (only with `--demo`): a pretend hand does what yours would.
@MainActor
enum DemoMotion: String, CaseIterable {
    case carryNote = "Carry a note"
    case carryDesigned = "Carry a note from the Sticky Notes page"
    case spikeNote = "Carry a note to the spike"
    case burnNote = "Burn a note"
    case print = "Print the receipt"
    case carryReceipt = "Rip off the receipt and carry it"
    case spikeReceipt = "Spike a receipt"
    case stretchRail = "Stretch the rail"

    func play() {
        let post = NotificationCenter.default.post(name:object:userInfo:)
        switch self {
        case .carryNote: post(.listyDemoCarry, nil, nil)
        case .carryDesigned:
            AppModel.shared.store?.config.notesOnDesktop = true
            runAfter(0.8) { post(.listyDemoCarryDesigned, nil, nil) }
        case .spikeNote: post(.listyDemoCarry, nil, ["spike": true])
        case .burnNote: post(.listyDemoFinish, nil, ["burn": true])
        case .print: AppModel.shared.receipts?.printReceipt()
        case .carryReceipt: PrinterWindows.shared?.demoCarry()
        case .spikeReceipt: PrinterWindows.shared?.demoSpike()
        case .stretchRail: post(.listyDemoStretch, nil, nil)
        }
    }
}

/// Lights the lighter now, if there's anything on the spike. (A view of its own, so only this follows the spike.)
private struct BurnCommand: View {
    @ObservedObject var completions: CompletionStore

    var body: some View {
        Button("Burn the Done Tickets") { AppModel.shared.burnSpike() }
            .disabled(completions.spike.isEmpty)
    }
}

// MARK: - About

/// The About window: the version, and the people whose recordings Listy's sounds are made from. (Every recording, its
/// link and its licence is in Support/Sounds/CREDITS.md.)
@MainActor
enum About {
    static let guide = URL(string: "https://github.com/VeinThrall/listy#readme")!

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

    static func show() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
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
        for t in sounds {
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
