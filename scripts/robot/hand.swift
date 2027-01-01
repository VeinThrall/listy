// A pretend hand for GitHub's Macs: finds what's on Listy's screen the way VoiceOver does, and clicks, drags and types with
// real events. scripts/robot/try.sh uses it to try everything a person can do in Listy.
//
//   hand tree                       what's on the screen, one line each: role, frame, names
//   hand find NAME                  its frame
//   hand wait NAME [SECONDS]        until it's there          hand gone NAME [SECONDS]   until it isn't
//   hand count NAME                 how many there are        hand value NAME            what it says or holds
//   hand press NAME                 presses it (or clicks it, when it can't be pressed)
//   hand voice NAME                 presses it the way VoiceOver does, and never clicks
//   (NAME can be ~words, for a part of it, or ~ alone for anything, with --role and --by)
//   hand act NAME ACTION            one of its other actions, such as a button of a notice
//   hand more|less NAME             turns a stepper or a slider up or down, the way VoiceOver does it
//   hand click|double|right|hover NAME [DX DY]                with the pointer, in its middle (or that far from it)
//   hand clickat|rightat|hoverat X Y [SECONDS]               (how long the button stays down)
//   hand drag NAME DX DY [SECONDS]  hand dragat X Y X2 Y2 [SECONDS]
//   hand wheelat X Y DY             scrolls with the pointer there: what's under it moves up by DY (or down, with a minus)
//   hand type TEXT                  hand key cmd+shift+n      hand set NAME TEXT
//   hand menu File "New Task"       hand choose ITEM [ITEM]   in a menu that's open (and in the one that opens from it)
//   hand show NAME                  scrolls until it can be seen (clicks and drags do that by themselves)
//   hand status                     clicks the menu bar's ticket
//   hand windows                    every window: layer, frame, name
//   hand under SECONDS X Y [X Y]    which window a click there would get, each time that changes
//   hand solid [NAME]               whether clicks on it reach Listy, wherever on it (without NAME: on every button and field).
//                                   With --in WINDOW they have to reach that window, and not another of Listy's behind it
//   hand map WINDOW [STEP]          a window's places: # a click gets it, + another of Listy's gets it, . it goes through
//   hand may                        whether macOS lets it
//
// NAME is the whole name; "~word" is a part of it; "a|b" is either. Before the command:
//   --app NAME (another app), --role button, --by NAME (the one nearest to that), --nth 2, --in NAME (inside that window)
// The little tab at the edge of the screen shows the next task too, so what's on it only counts with --in "Listy tab".
import AppKit
import ApplicationServices

struct Node {
    let e: AXUIElement
    let role: String
    let sub: String
    let names: [String]
    let frame: CGRect
    let depth: Int
    let on: Bool
    let enabled: Bool
}

var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}
let appName = option("--app"), roleWanted = option("--role"), near = option("--by"), within = option("--in")
let nth = option("--nth").flatMap(Int.init) ?? 1
// For "double": how many clicks, and how long between them.
let times = option("--times").flatMap(Int.init) ?? 2, pause = option("--pause").flatMap(Double.init) ?? 0.07

func fail(_ why: String) -> Never {
    FileHandle.standardError.write(Data((why + "\n").utf8))
    exit(1)
}

func processID() -> pid_t? {
    if let appName {
        return NSWorkspace.shared.runningApplications.last {
            $0.localizedName == appName || $0.bundleIdentifier == appName || $0.executableURL?.lastPathComponent == appName
        }?.processIdentifier
    }
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
    p.arguments = ["-n", "-x", "Listy"]
    p.standardOutput = out
    try? p.run()
    p.waitUntilExit()
    let said = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    return pid_t(said.trimmingCharacters(in: .whitespacesAndNewlines))
}

let wanted: [String] = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute,
                        kAXPlaceholderValueAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute, kAXSelectedAttribute, kAXEnabledAttribute]

func words(_ v: AnyObject) -> String? {
    if let s = v as? String { return s }
    if let s = v as? NSAttributedString { return s.string }
    if CFGetTypeID(v) == CFBooleanGetTypeID() || CFGetTypeID(v) == CFNumberGetTypeID() { return (v as? NSNumber)?.stringValue }
    return nil
}

