import AppKit
import Foundation
import Testing
import SwiftUI
@testable import Listy

extension ListyUnitTests {
    /// Burning paper: the edge climbs from the bottom, ragged and different for every note, and leaves nothing behind.
    @MainActor
    struct BurnTests {
        let ticket = CGRect(x: 0, y: 0, width: 220, height: 228)
        let slip = CGRect(x: 0, y: 0, width: 122, height: 66)
        /// Seven slips on the spike.
        let pile = CGRect(x: 0, y: 0, width: 122, height: 114)

        func edge(_ p: CGFloat, seed: Int = 42, slant: CGFloat = 0, in r: CGRect) -> [CGFloat] {
            let g = BurnGeometry(progress: p, seed: seed, slant: slant, rect: r)
            return (0...40).map { g.y(CGFloat($0) / 40) }
        }

        @Test func testNothingIsBurntAtTheStartAndEverythingAtTheEnd() {
            for r in [ticket, slip, pile] {
                for slant in [-1, 0, 0.55, 1] as [CGFloat] {
                    for seed in [0, 7, 12_345, 999_999] {
                        #expect(edge(0, seed: seed, slant: slant, in: r).allSatisfy { $0 >= r.maxY - 0.001 }, "start \(r.size) \(slant) \(seed)")
                        #expect(edge(1, seed: seed, slant: slant, in: r).allSatisfy { $0 <= r.minY + 0.001 }, "end \(r.size) \(slant) \(seed)")
                    }
                }
            }
        }

        @Test func testTheFireClimbs() {
            for r in [ticket, slip, pile] {
                var last = CGFloat.infinity
                for step in 0...10 {
                    let ys = edge(CGFloat(step) / 10, in: r)
                    let mean = ys.reduce(0, +) / CGFloat(ys.count)
                    #expect(mean < last, "at \(step)")
                    last = mean
                }
            }
        }

        @Test func testTheEdgeIsRaggedAndDifferentForEachPaper() {
            let a = edge(0.5, seed: 1, in: ticket)
            let b = edge(0.5, seed: 2, in: ticket)
            #expect(a == edge(0.5, seed: 1, in: ticket), "the same paper burns the same way")
            #expect(a != b)
            let spread = (a.max() ?? 0) - (a.min() ?? 0)
            #expect(spread > 6, "not a straight line")
            #expect(spread < 80)
        }

        @Test func testTheNoiseStaysInRange() {
            for i in 0..<400 {
                let t = CGFloat(i) / 400
                let e = BurnNoise.edge(t, CGFloat(i % 7) * 0.4, seed: i)
                #expect((-1...1).contains(e))
                let k = BurnNoise.thickness(t, seed: i)
                #expect((0.55...1.45).contains(k))
                #expect((0...1).contains(BurnNoise.unit(i, 3)))
            }
        }

        @Test func testWhatIsLeftShrinksFromTheBottom() {
            let mid = CGPoint(x: ticket.midX, y: ticket.minY + 5)
            let bottom = CGPoint(x: ticket.midX, y: ticket.maxY - 5)
            let early = BurnFront(progress: 0.1, seed: 5).path(in: ticket)
            #expect(early.contains(mid))
            let late = BurnFront(progress: 0.85, seed: 5).path(in: ticket)
            #expect(late.contains(CGPoint(x: ticket.midX, y: ticket.minY - 20)), "above the paper stays (its clip and shadow)")
            #expect(!late.contains(bottom), "the bottom has burnt away")
            #expect(BurnFront(progress: 1, seed: 5).path(in: ticket).isEmpty)
        }

