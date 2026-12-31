import Foundation
import Testing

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

        /// The shared one keeps copies of replies on disk. HTTP.session doesn't.
        @Test func testEveryRequestUsesTheSessionThatKeepsNothing() {
            #expect(files(with: "URLSession.shared").isEmpty)
            #expect(files(with: "URLSession(configuration") == ["Support.swift"])
        }
    }
}