func look(_ e: AXUIElement, _ depth: Int) -> (Node, [AXUIElement])? {
    var out: CFArray?
    guard AXUIElementCopyMultipleAttributeValues(e, wanted as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &out) == .success,
          let got = out as? [AnyObject], got.count == wanted.count else { return nil }
    var at = CGPoint.zero, size = CGSize.zero
    if CFGetTypeID(got[7]) == AXValueGetTypeID() { _ = AXValueGetValue(got[7] as! AXValue, .cgPoint, &at) }
    if CFGetTypeID(got[8]) == AXValueGetTypeID() { _ = AXValueGetValue(got[8] as! AXValue, .cgSize, &size) }
    let names = [2, 3, 4, 5, 6].compactMap { words(got[$0]) }.filter { !$0.isEmpty }
    let kids = got[9] as? [AXUIElement] ?? []
    let node = Node(e: e, role: words(got[0]) ?? "", sub: words(got[1]) ?? "", names: names, frame: CGRect(origin: at, size: size), depth: depth,
                    on: words(got[10]) == "1", enabled: words(got[11]) != "0")
    return (node, kids)
}

/// Everything in the app, windows from front to back. (Without the menus at the top of the screen, unless one is asked for.)
func everything() -> [Node] {
    guard let pid = processID() else { return [] }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 5)
    var roots: [AXUIElement] = []
    for name in [kAXWindowsAttribute, kAXChildrenAttribute, "AXExtrasMenuBar"] {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, name as CFString, &v) == .success, let v else { continue }
        let more: [AXUIElement] = CFGetTypeID(v) == AXUIElementGetTypeID() ? [v as! AXUIElement] : (v as? [AXUIElement] ?? [])
        for e in more where !roots.contains(where: { CFEqual($0, e) }) { roots.append(e) }
    }
    var all: [Node] = []
    func walk(_ e: AXUIElement, _ depth: Int) {
        guard all.count < 9000, depth < 60, let (n, kids) = look(e, depth) else { return }
        if n.role == "AXMenuBar", depth == 0, !(kids.count == 1) { return }
        all.append(n)
        for k in kids { walk(k, depth + 1) }
    }
    for r in roots { walk(r, 0) }
    return all
}

/// The menu under the pointer and the ones it hangs from. (A right-click menu on the desktop's paper isn't in Listy's own tree.)
func openMenus() -> [Node] {
    guard let pid = processID(), let at = CGEvent(source: nil)?.location else { return [] }
    let app = AXUIElementCreateApplication(pid)
    for d in [CGPoint(x: 0, y: 0), CGPoint(x: 12, y: 14), CGPoint(x: 12, y: -14), CGPoint(x: -12, y: 14), CGPoint(x: -12, y: -14)] {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(at.x + d.x), Float(at.y + d.y), &hit) == .success, var e = hit else { continue }
        var top: AXUIElement?
        for _ in 0..<12 {
            guard let (n, _) = look(e, 0) else { break }
            if n.role == "AXMenu" { top = e } else if n.role != "AXMenuItem" { break }
            var up: CFTypeRef?
            guard AXUIElementCopyAttributeValue(e, kAXParentAttribute as CFString, &up) == .success, let up,
                  CFGetTypeID(up) == AXUIElementGetTypeID() else { break }
            e = up as! AXUIElement
        }
        guard let top else { continue }
        var all: [Node] = []
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard all.count < 600, depth < 12, let (n, kids) = look(e, depth) else { return }
            all.append(n)
            for k in kids { walk(k, depth + 1) }
        }
        walk(top, 0)
        return all
    }
    return []
}
func says(_ n: Node, _ name: String) -> Bool {
    name.split(separator: "|").map(String.init).contains { one in
        one == "~" ? true : one.hasPrefix("~") ? n.names.contains { $0.localizedCaseInsensitiveContains(String(one.dropFirst())) }
            : n.names.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(one) == .orderedSame }
    }
}