        @Test func testTheCharAndRimSitOnTheEdge() {
            let band = BurnBand(progress: 0.5, seed: 9, from: 0, to: 8).path(in: ticket)
            #expect(!band.isEmpty)
            let box = band.boundingRect
            #expect(box.width > ticket.width)
            #expect(box.height > 4)
            #expect(BurnBand(progress: 0.5, seed: 9, from: 5, to: 5).path(in: ticket).isEmpty)
            #expect(!BurnEdge(progress: 0.5, seed: 9).path(in: ticket).isEmpty)
            #expect(BurnEdge(progress: 1, seed: 9).path(in: ticket).isEmpty)
        }

        /// Flames, light, smoke and sparks are drawn once. None of them is cut off at the edge of its picture.
        @Test func testTheFiresPicturesAreWhole() throws {
            for tall in [3, 12, 15.9, 20, 27, 36, 45] as [CGFloat] {
                let near = FirePicture.size(for: tall)
                #expect(FirePicture.flames.contains(near))
                #expect(FirePicture.flames.allSatisfy { abs(log($0 / tall)) >= abs(log(near / tall)) - 0.05 }, "\(tall) is drawn as \(near)")
            }
            var all: [(String, CGImage?)] = FirePicture.flames.map { ("flame \($0)", FirePicture.flame($0, 2)) }
            all += [("light", FirePicture.glow(128, sheets: 1)), ("light of a pile", FirePicture.glow(128, sheets: 6)), ("smoke", FirePicture.smokePuff),
                    ("spark", FirePicture.spark(hot: true, 2)), ("ember", FirePicture.spark(hot: false, 2))]
            for (name, picture) in all {
                let p = try #require(picture, "\(name)")
                let (middle, edge) = try #require(Self.opacities(p), "\(name)")
                #expect(middle > 0.2, "\(name): \(middle) in the middle")
                #expect(edge < 0.02, "\(name): \(edge) at its edge")
            }
        }

        /// How opaque a picture is in the middle, and at most along its edge.
        private static func opacities(_ p: CGImage) -> (CGFloat, CGFloat)? {
            let w = p.width, h = p.height
            var bytes = [UInt8](repeating: 0, count: w * h)
            guard let c = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                    bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return nil }
            c.draw(p, in: CGRect(x: 0, y: 0, width: w, height: h))
            let across = (0..<w).flatMap { [bytes[$0], bytes[(h - 1) * w + $0]] }, down = (0..<h).flatMap { [bytes[$0 * w], bytes[$0 * w + w - 1]] }
            return (CGFloat(bytes[h / 2 * w + w / 2]) / 255, CGFloat((across + down).max() ?? 0) / 255)
        }

        /// A high pile takes longer than one paper. It catches right away as well, and in the end all of it has burned.
        @Test func testAPileBurnsFromBottomToTop() {
            for sheets in 1...CompletionStore.spikeHolds {
                let way = (0...100).map { SpikeView.climbed(CGFloat($0) / 100, sheets: sheets) }
                #expect(way.first == 0 && way.last == 1, "\(sheets) papers")
                #expect(way == way.sorted(), "\(sheets) papers: it never goes back down")
                #expect(way[1] > 0.01, "\(sheets) papers: \(way[1]) at the start")
            }
            #expect(SpikeView.climbed(0.5, sheets: 7) < SpikeView.climbed(0.5, sheets: 1))
        }

        /// However fast the screen is, fire moves on thirty times a second, and it gets to the end.
        @Test func testFireMovesOnThirtyTimesASecond() {
            let seen = climbing(.fire(1))
            #expect(seen.all.last == 1)
            #expect(seen.all.count <= 33, "\(seen.all.count) in a second")
            #expect(seen.all == seen.all.sorted())
        }

        /// A spring that's told to be over ends where it was going.
        @Test func testASpringIsOverWhenItsTold() {
            // (By itself this one goes on for more than four seconds.)
            let seen = climbing(.interpolatingSpring(stiffness: 900, damping: 3).over(after: 1))
            #expect(seen.took < 3)
            #expect(seen.all.last == 1)
            #expect(seen.all.contains { $0 > 1.05 }, "it swings until then")
        }

