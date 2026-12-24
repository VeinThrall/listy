import Foundation
import Testing
import CryptoKit
@testable import Listy

extension ListyUnitTests {
    /// The guide inside the app.
    @MainActor
    struct GuideTests {
        static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

        /// After changing docs/GUIDE.md, run scripts/make-guide.py.
        @Test func testTheGuideInTheAppIsTheNewestOne() throws {
            let source = try Data(contentsOf: Self.root.appendingPathComponent("docs/GUIDE.md"))
            let page = try String(contentsOf: Self.root.appendingPathComponent("Support/Guide.html"), encoding: .utf8)
            let madeFrom = SHA256.hash(data: source).map { String(format: "%02x", $0) }.joined()
            #expect(page.contains("docs/GUIDE.md \(madeFrom)"), "run scripts/make-guide.py")
        }

        /// It opens without the internet, and nothing in it is a page that only the people with Listy's code can open.
        @Test func testTheGuideNeedsNothingElse() throws {
            let page = try String(contentsOf: Self.root.appendingPathComponent("Support/Guide.html"), encoding: .utf8)
            for word in ["<script", "<img", "<link", "src=", "@import", "url(", "github.com"] {
                #expect(!page.contains(word), "\(word)")
            }
        }

        /// Both ways of building the app put it in.
        @Test func testTheGuideIsBuiltIn() throws {
            for file in ["scripts/build-app.sh", "project.yml"] {
                let text = try String(contentsOf: Self.root.appendingPathComponent(file), encoding: .utf8)
                #expect(text.contains("Support/Guide.html"), "\(file)")
            }
        }

        /// With three digits, two of thirty tickets shared a number about every third time.
        @Test func testTicketsRarelyShareANumber() {
            #expect(Rail.number(PaperTone.seed("quiz 3")) == Rail.number(PaperTone.seed("quiz 3")), "the same everywhere a task shows up")
            #expect(Rail.number(123_450_007) == "#0007")
            let numbers = Set((0..<200).map { Rail.number(PaperTone.seed("task-\($0)")) })
            #expect(numbers.count > 190)
        }

        /// The code may be private, so Listy sends nobody to its page.
        @Test func testListyLinksToNoPageOfItsCode() throws {
            let folder = Self.root.appendingPathComponent("Sources/Listy")
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
            #expect(files.count > 50)
            for f in files {
                let text = try String(contentsOf: f, encoding: .utf8)
                #expect(!text.lowercased().contains("github.com"), "\(f.lastPathComponent)")
            }
        }
    }
}
