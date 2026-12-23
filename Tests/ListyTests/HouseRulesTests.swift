import Foundation
import Testing

extension ListyUnitTests {
    /// Things that went wrong once and must never come back, looked for in the source itself.
    @MainActor
    struct HouseRulesTests {
        static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

        /// Every Swift file of the apps, without its comments (`//` and `///` lines).
        static let sources: [(name: String, code: String)] = {
            let folder = root.appendingPathComponent("Sources")
            let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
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

        /// The shared one keeps copies of replies on disk: your courses, your mail. HTTP.session doesn't.
        @Test func testEveryRequestUsesTheSessionThatKeepsNothing() {
            #expect(files(with: "URLSession.shared").isEmpty)
            #expect(files(with: "URLSession(configuration") == ["Support.swift"])
        }
    }
}
