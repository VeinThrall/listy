// question yes|no [SECONDS]: presses Allow Full Access or Don't Allow in macOS's own question about the calendars, once it's
// there. By its name if it can be found, else by its place in the window. Says what it did. (Only on GitHub's Macs.)
import AppKit
import ApplicationServices

let yes = CommandLine.arguments[1] == "yes", until = Date().addingTimeInterval(Double(CommandLine.arguments.dropFirst(2).first ?? "") ?? 15)
struct Window { let id: Int, pid: pid_t, owner: String, frame: CGRect }
/// The question is a small window in the middle, of none of the apps that are always there.
func question() -> Window? {
    let others = ["Listy", "Dock", "Window Server", "Finder", "Control Center", "Control Centre", "Spotlight", "Notification Center", "loginwindow"]
    for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] {
        guard let owner = w[kCGWindowOwnerName as String] as? String, !others.contains(owner), let pid = w[kCGWindowOwnerPID as String] as? Int32,
              let id = w[kCGWindowNumber as String] as? Int, let b = w[kCGWindowBounds as String] as? [String: Any],
              let f = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
        if (200...460).contains(f.width), (150...460).contains(f.height) { return Window(id: id, pid: pid, owner: owner, frame: f) }
    }
    return nil
}
func get(_ e: AXUIElement, _ name: String) -> AnyObject? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
}
func button(in e: AXUIElement, _ depth: Int = 0) -> AXUIElement? {
    if get(e, kAXRoleAttribute) as? String == kAXButtonRole {
        let name = ((get(e, kAXTitleAttribute) as? String ?? "") + (get(e, kAXDescriptionAttribute) as? String ?? "")).replacingOccurrences(of: "’", with: "'")
        if yes ? name.contains("Full Access") || name == "Allow" : name.contains("Don't Allow") { return e }
    }
    guard depth < 12 else { return nil }
    for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if let b = button(in: c, depth + 1) { return b } }
    return nil
}
func gone(_ w: Window) -> Bool {
    for _ in 0..<15 { if question()?.id != w.id { return true }; usleep(200_000) }
    return false
}
func click(_ p: CGPoint) {
    for t in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(120_000)
    }
}
while Date() < until {
    guard let w = question() else { usleep(250_000); continue }
    usleep(900_000)   // (It doesn't take a press in its first moment.)
    print("the question is \(w.owner)'s, \(w.frame)")
    if let b = button(in: AXUIElementCreateApplication(w.pid)) {
        print("pressed: \(AXUIElementPerformAction(b, kAXPressAction as CFString).rawValue)")
        if gone(w) { print("answered by name"); exit(0) }
    }
    click(CGPoint(x: w.frame.midX, y: w.frame.minY + w.frame.height * (yes ? 0.75 : 0.88)))
    if gone(w) { print("answered by place"); exit(0) }
    print("it's still there"); exit(1)
}
print("no question came"); exit(1)