func matches(_ name: String, in all: [Node]? = nil) -> [Node] {
    var all = all ?? everything()
    if within == nil, let i = all.firstIndex(where: { $0.role == "AXWindow" && $0.names.contains("Listy tab") }) {
        let end = all[(i + 1)...].firstIndex { $0.depth <= all[i].depth } ?? all.endIndex
        all.removeSubrange(i..<end)
    }
    if let within {
        // The window with that name, and all that's in it.
        guard let i = all.firstIndex(where: { ["AXWindow", "AXSheet", "AXPopover", "AXDialog"].contains($0.role) && says($0, within) }) else { return [] }
        let end = all[(i + 1)...].firstIndex { $0.depth <= all[i].depth } ?? all.endIndex
        all = Array(all[i..<end])
    }
    var found = all.filter { says($0, name) && $0.frame.width > 0 && $0.frame.height > 0 }
    if let roleWanted { found = found.filter { $0.role.lowercased() == "ax" + roleWanted.lowercased() } }
    if let near {
        // (The same task can be on the page twice: the nearest of any of them.)
        let spots = all.filter { says($0, near) && $0.frame.width > 0 && $0.frame.height < 400 }.map(\.frame)
        guard !spots.isEmpty else { return [] }
        func far(_ n: Node) -> CGFloat {
            let p = CGPoint(x: n.frame.midX, y: n.frame.midY)
            return spots.map { f in
                hypot(max(f.minX - p.x, 0, p.x - f.maxX), max(f.minY - p.y, 0, p.y - f.maxY)) + hypot(f.midX - p.x, f.midY - p.y) / 1000
            }.min() ?? 0
        }
        found.sort { far($0) < far($1) }
    }
    return found
}

func one(_ name: String) -> Node {
    let all = everything()
    var found: [Node] = []
    // (With a sheet open, what's on it is what can be used: the same words can be on the page behind it.)
    if within == nil, let i = all.firstIndex(where: { $0.role == "AXSheet" }) {
        let end = all[(i + 1)...].firstIndex { $0.depth <= all[i].depth } ?? all.endIndex
        found = matches(name, in: Array(all[i..<end]))
    }
    if found.isEmpty { found = matches(name, in: all) }
    guard found.count >= nth else { fail("not there: \(name) (\(found.count) found)") }
    return found[nth - 1]
}

// MARK: The hand