        /// Everything something in a window goes through on its way from 0 to 1. Then it's at rest.
        private func climbing(_ animation: Animation) -> Steps {
            _ = NSApplication.shared
            let seen = Steps()
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 160, height: 60), styleMask: [.borderless], backing: .buffered, defer: true)
            w.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: Climbs(seen: seen, animation: animation))
            w.contentView = host
            defer { w.contentView = nil }
            // (The window isn't on the screen, so macOS has to be told each time that it's time for the next picture.)
            func soon(_ seconds: Double = 6, _ done: () -> Bool) {
                let end = Date().addingTimeInterval(seconds)
                while Date() < end, !done() {
                    host.needsLayout = true
                    host.layoutSubtreeIfNeeded()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.008))
                }
            }
            soon { seen.all.last == 0 }
            #expect(seen.all.last == 0, "it's there, and hasn't moved yet")
            seen.all = []
            seen.climbs = true
            let began = Date()
            soon { seen.all.last == 1 }
            seen.took = Date().timeIntervalSince(began)
            let drawn = seen.all.count
            soon(0.5) { false }
            #expect(seen.all.count == drawn, "it's at rest")
            return seen
        }

        /// A done note catches, burns and is gone, and only then leaves your lists. None of it keeps you waiting.
        @Test func testADoneNoteIsGoneInTwoSeconds() {
            #expect(NoteFire.catches > 0)
            #expect(NoteFire.all >= NoteFire.catches + NoteFire.seconds, "all of it has burned by then")
            #expect(NoteFire.all < 2.5)
            #expect(!EnvironmentValues().onFire, "paper isn't on fire until it is")
        }

        @Test func testPrintingOpensAcrossAndFeedingOpensDown() {
            let r = CGRect(x: 0, y: 0, width: 100, height: 20)
            let half = RevealShape(progress: 0.5, across: true).path(in: r).boundingRect
            #expect(abs((half.maxX) - (50)) <= 0.01, "half the line has printed")
            let down = RevealShape(progress: 0.25, across: false).path(in: r).boundingRect
            #expect(abs((down.maxY) - (5)) <= 0.01, "a quarter has fed out")
            let open = RevealShape(progress: 1).path(in: r).boundingRect
            #expect(open.contains(r.insetBy(dx: -40, dy: -40)), "fully open, shadows aren't cut")
        }

        @MainActor
        @Test func testABurntReceiptIsGone() throws {
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("listy-burn-receipt-\(UUID().uuidString)")
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let before = Storage.demoFolder
            Storage.demoFolder = dir
            defer {
                Storage.demoFolder = before
                try? fm.removeItem(at: dir)
            }
            let store = ReceiptStore()
            store.log("workout", minutes: 60)
            let r = try #require(store.tear(left: 10, top: 10))
            store.burn(r.id)
            #expect(store.book.loose.isEmpty)
            #expect(ReceiptStore().book.loose.isEmpty, "gone from the saved file too")
            store.burn(r.id)
            #expect(store.book.loose.isEmpty, "burning twice is harmless")
        }
    }
}

/// How far a fire had come each time it was drawn.
@MainActor
private final class Steps: ObservableObject {
    @Published var climbs = false
    var all: [CGFloat] = []
    /// The seconds until it was there.
    var took = 0.0

    func now(_ step: CGFloat) {
        if step != all.last { all.append(step) }
    }
}

private struct Climbs: View {
    @ObservedObject var seen: Steps
    let animation: Animation

    var body: some View {
        // (Something to see: what's clear all over, macOS doesn't even begin to draw.)
        Color.red
            .modifier(Step(progress: seen.climbs ? 1 : 0, seen: seen))
            .animation(animation, value: seen.climbs)
    }
}

private struct Step: ViewModifier, Animatable {
    var progress: CGFloat
    let seen: Steps

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let _ = seen.now(progress)
        content.opacity(0.5 + progress / 2)
    }
}
