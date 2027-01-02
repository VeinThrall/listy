import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Your tasks on your Mac's desktop: sticky notes, a rail, or both.
    @MainActor
    struct DeskTests {
        let school = (1...5).map { i in
            DeadlineGroup(entries: [SourceEntry(id: "s\(i)", source: .apple, title: "School \(i)", start: Date())])
        }
        let own = (1...2).map { i in
            DeadlineGroup(entries: [SourceEntry(id: "manual:m\(i)", source: .manual, title: "Mine \(i)", start: Date())])
        }

        func config(_ choice: DeskChoice, count: Int = 8) -> Config {
            var c = Config()
            c.deskChoice = choice
            c.deskNoteCount = count
            return c
        }

        // MARK: Where things start

        // MARK: The choice

        @Test func testChoiceRoundTrip() {
            for choice in DeskChoice.allCases {
                var c = Config()
                c.deskChoice = choice
                #expect(c.deskChoice == choice)
                #expect(c.taskNotesOnDesktop == (choice != .off))
            }
        }

        @Test func testTurningOffKeepsTheLookForNextTime() {
            var c = Config()
            c.deskChoice = .both
            c.deskChoice = .off
            #expect(c.deskView == .both)
            #expect(!c.taskNotesOnDesktop)
        }

        /// Settings saved by an earlier Listy, with what Done did on the desktop's rail still in them.
        @Test func testOldSettingsLoadWithDesktopDefaults() throws {
            let old = Data("{\"taskNotesOnDesktop\":true,\"deskNoteCount\":5,\"deskDoneSpike\":true}".utf8)
            let c = try JSONDecoder().decode(Config.self, from: old)
            #expect(c.deskChoice == .notes)
            #expect(!c.deskAsked)
            #expect(c.deskNoteCount == 5)
            #expect(c.railLook == .kitchen, "the rail looks the way it did")
            #expect(c.tapeWay == .together, "the paper and its tape lift off as one")
            #expect(c.peekKey == .space)
            #expect(c.peekTab)
            #expect(!c.loginItemSet, "open at login is set up once, after the update too")
        }

        @Test func testDesktopSettingsSaveAndLoad() throws {
            var c = Config()
            c.deskChoice = .rail
            c.deskAsked = true
            c.deskNoteCount = 0
            c.railLook = .whites
            c.tapeWay = .left
            c.peekKey = .shiftSpace
            c.peekTab = false
            c.loginItemSet = true
            let data = try JSONEncoder().encode(c)
            let back = try JSONDecoder().decode(Config.self, from: data)
            #expect(back == c)
            #expect(back.deskChoice == .rail)
            #expect(back.railLook == .whites)
            #expect(back.tapeWay == .left)
            #expect(back.peekKey == .shiftSpace)
            #expect(!back.peekTab)
            #expect(back.loginItemSet)
            let text = String(decoding: data, as: UTF8.self)
            #expect(!text.contains("deskDoneSpike"), "a setting that's gone isn't saved again")
        }

        /// What's saved is these words, so they can never change; and one from a newer Listy never costs you the rest.
        @Test func testSavedLooksAndKeysKeepTheirNames() throws {
            let looks = RailLook.allCases.map { $0.rawValue }, keys = PeekKey.allCases.map { $0.rawValue }
            #expect(looks == ["kitchen", "board", "whites", "cafe", "tiles", "pastry", "evening"])
            #expect(TapeWay.allCases.map { $0.rawValue } == ["together", "right", "left"])
            #expect(keys == ["space", "letter", "shiftSpace", "off"])
            for key in PeekKey.allCases {
                var c = Config()
                c.peekKey = key
                let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
                #expect(back.peekKey == key)
            }
            let newer = Data("{\"railLook\":\"marble\",\"tapeWay\":\"up\",\"peekKey\":\"f5\",\"peekTab\":\"left\",\"loginItemSet\":7,\"deskNoteCount\":3}".utf8)
            let c = try JSONDecoder().decode(Config.self, from: newer)
            #expect(c.railLook == .kitchen)
            #expect(c.tapeWay == .together)
            #expect(c.peekKey == .space)
            #expect(c.peekTab)
            #expect(!c.loginItemSet)
            #expect(c.deskNoteCount == 3)
        }

        // MARK: Which tasks go where

        @Test func testStickyNotesAreTheNextSchoolTasksAndAllOfYours() {
            let ids = DeskPick.notes(school + own, config: config(.notes, count: 3)).map(\.id)
            #expect(ids == ["s1", "s2", "s3", "manual:m1", "manual:m2"])
            #expect(DeskPick.rail(school + own, config: config(.notes)).isEmpty)
        }

        @Test func testAllSchoolTasksWhenCountIsZero() {
            #expect(DeskPick.notes(school + own, config: config(.notes, count: 0)).count == 7)
            #expect(DeskPick.notes(school + own, config: config(.notes, count: 99)).count == 7)
        }

        @Test func testRailHoldsEverythingAndNoNotes() {
            #expect(DeskPick.notes(school + own, config: config(.rail)).isEmpty)
            #expect(DeskPick.rail(school + own, config: config(.rail)).count == 7)
        }

        @Test func testRailPlusNotesSplitsSchoolAndYours() {
            #expect(DeskPick.notes(school + own, config: config(.both)).map(\.id) == ["manual:m1", "manual:m2"])
            #expect(DeskPick.rail(school + own, config: config(.both)).map(\.id) == ["s1", "s2", "s3", "s4", "s5"])
        }

        @Test func testOffShowsNothing() {
            #expect(DeskPick.notes(school + own, config: config(.off)).isEmpty)
            #expect(DeskPick.rail(school + own, config: config(.off)).isEmpty)
        }

        @Test func testMixedTaskIsNotYours() {
            var g = school[0]
            g.entries.append(SourceEntry(id: "manual:x", source: .manual, title: "Copy", start: Date()))
            #expect(!DeskPick.isMine(g))
            #expect(DeskPick.isMine(own[0]))
        }

        // MARK: Paper

        @Test func testDueStampsAndInk() {
            let now = Date()
            #expect(PaperDue.stamp(due: now.addingTimeInterval(-60), undated: false, now: now) == "LATE")
            #expect(PaperDue.stamp(due: now.addingTimeInterval(3600), undated: false, now: now) == "RUSH")
            #expect(PaperDue.stamp(due: now.addingTimeInterval(5 * 86_400), undated: false, now: now) == nil)
            #expect(PaperDue.stamp(due: now, undated: true, now: now) == nil)
        }

        @Test func testStationsBecomeRealStickyNoteColors() {
            let paper = Dictionary(uniqueKeysWithValues: StationDef.defaults.map { ($0.id, PostIt.paper(for: $0.color)) })
            #expect(paper["exam"] == PostIt.pink)
            #expect(paper["quiz"] == PostIt.blue)
            #expect(paper["assignment"] == PostIt.canary)
            #expect(paper["discussion"] == PostIt.green)
            #expect(paper["deadline"] == PostIt.canary)
            #expect(paper["other"] == PostIt.lilac)
            #expect(PostIt.paper(for: 0xF7E1CF) == PostIt.orange)
            #expect(PostIt.paper(for: 0xFFFFFF) == PostIt.canary)
            #expect(PostIt.paper(for: 0x000000) == PostIt.canary)
        }

        @Test func testPaperSeedIsStableAndNeverNegative() {
            #expect(PaperTone.seed("url:https://x/1") == PaperTone.seed("url:https://x/1"))
            for key in ["", "a", "manual:demo-waiver", String(repeating: "z", count: 300)] {
                #expect(PaperTone.seed(key) >= 0)
            }
        }

        // MARK: The Undo slip

        /// It comes up by your pointer, always on the screen, and never on top of the spike.
        @Test func testTheUndoSlipKeepsClearOfTheSpike() {
            let screen = NSRect(x: 0, y: 0, width: 1800, height: 1100)
            let spike = NSRect(x: 1584, y: 4, width: 200, height: 282)
            let size = DeskUndo.size
            let usual = DeskUndo.place(size: size, mouse: NSPoint(x: 900, y: 600), screen: screen, spike: spike)
            #expect(usual == NSPoint(x: 900 - size.width / 2, y: 600 - size.height - 18))
            for mouse in [NSPoint(x: 1684, y: 200), NSPoint(x: 1600, y: 90), NSPoint(x: 1799, y: 1), NSPoint(x: 0, y: 1099), NSPoint(x: 3, y: 2)] {
                for s in [nil, spike, spike.offsetBy(dx: -1580, dy: 0)] as [NSRect?] {
                    let r = NSRect(origin: DeskUndo.place(size: size, mouse: mouse, screen: screen, spike: s), size: size)
                    #expect(screen.contains(r), "\(mouse) \(String(describing: s))")
                    if let s { #expect(!r.intersects(s.insetBy(dx: 23, dy: 0)), "\(mouse) \(s)") }
                }
            }
        }

        /// With the rail at the bottom of the screen too: a slip there would lie over the next box you're about to tick.
        @Test func testTheUndoSlipIsNeverUnderYourPointer() {
            let screen = NSRect(x: 0, y: 90, width: 1920, height: 960)
            for x in stride(from: CGFloat(0), through: 1920, by: 60) {
                for y in stride(from: CGFloat(90), through: 1049, by: 7) {
                    let mouse = NSPoint(x: x, y: y)
                    let r = NSRect(origin: DeskUndo.place(size: DeskUndo.size, mouse: mouse, screen: screen, spike: nil), size: DeskUndo.size)
                    #expect(screen.contains(r), "\(mouse)")
                    // (A box is 33 high, and your pointer is somewhere on it.)
                    #expect(r.maxY <= y - 17 || r.minY >= y + 17, "\(mouse) \(r)")
                }
            }
        }

        /// Ticking several lines of the desktop's list: the slip is next to it, not over the line below.
        @Test func testTheUndoSlipStaysOffTheList() {
            let screen = NSRect(x: 0, y: 0, width: 1440, height: 875), size = DeskUndo.size
            func slip(_ list: NSRect, spike: NSRect? = nil) -> NSRect {
                NSRect(origin: DeskUndo.place(size: size, mouse: NSPoint(x: list.minX + 20, y: list.midY), screen: screen, spike: spike, list: list), size: size)
            }
            let left = NSRect(x: 20, y: 300, width: 248, height: 400), right = NSRect(x: 1180, y: 300, width: 248, height: 400)
            #expect(slip(left).minX == left.maxX)
            #expect(slip(right).maxX == right.minX)
            #expect(!slip(left, spike: NSRect(x: 280, y: 420, width: 200, height: 282)).intersects(NSRect(x: 303, y: 420, width: 154, height: 282)))
            for list in [left, right, NSRect(x: 600, y: -300, width: 248, height: 400)] {
                #expect(screen.contains(slip(list)))
                #expect(!slip(list).intersects(list))
            }
        }

        // MARK: Free spots

        @Test func testNewNotesDontStartOnTopOfPaperThatsUp() {
            let up = NSRect(x: 500, y: 500, width: 206, height: 206)
            #expect(NotePanel.covers(up, [up]))
            #expect(NotePanel.covers(up.offsetBy(dx: 100, dy: 60), [up]))
            #expect(!NotePanel.covers(up.offsetBy(dx: 180, dy: 0), [up]), "a little over the edge is fine, like notes put up by hand")
            #expect(!NotePanel.covers(up, []))
        }

        /// A full desktop, and a place at the start that something else was in the way of.
        @Test func testWithNoRoomLeftNotesPileUpButNeverExactlyOnTop() {
            for skipped in [0, 3] {
                var up: [NSPoint] = []
                for i in 0..<30 where i != skipped { up.append(DeskWindows.noteOrigin(index: i)) }
                for _ in 0..<12 {
                    let next = DeskWindows.pileOrigin(among: up)
                    #expect(up.allSatisfy { hypot($0.x - next.x, $0.y - next.y) >= 16 })
                    up.append(next)
                }
            }
        }

        /// A year of tasks as notes: on any screen, all of each paper is on it. (With its ✓ behind the Dock, a note couldn't be
        /// ticked.)
        @Test func testHoweverManyNotesThereAreEachOneIsOnTheScreen() {
            for size in [NSSize(width: 1920, height: 955), NSSize(width: 1440, height: 795), NSSize(width: 1280, height: 700), NSSize(width: 1024, height: 663)] {
                let screen = NSRect(origin: NSPoint(x: 0, y: 90), size: size)
                var up: [NSPoint] = []
                for _ in 0..<200 {
                    let next = DeskWindows.pileOrigin(among: up, on: screen)
                    let paper = NSRect(origin: next, size: DeskWindows.noteWindow).insetBy(dx: DeskWindows.noteInset.width, dy: DeskWindows.noteInset.height)
                    #expect(screen.contains(paper), "note \(up.count + 1) on \(size)")
                    #expect(up.allSatisfy { hypot($0.x - next.x, $0.y - next.y) >= 16 }, "note \(up.count + 1) on \(size)")
                    up.append(next)
                }
            }
        }

        /// scripts/verify-mac.sh counts what's on the desktop, and tells the windows apart by these sizes.
        @Test func testTheMacChecksKnowTheseWindows() {
            let note = DeskWindows.noteWindowFrame(NSRect(origin: .zero, size: DeskWindows.noteWindow)).size
            #expect(note == NSSize(width: 404, height: 412))
            #expect(PrinterLayout.window == NSSize(width: 520, height: 690))
        }

        /// Paper on the desktop hears about every window, and listens only for its own.
        @Test func testAWindowsOwnNotices() {
            func panel() -> NotePanel {
                let p = NotePanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless], backing: .buffered, defer: true)
                p.isReleasedWhenClosed = false
                return p
            }
            let mine = panel(), other = panel()
            let ref = WindowRef()
            let notice = Notification(name: NSWindow.didResignKeyNotification, object: mine)
            #expect(!ref.sent(notice), "it has no window yet")
            ref.window = mine
            #expect(ref.sent(notice))
            #expect(!ref.sent(Notification(name: NSWindow.didResignKeyNotification, object: other)))
        }

        /// What was on a window that's gone can't bring it back.
        @Test func testAWindowThatsGoneStaysGone() {
            let p = NotePanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless], backing: .buffered, defer: true)
            p.isReleasedWhenClosed = false
            let ref = WindowRef()
            ref.window = p
            p.handle = ref
            p.discard()
            #expect(!p.isVisible)
            #expect(ref.window == nil)
        }

        /// The printer is at the top of a tall window. On a lower screen, its paper's room alone isn't enough to find it by.
        @Test func testThePrinterIsInReach() {
            let big = NSRect(x: 0, y: 0, width: 1920, height: 1055), laptop = NSRect(x: 0, y: 70, width: 1512, height: 874)
            let origin = NSPoint(x: 40, y: 361)
            #expect(PrinterLayout.isInReach(origin, screens: [big]))
            #expect(!PrinterLayout.isInReach(origin, screens: [laptop]))
            #expect(PrinterLayout.isInReach(origin, screens: [laptop, big]))
            #expect(PrinterLayout.isInReach(NSPoint(x: 40, y: -300), screens: [big]), "its paper may hang below the screen")
        }

        /// On a busy Mac, Listy hears that you're dragging when the pointer is already further on.
        @Test func testPaperHangsFromWhereYouTookHold() throws {
            func mouse(_ type: NSEvent.EventType, _ at: NSPoint, in p: NotePanel) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: 0, windowNumber: p.windowNumber,
                                                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            }
            let p = NotePanel(contentRect: NSRect(x: 100, y: 200, width: 300, height: 300), styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
            p.isReleasedWhenClosed = false
            #expect(p.tookHold == nil)
            p.sendEvent(try mouse(.leftMouseDown, NSPoint(x: 150, y: 120), in: p))
            #expect(p.tookHold == NSPoint(x: 250, y: 320))

            let c = PaperCarrier(paper: CGSize(width: 150, height: 150), room: CGSize(width: 75, height: 75))
            c.pointer = { NSPoint(x: 281, y: 296) }
            c.grab(window: p, from: p.tookHold)
            c.follow()
            #expect(p.frame.origin == NSPoint(x: 131, y: 176), "it's under your hand, not 31 points behind it")
            #expect(p.tookHold == nil, "it has moved since")
            c.letGo()
            c.stop()

            var start: (mouse: NSPoint, origin: NSPoint)?
            p.setFrameOrigin(NSPoint(x: 100, y: 200))
            let ref = WindowRef()
            ref.window = p
            WindowDrag(window: ref, place: "test").changed(&start)
            #expect(start?.mouse == NSPoint(x: 250, y: 320), "the spike and the printer too")
            p.sendEvent(try mouse(.leftMouseUp, NSPoint(x: 150, y: 120), in: p))
            p.setFrameOrigin(NSPoint(x: 100, y: 200))
            #expect(p.tookHold == nil, "nothing's in your hand any more")
        }

        /// Pull a receipt off the printer quickly and macOS says so in one jump. It comes off where the paper gives, and the
        /// rest of the way it goes along with your hand.
        @Test func testAReceiptPulledFastIsInYourHand() {
            let hold = NSPoint(x: 400, y: 600), gives = PrinterLayout.tearPull
            #expect(PrinterLayout.ripsAt(hold, way: CGSize(width: 0, height: gives + 1), pull: gives + 1).y == 600 - gives, "a slow pull: about where the pointer is")
            let fast = PrinterLayout.ripsAt(hold, way: CGSize(width: 100, height: 170), pull: 200)
            #expect(abs(fast.x - (400 + 100 * gives / 200)) < 0.01 && abs(fast.y - (600 - 170 * gives / 200)) < 0.01, "a fast one: still near where you took hold")

            let p = NotePanel(contentRect: NSRect(x: 300, y: 400, width: 300, height: 300), styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
            p.isReleasedWhenClosed = false
            let c = PaperCarrier(paper: CGSize(width: 210, height: 250), room: CGSize(width: 45, height: 25))
            c.pointer = { NSPoint(x: 500, y: 430) }
            c.grab(window: p, from: fast, jolt: 1)
            c.follow()
            #expect(abs(p.frame.minX - (300 + 500 - fast.x)) < 1.01 && abs(p.frame.minY - (400 + 430 - fast.y)) < 1.01, "it has come along")
            c.letGo()
            c.stop()
        }

        /// "New Note" from Listy's own window: you see what you type, and after that the note hangs on the desktop.
        @Test func testANewNoteIsInFrontWhileYouWrite() {
            let p = NotePanel(contentRect: NSRect(x: 100, y: 200, width: 200, height: 200), styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
            p.isReleasedWhenClosed = false
            p.level = DeskLevel.paper
            p.write()
            #expect(p.level > .normal)
            p.level = DeskLevel.paper
            #expect(p.level > .normal, "hung again meanwhile")
            p.wrote()
            #expect(p.level == DeskLevel.behind)
            p.discard()
        }

        /// `.bubble` and the forms look for the date macOS draws, to give it the keyboard.
        @Test func testADateIsFoundByItsKind() {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: DatePicker("Due", selection: .constant(Date())).datePickerStyle(.field).padding())
            w.contentView?.layoutSubtreeIfNeeded()
            #expect(w.contentView?.firstInside(NSDatePicker.self) != nil)
            w.contentView = nil
        }

        @Test func testAPanelKnowsWhereItsPaperIs() {
            let p = NotePanel(contentRect: NSRect(x: 100, y: 200, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: true)
            p.isReleasedWhenClosed = false
            #expect(p.paper == NSRect(x: 100, y: 200, width: 400, height: 300))
            p.room = NSEdgeInsets(top: 10, left: 20, bottom: 30, right: 40)
            #expect(p.paper == NSRect(x: 120, y: 230, width: 340, height: 260))
        }
    }
}