let source = CGEventSource(stateID: .hidSystemState)
func rest(_ s: Double) { usleep(useconds_t(s * 1_000_000)) }
func mouse(_ type: CGEventType, _ p: CGPoint, _ button: CGMouseButton = .left, clicks: Int64 = 1) {
    guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: button) else { return }
    e.setIntegerValueField(.mouseEventClickState, value: clicks)
    e.post(tap: .cghidEventTap)
}
func move(_ p: CGPoint) {
    let from = CGEvent(source: nil)?.location ?? p
    for i in 1...8 {
        let f = CGFloat(i) / 8
        mouse(.mouseMoved, CGPoint(x: from.x + (p.x - from.x) * f, y: from.y + (p.y - from.y) * f))
        rest(0.012)
    }
    rest(0.12)
}
func click(_ p: CGPoint, _ button: CGMouseButton = .left, times: Int = 1, pause: Double = 0.07, held: Double = 0.06) {
    move(p)
    for i in 1...times {
        mouse(button == .left ? .leftMouseDown : .rightMouseDown, p, button, clicks: Int64(i))
        rest(held)
        mouse(button == .left ? .leftMouseUp : .rightMouseUp, p, button, clicks: Int64(i))
        rest(pause)
    }
}
func drag(_ a: CGPoint, _ b: CGPoint, _ seconds: Double) {
    move(a)
    mouse(.leftMouseDown, a)
    rest(0.15)
    let steps = max(12, Int(seconds * 60))
    for i in 1...steps {
        let t = Double(i) / Double(steps), f = CGFloat(t * t * (3 - 2 * t))
        mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f))
        rest(seconds / Double(steps))
    }
    rest(0.25)
    mouse(.leftMouseUp, b)
    rest(0.1)
}
func type(_ text: String) {
    for ch in text {
        let units = Array(String(ch).utf16)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
            e.flags = []
            units.withUnsafeBufferPointer { e.keyboardSetUnicodeString(stringLength: units.count, unicodeString: $0.baseAddress) }
            e.post(tap: .cghidEventTap)
            rest(0.008)
        }
        rest(0.014)
    }
}
let codes: [String: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
    "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38,
    "k": 40, ",": 43, "n": 45, "m": 46, ".": 47, "return": 36, "tab": 48, "space": 49, "delete": 51, "esc": 53, "left": 123, "right": 124,
    "down": 125, "up": 126,
]
func key(_ combo: String) {
    var parts = combo.lowercased().split(separator: "+").map(String.init)
    guard let last = parts.popLast(), let code = codes[last] else { fail("no such key: \(combo)") }
    var flags: CGEventFlags = []
    let held: [(String, CGEventFlags, CGKeyCode)] = [("cmd", .maskCommand, 55), ("shift", .maskShift, 56), ("alt", .maskAlternate, 58), ("ctrl", .maskControl, 59)]
    let down = held.filter { parts.contains($0.0) }
    for (_, f, c) in down {
        flags.insert(f)
        let e = CGEvent(keyboardEventSource: source, virtualKey: c, keyDown: true)
        e?.flags = flags
        e?.post(tap: .cghidEventTap)
        rest(0.02)
    }
    for d in [true, false] {
        let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: d)
        e?.flags = flags
        e?.post(tap: .cghidEventTap)
        rest(0.03)
    }
    for (_, f, c) in down.reversed() {
        flags.remove(f)
        let e = CGEvent(keyboardEventSource: source, virtualKey: c, keyDown: false)
        e?.flags = flags
        e?.post(tap: .cghidEventTap)
        rest(0.02)
    }
}
/// The part of the screen that an element's page scrolls in. nil: it doesn't scroll.
func page(of n: Node) -> CGRect? {
    var e = n.e
    for _ in 0..<40 {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, kAXParentAttribute as CFString, &v) == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        e = v as! AXUIElement
        guard let up = look(e, 0)?.0 else { return nil }
        if up.role == "AXScrollArea", up.frame.height > 200 { return up.frame }
        if up.role == "AXWindow" { return nil }
    }
    return nil
}
func wheel(_ dy: CGFloat, at p: CGPoint) {
    move(p)
    var left = dy
    while abs(left) > 1 {
        let step = max(-60, min(60, left))
        guard let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1, wheel1: Int32(step), wheel2: 0, wheel3: 0) else { return }
        e.post(tap: .cghidEventTap)
        left -= step
        rest(0.016)
    }
    rest(0.35)
}
/// The element, once it's where it can be clicked: its page is scrolled if it has to be.
func shown(_ name: String) -> Node {
    var n = one(name)
    for _ in 0..<8 {
        guard let area = page(of: n) else { return n }
        let y = n.frame.midY, room: CGFloat = min(50, n.frame.height / 2 + 6)
        if y > area.minY + room + 20, y < area.maxY - room { return n }
        wheel(area.midY - y, at: CGPoint(x: area.midX, y: area.midY))
        n = still(one(name), name)
    }
    return n
}
/// The same thing, once it stands still. (With motion on, a page can go on moving for a moment after the wheel has stopped:
/// a click at where the thing was then lands beside it.)
func still(_ n: Node, _ name: String) -> Node {
    var last = n
    for _ in 0..<15 {
        rest(0.1)
        let now = look(last.e, last.depth)?.0 ?? one(name)
        if now.frame == last.frame { return now }
        last = now
    }
    return last
}
func press(_ n: Node) {
    // (A menu keeps the app busy until it closes: that takes a real click.)
    if n.role == "AXMenuButton" || n.role == "AXPopUpButton" {
        click(CGPoint(x: n.frame.midX, y: n.frame.midY))
        return
    }
    let said = AXUIElementPerformAction(n.e, kAXPressAction as CFString)
    if said == .success { return }
    // (It can say that it failed and do it all the same. Where that matters, use "voice", which never clicks.)
    FileHandle.standardError.write(Data("(the press said \(said.rawValue), so it's clicked too)\n".utf8))
    click(CGPoint(x: n.frame.midX, y: n.frame.midY))
}
func number(_ i: Int) -> CGFloat? { i < args.count ? Double(args[i]).map { CGFloat($0) } : nil }
func spot(_ n: Node, _ i: Int) -> CGPoint { CGPoint(x: n.frame.midX + (number(i) ?? 0), y: n.frame.midY + (number(i + 1) ?? 0)) }
func line(_ n: Node) -> String {
    let f = n.frame
    return "\(n.role.replacingOccurrences(of: "AX", with: ""))\(n.sub.isEmpty ? "" : "/" + n.sub.replacingOccurrences(of: "AX", with: "")) "
        + "\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))\(n.on ? " ON" : "")\(n.enabled ? "" : " OFF") "
        + n.names.map { "“" + $0.replacingOccurrences(of: "\n", with: "⏎").prefix(160) + "”" }.joined(separator: " ")
}

