import Foundation
import Testing
@testable import Listy

// When a reminder before a deadline comes up, and what it says then.
extension ListyUnitTests {
    struct ReminderTests {
        var cal: Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = TimeZone(identifier: "America/New_York")!
            return c
        }

        func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
            cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
        }

        /// A task without a time is due at the midnight that ends its day. A day before that used to be midnight as well.
        @Test func testATaskWithoutATimeIsBroughtUpTheMorningBefore() {
            let due = at(2026, 12, 19)
            let moment = Reminders.moment(86_400, due: due, allDay: true, cal: cal)
            #expect(moment == at(2026, 12, 17, 9), "for Friday the 18th: Thursday morning")
            let words = Reminders.words(start: at(2026, 12, 18), due: due, allDay: true, at: moment, cal: cal, fmt: Fmt(tz: cal.timeZone))
            #expect(words == "Due tomorrow")
        }

        @Test func testATaskWithATimeIsBroughtUpADayBeforeToTheMinute() {
            #expect(Reminders.moment(86_400, due: at(2026, 12, 18, 15, 30), allDay: false, cal: cal) == at(2026, 12, 17, 15, 30))
            // The clocks go forward in the night of 14 March 2027: that day has 23 hours.
            #expect(Reminders.moment(86_400, due: at(2027, 3, 14, 15), allDay: false, cal: cal) == at(2027, 3, 13, 15))
            #expect(Reminders.moment(86_400, due: at(2027, 3, 15), allDay: true, cal: cal) == at(2027, 3, 13, 9))
        }

        @Test func testAnHourBeforeStaysAnHourBefore() {
            #expect(Reminders.moment(3600, due: at(2026, 12, 18, 15), allDay: false, cal: cal) == at(2026, 12, 18, 14))
            #expect(Reminders.moment(3600, due: at(2026, 12, 19), allDay: true, cal: cal) == at(2026, 12, 18, 23))
        }
    }
}
