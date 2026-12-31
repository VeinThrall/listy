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
                    for name in ["soft", "glass", "rail", "clip", "small"] { #expect(size(name, room) != nil, "\(title): \(name)") }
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
            let green = Self.seen(Theme.accent)
            RoomChange.shared.go(to: .pastry, in: store)
            #expect(store.config.railLook == .pastry)
            #expect(Theme.room?.look == .pastry)
            #expect(Self.seen(Theme.accent) != green)
            #expect(RoomChange.shared.next == nil)
            RoomChange.shared.go(to: .board, in: store)
            #expect(Theme.room?.look == nil)
            #expect(Self.seen(Theme.accent) == green, "the school's colors come back")
        }

        /// What a color comes out as in Light Mode.
        private static func seen(_ color: Color) -> [Int] {
            var parts: [Int] = []
            NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
                guard let c = NSColor(color).usingColorSpace(.sRGB) else { return }
                parts = [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
            }
            return parts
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

        /// The quick bar and the menu bar's ticket hang at the top of a window of their own. A room's rail reaches over its bar,
        /// and it isn't cut off there.
        @Test func testARoomsRailIsWholeAtTheTopOfAWindow() {
            func tall(_ look: RailLook) -> CGFloat {
                let paper = HungPaper(clips: 20, under: 14) { Color.clear.frame(width: 200, height: 100) }
                return NSHostingView(rootView: paper.environment(\.railLook, look)).fittingSize.height
            }
            let kitchen = tall(.kitchen)
            Self.withPictures {
                for room in Self.rooms {
                    #expect(abs(tall(room.look) - kitchen - room.over) < 0.6, "\(room.look.title) keeps room for it")
                    guard let rail = RoomArt.read("rail", room.look) else {
                        Issue.record("\(room.look.title) has no rail")
                        continue
                    }
                    // (Painted at twice its size.)
                    let reach = RoomRail.line - room.line - CGFloat(Self.firstRow(rail)) / 2
                    #expect(reach <= room.over && reach > room.over - 2, "\(room.look.title): as much as its picture needs, \(reach)")
                }
            }
        }

        /// The first row of a picture with something in it (more than a soft shadow).
        nonisolated private static func firstRow(_ picture: CGImage) -> Int {
            let w = picture.width, h = picture.height
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            bytes.withUnsafeMutableBytes { room in
                guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                      let c = CGContext(data: room.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
                c.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
            return (0..<h).first { y in (0..<w).contains { bytes[(y * w + $0) * 4 + 3] > 64 } } ?? h
        }

        /// Wherever a pane stands on the wall, and however light it is there, the words on it can be read.
        @Test func testEveryWordCanBeReadThroughTheGlass() {
            let was = Theme.room
            defer { Theme.room = was }
            Self.withPictures {
                for room in Self.rooms {
                    Theme.room = room
                    let words: [(String, Color)] = [("quiet", Theme.quiet), ("ink", Theme.ink), ("late", Theme.late), ("second", Theme.second)]
                    for light in room.night ? [RoomLight.day, .low] : [.day, .lamp, .late] {
                        guard let behind = RoomArt.picture("glass", room.look, light) else {
                            Issue.record("\(room.look.title) has nothing to see through its glass")
                            continue
                        }
                        let dark = room.night || light != .day
                        let glass = Self.parts(Color.adaptive(room.glass), dark: dark), clear = dark ? Room.clear.1 : Room.clear.0
                        let panes = Self.spots(behind).map { spot in zip(spot, glass).map { $0 * (1 - clear) + $1 * clear } }
                        #expect(panes.count > 1000)
                        for (name, word) in words {
                            let ink = Self.bright(Self.parts(word, dark: dark))
                            let worst = panes.map { pane -> Double in
                                let under = Self.bright(pane)
                                return (max(ink, under) + 0.05) / (min(ink, under) + 0.05)
                            }.min() ?? 0
                            #expect(worst >= 4.5, "\(name) in \(room.look.title), \(light)")
                        }
                    }
                }
            }
        }

        /// A color's red, green and blue, from 0 to 1.
        private static func parts(_ color: Color, dark: Bool) -> [Double] {
            var parts: [Double] = []
            NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
                guard let c = NSColor(color).usingColorSpace(.sRGB) else { return }
                parts = [Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)]
            }
            return parts
        }

        /// How bright a color looks, from 0 to 1.
        nonisolated private static func bright(_ parts: [Double]) -> Double {
            let lit = parts.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return lit.count == 3 ? 0.2126 * lit[0] + 0.7152 * lit[1] + 0.0722 * lit[2] : 0
        }

        /// A picture's colors, spot by spot.
        nonisolated private static func spots(_ picture: CGImage) -> [[Double]] {
            let w = 48, h = 29
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            bytes.withUnsafeMutableBytes { room in
                guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                      let c = CGContext(data: room.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
                c.interpolationQuality = .high
                c.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
            return stride(from: 0, to: bytes.count, by: 4).map { i in (0..<3).map { Double(bytes[i + $0]) / 255 } }
        }

        /// Dark Mode is dusk with a lamp on: the wall is brightest under it, and what isn't a wall or a rail stays as it was.
        @Test func testALampIsOnInDarkMode() {
            #expect(RoomLight(.cafe, .light) == .day)
            #expect(RoomLight(.cafe, .dark) == .lamp)
            #expect(RoomLight(.cafe, .dark, black: true) == .late)
            #expect(RoomLight(.evening, .dark) == .day, "it was painted by lamplight")
            #expect(RoomLight(.evening, .dark, black: true) == .low)
            Self.withPictures {
                guard let day = RoomArt.read("soft", .cafe), let clip = RoomArt.read("clip", .cafe) else {
                    Issue.record("no pictures")
                    return
                }
                #expect(RoomLight.day.on(day, "soft") === day)
                #expect(RoomLight.lamp.on(clip, "clip") === clip)
                let lamp = RoomLight.lamp.on(day, "soft"), late = RoomLight.late.on(day, "soft")
                #expect(lamp.width == day.width && lamp.height == day.height)
                /// How bright it is there, from the picture's top left corner.
                func at(_ p: CGImage, _ x: Int, _ y: Int) -> Double { Self.bright(Self.spots(p)[y * 48 + x]) }
                for p in [lamp, late] {
                    #expect(at(p, 34, 10) > 2 * at(p, 1, 27), "under the lamp and in the far corner")
                    #expect(at(p, 34, 10) < at(day, 34, 10))
                }
                #expect(at(late, 34, 10) < at(lamp, 34, 10))
                // The air around a rail stays air.
                guard let rail = RoomArt.read("rail", .cafe) else { return }
                let lit = RoomLight.lamp.on(rail, "rail")
                #expect(lit.width == rail.width)
                #expect(lit.alphaInfo != .none && lit.alphaInfo != .noneSkipFirst)
            }
        }

        @Test func testEveryTicketCanBeRead() {
            let page = PagesTests()
            for room in Self.rooms {
                let style = room.look.ticket
                // By daylight and by lamplight.
                for light in room.night ? [RoomLight.day, .low] : [.day, .lamp, .late] {
                    for hex in [room.paper.0, room.paper.1].map(light.on) {
                        let paper = Color(hex: hex)
                        #expect(page.contrast(style.print, paper, dark: false) >= 7, "\(room.look.title), \(light)")
                        #expect(page.contrast(style.pen, paper, dark: false) >= 4.5, "\(room.look.title), \(light)")
                        // Small print is a little lighter, and never too light.
                        let small = Color(hex: PaperTone.mix(hex, toward: room.print, style.faint(0.5)))
                        #expect(page.contrast(small, paper, dark: false) >= 4.5, "\(room.look.title), \(light)")
                    }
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

        /// What stands on the counter, with the list of done tickets it has on the Tasks page.
        private struct Counter: View {
            let room: Room
            @EnvironmentObject private var completions: CompletionStore
            var body: some View { RoomDone(room: room, slips: completions.spike, onEmptied: { completions.burnSpike($0) }) }
        }

        /// Tickets that are done while the coffee is being made aren't in it: they're in the jar after that. And with seven of
        /// them, coffee is made again.
        @Test func testTicketsDoneMeanwhileComeAfterwards() async throws {
            let hunt = DeskHuntTests()
            let desk = try DeskHuntTests.Desk(.off)
            defer { desk.clear() }
            let jar = try #require(Self.rooms.first { $0.done == .jar })
            desk.done.loadDemoSpike(hunt.slips(CompletionStore.spikeHolds))
            let (panel, _) = desk.show(size: RoomDone.size) { _ in Counter(room: jar) }
            defer {
                panel.orderOut(nil)
                panel.contentView = nil
            }
            // (It begins after 1.1 seconds, and the jar is empty 3.75 after that.)
            await hunt.wait(2.6)
            #expect(desk.done.spike.count == CompletionStore.spikeHolds, "it's still being made")
            let late = (0..<CompletionStore.spikeHolds).map { "late\($0)" }
            for id in late { desk.done.spikeReceipt(id: id, title: "Late") }
            let made = await hunt.soon { !desk.done.spike.contains { $0.id == "old0" } }
            #expect(made)
            #expect(desk.done.spike.map(\.id) == late)
            let again = await hunt.soon(16) { desk.done.spike.isEmpty }
            #expect(again)
        }
    }
}