// MARK: Commands

guard let command = args.first else { fail("what?") }
let name = args.count > 1 ? args[1] : ""
switch command {
case "may":
    print("look and press: \(AXIsProcessTrusted()), click and type: \(CGPreflightPostEventAccess()), pictures: \(CGPreflightScreenCaptureAccess())")
case "tree":
    for n in everything() where !n.names.isEmpty || n.depth < 2 || args.contains("all") {
        print(String(repeating: " ", count: min(n.depth, 24)) + line(n))
    }
case "find":
    let f = one(name).frame
    print(Int(f.minX), Int(f.minY), Int(f.width), Int(f.height))
case "names":
    for n in matches(name) { print(line(n)) }
case "count":
    print(matches(name).count)
case "value":
    print(one(name).names.joined(separator: " | "))
case "wait", "gone":
    let end = Date().addingTimeInterval(Double(number(2) ?? 6))
    repeat {
        if matches(name).count >= nth, command == "wait" { exit(0) }
        if command == "gone", matches(name).isEmpty { exit(0) }
        rest(0.25)
    } while Date() < end
    fail(command == "wait" ? "didn't come: \(name)" : "still there: \(name)")
case "voice":
    // (As VoiceOver does it, and nothing else. It says so when macOS says it failed; what came of it is for the script to see.)
    let said = AXUIElementPerformAction(one(name).e, kAXPressAction as CFString)
    if said != .success { FileHandle.standardError.write(Data("(the press said \(said.rawValue))\n".utf8)) }
case "press":
    let n = one(name)
    guard n.enabled else { fail("it's greyed out: \(name)") }
    press(n.role == "AXMenuButton" || n.role == "AXPopUpButton" ? shown(name) : n)
case "show":
    // (A long page is only filled in as it's scrolled.)
    for _ in 0..<12 where matches(name).count < nth {
        guard let area = everything().first(where: { $0.role == "AXScrollArea" && $0.frame.height > 200 && $0.frame.width > 400 })?.frame else { break }
        wheel(-area.height * 0.7, at: CGPoint(x: area.midX, y: area.midY))
    }
    let f = shown(name).frame
    print(Int(f.minX), Int(f.minY), Int(f.width), Int(f.height))
case "more", "less":
    // The way VoiceOver turns a stepper, a slider or a date up or down. (One that's still coming in can't be turned yet.)
    let turn = (command == "more" ? kAXIncrementAction : kAXDecrementAction) as CFString
    var tries = 1
    while AXUIElementPerformAction(one(name).e, turn) != .success {
        guard tries < 8 else { fail("can't be turned: \(name)") }
        tries += 1
        rest(0.25)
    }
    // (For finding out only: how long it took.)
    let told = (try? String(contentsOfFile: "/tmp/hand-waited.txt", encoding: .utf8)) ?? ""
    try? (told + "turned at try \(tries): \(name)\n").write(toFile: "/tmp/hand-waited.txt", atomically: true, encoding: .utf8)
case "act":
    // One of the actions something offers besides being pressed, such as a notice's buttons.
    let n = one(name), wish = args.count > 2 ? args[2] : ""
    var list: CFArray?
    AXUIElementCopyActionNames(n.e, &list)
    let all = list as? [String] ?? []
    guard let it = all.first(where: { $0 == wish || $0.hasPrefix("Name:" + wish + "\n") }) else { fail("it can't “\(wish)”, only: \(all)") }
    AXUIElementPerformAction(n.e, it as CFString)
case "click":
    click(spot(shown(name), 2))
case "double":
    click(spot(shown(name), 2), times: times, pause: pause)
case "right":
    click(spot(shown(name), 2), .right)
case "hover":
    move(spot(shown(name), 2))
case "clickat", "rightat", "hoverat":
    guard let x = number(1), let y = number(2) else { fail("where?") }
    let p = CGPoint(x: x, y: y)
    if command == "hoverat" { move(p) } else { click(p, command == "clickat" ? .left : .right, held: number(3) ?? 0.06) }
case "clicksat":
    // Several places, one after the other, in one go: each click comes `--pause` after the one before, however long this Mac
    // takes to start the robot's hand. (Ticking quickly without looking. One call for each click was up to 1.7 s apart.)
    var places: [CGPoint] = []
    var i = 1
    while let x = number(i), let y = number(i + 1) {
        places.append(CGPoint(x: x, y: y))
        i += 2
    }
    guard !places.isEmpty else { fail("where?") }
    for (n, p) in places.enumerated() {
        // (A click takes 0.35 s itself: the pointer goes there first.)
        if n > 0 { rest(max(0, pause - 0.35)) }
        click(p)
    }
case "wheelat":
    guard let x = number(1), let y = number(2), let dy = number(3) else { fail("where, and how far?") }
    wheel(-dy, at: CGPoint(x: x, y: y))
case "drag":
    guard let dx = number(2), let dy = number(3) else { fail("where to?") }
    let f = shown(name).frame, a = CGPoint(x: f.midX, y: f.midY)
    drag(a, CGPoint(x: a.x + dx, y: a.y + dy), Double(number(4) ?? 0.7))
case "dragat":
    guard let x = number(1), let y = number(2), let x2 = number(3), let y2 = number(4) else { fail("where to?") }
    drag(CGPoint(x: x, y: y), CGPoint(x: x2, y: y2), Double(number(5) ?? 0.7))
case "type":
    type(name)
case "typing":
    // Waits until the keyboard is in a field. (What's typed before that goes nowhere: with motion on, a new note takes a
    // moment to open.) The same field twice: one that's about to hand the keyboard on doesn't count.
    guard let pid = processID() else { fail("Listy isn't running") }
    let app = AXUIElementCreateApplication(pid)
    let end = Date().addingTimeInterval(Double(number(1) ?? 4))
    var last: AXUIElement?
    repeat {
        var v: CFTypeRef?
        var now: AXUIElement?
        if AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &v) == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() {
            let e = v as! AXUIElement
            if let n = look(e, 0)?.0, ["AXTextField", "AXTextArea", "AXComboBox"].contains(n.role) { now = e }
        }
        if let now, let last, CFEqual(now, last) { exit(0) }
        last = now
        rest(0.25)
    } while Date() < end
    fail("the keyboard isn't in a field")
