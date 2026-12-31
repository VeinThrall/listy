import AppKit
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Things that were made faster still do what they did.
    @MainActor
    struct SpeedTests {
        /// A camera's photo is made smaller to use it as the background. A small picture stays as it is.
        @Test func testABackgroundIsNoLargerThanItHasToBe() throws {
            let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600, pixelsHigh: 300, bitsPerSample: 8, samplesPerPixel: 4,
                                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            let png = try #require(bitmap.representation(using: .png, properties: [:]))
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("listy-background-\(UUID().uuidString).png")
            try png.write(to: url)
            defer { try? FileManager.default.removeItem(at: url) }
            let small = try #require(Backgrounds.read(url, longest: 100)), whole = try #require(Backgrounds.read(url))
            #expect(small.size == NSSize(width: 100, height: 50))
            #expect(whole.size == NSSize(width: 600, height: 300))
            #expect(Backgrounds.read(url.appendingPathExtension("gone")) == nil)
            #expect(Backgrounds.picture("") == nil)
        }

        /// The day the clocks go back has 25 hours, and it's still one day.
        @Test func testOneTaskOnTheLongestDay() throws {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
            let first = try #require(cal.date(from: DateComponents(year: 2027, month: 11, day: 7)))
            let last = try #require(cal.date(from: DateComponents(year: 2027, month: 11, day: 7, hour: 23, minute: 59)))
            #expect(last.timeIntervalSince(first) > 24 * 3600)
            var a = SourceEntry(id: "apple:1", source: .apple, title: "Reflection journal", start: first)
            a.kind = "Assignment"
            a.allDay = true
            let b = SourceEntry(id: "manual:1", source: .manual, title: "Reflection journal", start: last)
            #expect(Grouper.group([a, b], cal: cal).count == 1)
            let next = SourceEntry(id: "manual:2", source: .manual, title: "Reflection journal", start: last.addingTimeInterval(120))
            #expect(Grouper.group([a, next], cal: cal).count == 2)
        }
    }
}
