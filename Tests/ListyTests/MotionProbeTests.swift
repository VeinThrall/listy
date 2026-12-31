import AppKit
import SwiftUI
import Testing
@testable import Listy

// (For finding out only: which way of looking at a view in a test makes macOS go through its motions.)
extension ListyUnitTests {
    @MainActor
    struct MotionProbe {
        @Test func testWhichWayMoves() {
            _ = NSApplication.shared
            let policy = NSApp.activationPolicy()
            print("PROBE before: policy \(policy.rawValue), running \(NSApp.isRunning), screens \(NSScreen.screens.count)")
            for way in ["layout", "fitting", "hit", "cache", "display", "desk", "accessory", "launched"] {
                let seen = Probe()
                let shown = way == "accessory" || way == "launched"
                if shown { print("PROBE \(way): may be an app: \(NSApp.setActivationPolicy(.accessory))") }
                if way == "launched" { NSApp.finishLaunching() }
                let w = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 160, height: 60), styleMask: [.borderless], backing: .buffered, defer: !shown)
                w.isReleasedWhenClosed = false
                let view = Climbing(seen: seen, animation: .fire(0.5))
                let host: NSView = way == "desk" ? DeskHosting(rootView: view) : NSHostingView(rootView: view)
                w.contentView = host
                if shown { w.orderFrontRegardless() }
                func turn() {
                    host.needsLayout = true
                    host.layoutSubtreeIfNeeded()
                    switch way {
                    case "fitting": _ = host.fittingSize
                    case "hit", "desk": _ = host.hitTest(NSPoint(x: 20, y: 20))
                    case "cache": if let r = host.bitmapImageRepForCachingDisplay(in: host.bounds) { host.cacheDisplay(in: host.bounds, to: r) }
                    case "display": host.needsDisplay = true; w.displayIfNeeded()
                    default: break
                    }
                    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                }
                for _ in 0..<30 { turn() }
                let before = seen.all.count, bodies = seen.bodies
                seen.climbs = true
                for _ in 0..<100 { turn() }
                print("PROBE \(way): before \(before) (\(bodies) bodies), after \(seen.all.count) (\(seen.bodies) bodies), last \(seen.all.last ?? -1), on screen \(w.isVisible) \(w.occlusionState.contains(.visible))")
                w.orderOut(nil)
                w.contentView = nil
            }
            print("PROBE back: \(NSApp.setActivationPolicy(policy)), policy \(NSApp.activationPolicy().rawValue)")
        }
    }
}

private final class Probe: ObservableObject {
    @Published var climbs = false
    var all: [CGFloat] = []
    var bodies = 0
}

private struct Climbing: View {
    @ObservedObject var seen: Probe
    let animation: Animation

    var body: some View {
        let _ = seen.bodies += 1
        Color.red
            .modifier(Climb(progress: seen.climbs ? 1 : 0, seen: seen))
            .animation(animation, value: seen.climbs)
    }
}

private struct Climb: ViewModifier, Animatable {
    var progress: CGFloat
    let seen: Probe

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let _ = seen.all.append(progress)
        content.opacity(0.5 + progress / 2)
    }
}