case "key":
    for k in args.dropFirst() {
        key(k)
        rest(0.08)
    }
case "set":
    let n = one(name)
    guard AXUIElementSetAttributeValue(n.e, kAXValueAttribute as CFString, (args.count > 2 ? args[2] : "") as CFString) == .success else { fail("can't be set") }
case "menu":
    guard let pid = processID() else { fail("no app") }
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXMenuBarAttribute as CFString, &v) == .success, let v else { fail("no menu bar") }
    var at = v as! AXUIElement
    for (i, step) in args.dropFirst().enumerated() {
        func inside(_ e: AXUIElement) -> (Node, [AXUIElement])? {
            var kids = look(e, 0)?.1 ?? []
            // (An item's own menu is one step further in.)
            if kids.count == 1, look(kids[0], 0)?.0.role == "AXMenu" { kids = look(kids[0], 0)?.1 ?? [] }
            return kids.lazy.compactMap { look($0, 0) }.first { says($0.0, step) }
        }
        var next = inside(at)
        if next == nil, i > 0 {
            // (Some menus are only filled in once they're opened.)
            AXUIElementPerformAction(at, kAXPressAction as CFString)
            rest(0.5)
            next = inside(at)
        }
        guard let next else { fail("no menu item: \(step)") }
        at = next.0.e
        if i == args.count - 2 {
            if args.count == 2 || AXUIElementPerformAction(at, kAXPressAction as CFString) == .success { break }
            fail("can't be chosen: \(step)")
        }
    }
