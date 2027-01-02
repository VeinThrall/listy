import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Things that went wrong once and must never come back, looked for in the source itself.
    @MainActor
    struct HouseRulesTests {
        static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

        /// Every Swift file of Listy, without its comments (`//` and `///` lines).
        static let sources: [(name: String, code: String)] = {
            let files = FileManager.default.enumerator(at: root.appendingPathComponent("Sources"), includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
            return files.filter { $0.pathExtension == "swift" }.compactMap { file in
                guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
                let code = text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                return (name: file.lastPathComponent, code: code.joined(separator: "\n"))
            }
        }()

        func files(with word: String) -> [String] {
            Self.sources.filter { $0.code.contains(word) }.map(\.name).sorted()
        }

        @Test func testTheSourcesAreThere() {
            #expect(Self.sources.count > 60)
        }

        /// On macOS 26 this can wait forever while the first window is being made: Listy never opened.
        @Test func testNothingAsksMacOSForTheAppIcon() {
            #expect(files(with: "applicationIconImage").isEmpty)
            let icon = Self.root.appendingPathComponent("Support/Icon/AppIcon.icns")
            #expect(FileManager.default.fileExists(atPath: icon.path))
        }

        /// The flags for pictures and checks only count together with `--demo`, so Listy opened as usual has none.
        @Test func testFlagsNeedSampleData() {
            #expect(Demo.argument("--demo-page", in: ["Listy", "--demo", "--demo-page", "prep"]) == "prep")
            #expect(Demo.argument("--demo-page", in: ["Listy", "--demo-page", "prep"]) == nil)
            #expect(Demo.argument("--desk-level", in: ["Listy", "--desk-level", "900"]) == nil)
            #expect(Demo.argument("--demo-page", in: ["Listy", "--demo", "--demo-page"]) == nil)
        }

        /// Making invites takes a private key. That's Listy Admin's work, in a repository of its own (scripts/check-separate.sh
        /// looks through the finished app as well).
        @Test func testNothingHereCanSign() {
            #expect(files(with: "Signing.PrivateKey").isEmpty)
            #expect(files(with: "import ListySigning").isEmpty)
        }

        /// The Xcode project, for the widgets, builds the same Listy as the scripts do. (It was forgotten once.)
        @Test func testBothWaysOfBuildingAgree() throws {
            func read(_ file: String) throws -> [String: Any] {
                let d = try Data(contentsOf: Self.root.appendingPathComponent(file))
                return try PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any] ?? [:]
            }
            let script = try read("Support/Info.plist"), xcode = try read("Support/App-Info.plist")
            let missing = Set(script.keys).subtracting(xcode.keys)
            #expect(missing.isEmpty)
            for key in ["ListyRelease", "ListyStatusURL", "NSHumanReadableCopyright", "NSCalendarsFullAccessUsageDescription"] {
                #expect(script[key] as? String == xcode[key] as? String, "\(key)")
            }
            #expect(script["ListyAlsoOpensWith"] as? [String] == xcode["ListyAlsoOpensWith"] as? [String])
            let key = try String(contentsOf: Self.root.appendingPathComponent("Support/access-public-key.txt"), encoding: .utf8)
            #expect(xcode["ListyAccessKey"] as? String == key.trimmingCharacters(in: .whitespacesAndNewlines))
            let project = try String(contentsOf: Self.root.appendingPathComponent("project.yml"), encoding: .utf8)
            for (name, value) in [("MARKETING_VERSION", "CFBundleShortVersionString"), ("CURRENT_PROJECT_VERSION", "CFBundleVersion")] {
                let version = script[value] as? String ?? "?"
                #expect(project.contains("\(name): \"\(version)\""), "\(name)")
            }
            #expect(project.contains("- target: ListyAccess"))
            let builder = try String(contentsOf: Self.root.appendingPathComponent("scripts/build-app.sh"), encoding: .utf8)
            for part in ["Support/Sounds", "Support/Rooms", "Support/Guide.html", "Support/PrivacyInfo.xcprivacy"] {
                #expect(project.contains("- path: " + part) && builder.contains(part), "\(part)")
            }
        }

        /// "In 3 hours" goes stale by itself: a view is only drawn again when something it's given is different. So each view that
        /// says how long there's left, or what today is, watches the kitchen's clock or is given the time by one that does.
        /// (Exam Prep said "in 3 days" for as long as the page was open. One that's given something to do is always drawn again.)
        @Test func testWhatGoesByTheTimeIsDrawnAgain() throws {
            let view = try NSRegularExpression(pattern: #"(?ms)^(?:private |fileprivate )?struct (\w+)[^\n]*: View \{\n(.*?)^\}$"#)
            func stale(_ code: String) -> [String] {
                view.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { m in
                    guard let name = Range(m.range(at: 1), in: code), let inside = Range(m.range(at: 2), in: code) else { return nil }
                    let body = String(code[inside])
                    let goesByTime = ["Countdown.text(", "timeIntervalSinceNow", "Rail.span(", "Rail.tickets(", "Report.daily("].contains { body.contains($0) }
                    let isTold = body.contains("var kitchen: Kitchen") || body.contains("    let now: Date\n")
                        || body.range(of: #"(?m)^    (let|var) \w+: .*->"#, options: .regularExpression) != nil
                    return goesByTime && !isTold ? String(code[name]) : nil
                }
            }
            #expect(stale("struct A: View {\n    let g: G\n    var body: some View { Text(Countdown.text(to: g.due)) }\n}\n") == ["A"])
            #expect(stale("struct A: View {\n    let now: Date\n    var body: some View { Text(Countdown.text(to: g.due)) }\n}\n").isEmpty)
            // (The page of pieces is only for pictures.)
            #expect(Self.sources.filter { $0.name != "DemoPieces.swift" }.flatMap { stale($0.code) }.sorted() == [])
        }

        /// A symbol that becomes another one inside a motion is redrawn by macOS through a picture of both, and that stopped
        /// Listy on GitHub's Macs with macOS 15. `Symbol` is safe there: each name is a view of its own. So every symbol whose
        /// name isn't written out right there is a `Symbol`. (Menus are drawn by macOS itself: their labels may take any name.)
        @Test func testASymbolThatCanChangeIsAViewOfItsOwn() throws {
            let named = try NSRegularExpression(pattern: #"(Image\(systemName|systemImage):(?!\s*"[^"\\]*"\s*[),])"#)
            func finds(_ line: String) -> Bool { named.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil }
            // (It does find them, and leaves a name that's written out alone.)
            for line in [#"Image(systemName: on ? "a" : "b")"#, #"Image(systemName: symbol).font(.body)"#, #"Image(systemName: "a" + more)"#,
                         #"Label(text, systemImage: s.symbol)"#] {
                #expect(finds(line), "\(line)")
            }
            for line in [#"Image(systemName: "plus")"#, #"Label("Hold until", systemImage: "pause") }"#, #"Image(systemName: "bell", variableValue: 1)"#] {
                #expect(!finds(line), "\(line)")
            }
            var found: [String] = []
            for (name, code) in Self.sources where !["DeskMenus.swift", "Menus.swift"].contains(name) {
                for line in code.components(separatedBy: "\n") {
                    guard finds(line) else { continue }
                    // (`Symbol` itself is the one place that makes an image from a name it was given.)
                    if name == "Theme.swift", line.contains("Image(systemName: name).id(name)") { continue }
                    found.append(name + ": " + line.trimmingCharacters(in: .whitespaces))
                }
            }
            #expect(found.isEmpty, "Use Symbol(…) here: \(found.joined(separator: " | "))")
            #expect(files(with: "Image(systemName: name).id(name)") == ["Theme.swift"])
            // (One symbol replacing another with an effect goes the same way.)
            #expect(files(with: "symbolEffect").isEmpty)
        }

        /// macOS's own bubbles don't hear Esc. `.bubble` does (Bubble.swift).
        @Test func testEveryBubbleClosesWithEsc() {
            #expect(files(with: "popover(isPresented") == ["Bubble.swift"])
            #expect(files(with: ".popover(item").isEmpty)
        }

        /// The shared one keeps copies of replies on disk. HTTP.session doesn't.
        @Test func testEveryRequestUsesTheSessionThatKeepsNothing() {
            #expect(files(with: "URLSession.shared").isEmpty)
            #expect(files(with: "URLSession(configuration") == ["Support.swift"])
        }
    }
}
