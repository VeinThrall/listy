import AppKit
import CoreText
import SwiftUI
import Testing
@testable import Listy

extension ListyUnitTests {
    /// The four rooms your tasks can hang in: their pictures, their letters, their colors, and when one is on.
    @MainActor
    struct RoomTests {
        static let folder = HouseRulesTests.root.appendingPathComponent("Support/Rooms", isDirectory: true)
        static let rooms: [Room] = RailLook.rooms.compactMap { $0.room }

        /// Runs something with the rooms' real pictures at hand. (They're in the app, not in its tests.)
        static func withPictures(_ work: () throws -> Void) rethrows {
            let before = RoomArt.folder
            RoomArt.folder = folder
            RoomArt.keepOnly(nil)
            defer {
                RoomArt.folder = before
                RoomArt.keepOnly(nil)
            }
            try work()
        }

        /// How big a picture is on the screen. (They're all painted at twice that.)
        func size(_ name: String, _ room: Room) -> CGSize? {
            guard let p = RoomArt.read(name, room.look) else { return nil }
            return CGSize(width: CGFloat(p.width) / 2, height: CGFloat(p.height) / 2)
        }

        // MARK: What comes with the app

        @Test func testEveryRoomHasItsPictures() {
            #expect(Self.rooms.count == 4)
            Self.withPictures {
                for room in Self.rooms {
                    let title = room.look.title
                    #expect(size("wall", room) == RoomWall.size, "\(title)")
                    for name in ["soft", "rail", "clip", "small"] { #expect(size(name, room) != nil, "\(title): \(name)") }
                    // Where done tickets go, with none to seven in it, and what it ends as.
                    var done: [String] = []
                    switch room.done {
                    case .spike: break
                    case .jar, .box: done = (0...CompletionStore.spikeHolds).map { "done\($0)" } + ["shut"]
                    case .card: done = ["done0"]
                    }
                    for name in done { #expect(size(name, room) == RoomDone.size, "\(title): \(name)") }
                    if room.treats {
                        for kind in Treats.kinds { #expect(size("t-" + kind, room) != nil, "\(title): \(kind)") }
                    }
                }
            }
        }

        /// They make the app bigger, so not without a look at how much.
        @Test func testTheRoomsStaySmall() throws {
            let files = try #require(FileManager.default.enumerator(at: Self.folder, includingPropertiesForKeys: [.fileSizeKey]))
            var bytes = 0
            for case let f as URL in files { bytes += try f.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 }
            #expect(bytes > 1_000_000)
            #expect(bytes < 3_000_000, "\(bytes) bytes")
        }

        @Test func testEveryRoomHasItsLetters() throws {
            let fonts = Self.folder.appendingPathComponent("Fonts", isDirectory: true)
            let files = try FileManager.default.contentsOfDirectory(at: fonts, includingPropertiesForKeys: nil)
            var names: Set<String> = []
            for f in files where f.pathExtension == "ttf" {
                let found = CTFontManagerCreateFontDescriptorsFromURL(f as CFURL) as? [CTFontDescriptor] ?? []
                for d in found {
                    if let name = CTFontDescriptorCopyAttribute(d, kCTFontNameAttribute) as? String { names.insert(name) }
                }
            }
            for room in Self.rooms {
                #expect(names.contains(room.letters.regular), "\(room.letters.regular)")
                #expect(names.contains(room.letters.strong), "\(room.letters.strong)")
            }
            // Each comes with its licence, and says who made it.
            let licences = files.filter { $0.lastPathComponent.hasSuffix("LICENSE.txt") }
            #expect(licences.count == Self.rooms.count)
            for f in licences {
                let text = try String(contentsOf: f, encoding: .utf8)
                #expect(text.contains("SIL OPEN FONT LICENSE Version 1.1"), "\(f.lastPathComponent)")
            }
            #expect(About.credits.string.contains("Fraunces"))
        }

        // MARK: When one is on

        @Test func testARoomNeedsARail() {
            var c = Config()
            c.paper = .rail
            #expect(c.room?.look == nil)
            #expect(!c.hasBackdrop)
            c.railLook = .cafe
            #expect(c.room?.look == .cafe)
            #expect(c.hasBackdrop, "its wall is behind the pages")
            c.taskNotesOnDesktop = false
            c.paper = .notes
            #expect(c.room?.look == nil, "sticky notes only: there's no rail to hang in it")
            #expect(!c.hasBackdrop)
        }

        @Test func testItsAlwaysEveningInTheEveningCafe() {
            var c = Config()
            c.paper = .rail
            for look in RailLook.allCases {
                c.railLook = look
                c.appearance = .light
                #expect(c.scheme == (look == .evening ? .dark : .light), "\(look.title)")
                c.appearance = .black
                #expect(c.scheme == .dark, "\(look.title)")
            }
        }

        /// What doesn't watch the colors is drawn again when this changes.
        @Test func testEveryChangeOfColorsShows() {
            var c = Config()
            c.paper = .rail
            var ids: [String] = []
            for look in RailLook.allCases {
                c.railLook = look
                ids.append(c.colorsID)
            }
            #expect(Set(ids).count == 5, "the three rails have the school's colors, and each room its own")
            let dlsu = c.colorsID
            c.school = .up
            #expect(c.colorsID != dlsu)
        }

        @Test func testALookGoesOnAtOnceWithNoWindowToSeeItIn() {
            var c = Config()
            c.paper = .rail
            let store = ConfigStore(demo: true, initial: c)
            defer { store.config.railLook = .kitchen }
            let green = Theme.accent
            RoomChange.shared.go(to: .pastry, in: store)
            #expect(store.config.railLook == .pastry)
            #expect(Theme.room?.look == .pastry)
            #expect(Theme.accent != green)
            #expect(RoomChange.shared.next == nil)
            RoomChange.shared.go(to: .board, in: store)
            #expect(Theme.room?.look == nil)
            #expect(Theme.accent == green, "the school's colors come back")
        }

        @Test func testOnlyTheRoomYouAreInIsKept() {
            Self.withPictures {
                let clip = RoomArt.picture("clip", .cafe)
                #expect(clip != nil)
                #expect(clip === RoomArt.picture("clip", .cafe), "read once")
                RoomArt.keepOnly(.cafe)
                #expect(clip === RoomArt.picture("clip", .cafe))
                RoomArt.keepOnly(.tiles)
                #expect(clip !== RoomArt.picture("clip", .cafe), "let go of, and read again")
            }
        }

        // MARK: How it looks

        @Test func testTheWallFillsEveryWindow() {
            for window in [CGSize(width: 900, height: 680), CGSize(width: 1440, height: 860), CGSize(width: 2560, height: 1300), CGSize(width: 1000, height: 1500)] {
                let k = RoomWall.scale(window)
                #expect(k >= 1)
                #expect(RoomWall.size.width * k >= window.width - 0.01 && RoomWall.size.height * k >= window.height - 0.01, "\(window)")
            }
        }

        @Test func testEveryTicketCanBeRead() {
            let page = PagesTests()
            for room in Self.rooms {
                let style = room.look.ticket
                for hex in [room.paper.0, room.paper.1] {
                    let paper = Color(hex: hex)
                    #expect(page.contrast(style.print, paper, dark: false) >= 7, "\(room.look.title)")
                    #expect(page.contrast(style.pen, paper, dark: false) >= 4.5, "\(room.look.title)")
                    // Small print is a little lighter, and never too light.
                    let small = Color(hex: PaperTone.mix(hex, toward: room.print, style.faint(0.5)))
                    #expect(page.contrast(small, paper, dark: false) >= 4.5, "\(room.look.title)")
                }
            }
        }

        /// The room's loud color on a ticket is only for what can't wait.
        @Test func testOnlyWhatCantWaitIsLoud() {
            let now = Date()
            for room in Self.rooms {
                let style = room.look.ticket
                #expect(style.countdown(due: now.addingTimeInterval(-3600), undated: false, now: now) == style.pen, "late")
                #expect(style.countdown(due: now.addingTimeInterval(3600), undated: false, now: now) == style.pen, "within a day")
                #expect(style.countdown(due: now.addingTimeInterval(3 * 86_400), undated: false, now: now) == style.print)
                #expect(style.countdown(due: now, undated: true, now: now) == style.print)
            }
        }

        @Test func testEveryStationHasItsPastry() {
            for s in StationDef.defaults { #expect(Treats.kind(s.id) == s.id) }
            // One you made yourself: one of them too, and always the same.
            #expect(Treats.kinds.contains(Treats.kind("lab-reports")))
            #expect(Treats.kind("lab-reports") == Treats.kind("lab-reports"))
        }

        /// A done ticket goes in where the jar, the box or the card stands, and that turns see-through for a ticket behind it.
        @Test func testDoneTicketsGoIntoWhatStandsThere() {
            let page = CGSize(width: 960, height: 620)
            for room in Self.rooms {
                let spot = SpikeAside.papers(on: page, in: room)
                #expect(CGRect(origin: .zero, size: page).contains(spot), "\(room.look.title)")
                if room.done == .spike {
                    #expect(spot == SpikeAside.papers(on: page))
                } else {
                    let into = RoomDone.opening(room)
                    #expect(spot.contains(CGPoint(x: page.width - into.width, y: page.height - into.height)), "\(room.look.title)")
                    #expect(room.tall < RoomDone.size.height, "\(room.look.title)")
                }
            }
        }
    }
}