case "menuhas":
    guard let pid = processID() else { fail("no app") }
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXMenuBarAttribute as CFString, &v) == .success, let v else { fail("no menu bar") }
    func show(_ e: AXUIElement, _ depth: Int) {
        guard depth < 8, let (n, kids) = look(e, depth) else { return }
        if n.role == "AXMenuItem" || n.role == "AXMenuBarItem" {
            print(String(repeating: "  ", count: depth) + n.names.joined(separator: " | ") + (n.enabled ? "" : " (off)"))
        }
        for k in kids { show(k, depth + 1) }
    }
    // (Not the Apple menu, unless it's asked for: on GitHub's Macs macOS never comes back from filling in its Recent Items.)
    for k in (look(v as! AXUIElement, 0)?.1 ?? []) where name == "Apple" || look(k, 1)?.0.names.contains("Apple") != true { show(k, 1) }
case "choose":
    // In a menu that's open: it's clicked where it is, or picked with the keyboard when it can't be found.
    for (i, step) in args.dropFirst().enumerated() {
        let last = i == args.count - 2
        var item: Node?
        for _ in 0..<8 {
            // (The last one first: what a submenu has comes after the menu it's in.)
            item = openMenus().last { $0.role == "AXMenuItem" && $0.frame.width > 0 && $0.frame.height > 0 && says($0, step) }
                ?? matches(step).first { $0.role == "AXMenuItem" && $0.frame.width > 0 }
            if item != nil { break }
            rest(0.2)
        }
        if let item {
            guard item.enabled else { key("esc"); fail("it's greyed out: \(step)") }
            let p = CGPoint(x: item.frame.midX, y: item.frame.midY)
            // (Straight across into a submenu first, so no other item is passed on the way.)
            if i > 0, let now = CGEvent(source: nil)?.location { move(CGPoint(x: p.x, y: now.y)) }
            if last { click(p) } else { move(p); rest(0.6) }
        } else {
            print("(with the keyboard: \(step))")
            let plain = step.replacingOccurrences(of: "~", with: "")
            if step.hasPrefix("~"), i > 0 { } else { type(plain) }
            rest(0.3)
            key(last ? "return" : "right")
            rest(0.4)
        }
    }
case "front":
    // Which app is in front.
    print(NSWorkspace.shared.frontmostApplication?.localizedName ?? "")
case "status":
    guard let n = everything().first(where: { $0.role == "AXMenuBarItem" && $0.sub == "AXMenuExtra" }) else { fail("nothing in the menu bar") }
    click(CGPoint(x: n.frame.midX, y: n.frame.midY))
case "under":
    // Which window a click would get at each of these places, for a while: one line each time that changes.
    guard let seconds = number(1), args.count > 3 else { fail("how long, and where?") }
    _ = NSApplication.shared
    let top = NSScreen.screens.first?.frame.maxY ?? 0
    let places = stride(from: 2, to: args.count - 1, by: 2).compactMap { i in number(i).flatMap { x in number(i + 1).map { CGPoint(x: x, y: $0) } } }
    var last = places.map { _ in -1 }
    let end = ProcessInfo.processInfo.systemUptime + Double(seconds)
    while ProcessInfo.processInfo.systemUptime < end {
        for (i, p) in places.enumerated() {
            let n = NSWindow.windowNumber(at: NSPoint(x: p.x, y: top - p.y), belowWindowWithWindowNumber: 0)
            guard n != last[i] else { continue }
            last[i] = n
            let w = (CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(max(0, n))) as? [[String: Any]])?.first
            print(String(format: "%.3f under %.0f,%.0f:", ProcessInfo.processInfo.systemUptime, p.x, p.y), w?[kCGWindowOwnerName as String] as? String ?? "nobody", w?[kCGWindowName as String] as? String ?? "")
            fflush(stdout)
        }
        usleep(3000)
    }
