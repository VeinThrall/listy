// The plainest right-click menu there is, on paper like Listy's, with nothing of Listy's or SwiftUI's in it. It says when its menu opens and
// closes, and which program is in front.
import AppKit
func say(_ s: String) { let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; print(f.string(from: Date()), s); fflush(stdout) }
final class Paper: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ r: NSRect) { NSColor.orange.setFill(); r.fill() }
    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu(), inside = NSMenu()
        for i in 1...4 { m.addItem(withTitle: "Item \(i)", action: nil, keyEquivalent: ""); inside.addItem(withTitle: "Inside \(i)", action: #selector(picked), keyEquivalent: "").target = self }
        m.addItem(withTitle: "More", action: nil, keyEquivalent: "").submenu = inside
        return m
    }
    @objc func picked() { say("picked") }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let p = NSPanel(contentRect: NSRect(x: 300, y: 400, width: 260, height: 170), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
p.title = "Paper"; p.hidesOnDeactivate = false; p.contentView = Paper(); p.orderFrontRegardless()
for (n, w) in [(NSMenu.didBeginTrackingNotification, "opens"), (NSMenu.didEndTrackingNotification, "closes"), (NSApplication.didBecomeActiveNotification, "active"), (NSApplication.didResignActiveNotification, "not active")] {
    NotificationCenter.default.addObserver(forName: n, object: nil, queue: nil) { _ in say(w) }
}
NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil) { n in
    say("in front: " + ((n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.localizedName ?? "?"))
}
app.run()