case "solid":
    // (Without pointing at them first: what only comes up under the pointer doesn't count.)
    _ = NSApplication.shared
    let top = NSScreen.screens.first?.frame.maxY ?? 0, pid = processID() ?? 0
    var mine: Set<Int> = [], seen = CGRect.null
    for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] where w[kCGWindowOwnerPID as String] as? Int32 == pid {
        let its = w[kCGWindowName as String] as? String ?? ""
        if let within, its != within, !(within.hasPrefix("~") && its.contains(String(within.dropFirst()))) { continue }
        if let n = w[kCGWindowNumber as String] as? Int { mine.insert(n) }
        if let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b as CFDictionary) { seen = seen.union(f) }
    }
    func reaches(_ p: CGPoint) -> Bool { mine.contains(NSWindow.windowNumber(at: NSPoint(x: p.x, y: top - p.y), belowWindowWithWindowNumber: 0)) }
    let kinds = ["AXButton", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXTextField", "AXTextArea", "AXSlider"]
    // (A long rail has more tickets than it shows. What isn't in its window can't be clicked, or seen.)
    let them = (name.isEmpty ? matches("~").filter { kinds.contains($0.role) } : matches(name)).filter { seen.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
    guard !them.isEmpty else { fail("nothing there") }
    var through: [String] = []
    for n in them {
        var f = n.frame.insetBy(dx: min(4, n.frame.width / 3), dy: min(4, n.frame.height / 3))
        // (A ticket's lower edge is torn.)
        if !name.isEmpty { f.size.height -= 6 }
        var places = [CGPoint(x: f.midX, y: f.midY)]
        if !name.isEmpty { for x in stride(from: f.minX, through: f.maxX, by: 8) { for y in stride(from: f.minY, through: f.maxY, by: 8) { places.append(CGPoint(x: x, y: y)) } } }
        let lost = places.filter { !reaches($0) }
        if let p = lost.first { through.append("\(lost.count) of \(places.count) places go through, the first at \(Int(p.x)),\(Int(p.y)): \(line(n))") }
    }
    print("\(them.count) looked at")
    through.forEach { print($0) }
    if !through.isEmpty { fail("\(through.count) of \(them.count) let clicks through: \(through[0])") }
case "map":
    _ = NSApplication.shared
    let top = NSScreen.screens.first?.frame.maxY ?? 0, pid = processID() ?? 0, step = Double(number(2) ?? 12)
    let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).filter { $0[kCGWindowOwnerPID as String] as? Int32 == pid }
    let mine = Set(list.compactMap { $0[kCGWindowNumber as String] as? Int })
    guard let w = list.first(where: { $0[kCGWindowName as String] as? String == name }), let me = w[kCGWindowNumber as String] as? Int,
          let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b as CFDictionary) else { fail("no window \(name)") }
    print(name, "from \(Int(f.minX)),\(Int(f.minY)), one for each \(Int(step)) points")
    for y in stride(from: Double(f.minY) + step / 2, to: Double(f.maxY), by: step) {
        print(String(stride(from: Double(f.minX) + step / 2, to: Double(f.maxX), by: step).map { x -> Character in
            let n = NSWindow.windowNumber(at: NSPoint(x: x, y: Double(top) - y), belowWindowWithWindowNumber: 0)
            return n == me ? "#" : mine.contains(n) ? "+" : "."
        }))
    }
case "windows":
    let pid = processID() ?? 0
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    for w in list where (w[kCGWindowOwnerPID as String] as? Int32) == pid {
        guard let b = w[kCGWindowBounds as String] as? [String: Any], let x = b["X"] as? Double, let y = b["Y"] as? Double,
              let width = b["Width"] as? Double, let height = b["Height"] as? Double else { continue }
        print(w[kCGWindowLayer as String] as? Int ?? 0, Int(x), Int(y), Int(width), Int(height), w[kCGWindowName as String] as? String ?? "")
    }
default:
    fail("what's \(command)?")
}
