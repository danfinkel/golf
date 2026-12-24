import XCTest
@testable import TrackManKit

final class FeedAgeTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func allowedFrom(_ month: Int, _ year: Int) -> Date? {
        FeedAge.allowedFrom(month: month, year: year, now: day(2026, 12, 22), calendar: calendar)
    }

    func testAdultsAreAllowed() throws {
        XCTAssertLessThan(try XCTUnwrap(allowedFrom(6, 1985)), day(2026, 12, 22))
    }

    func testTheMonthSomeoneTurnsThirteenIsStillTooEarly() {
        // Born some day in December 2013: may not be 13 until the 31st.
        XCTAssertEqual(allowedFrom(12, 2013), day(2027, 1, 1))
        XCTAssertEqual(allowedFrom(11, 2013), day(2026, 12, 1))
    }

    func testChildrenAreAllowedOnceOldEnough() {
        XCTAssertEqual(allowedFrom(3, 2016), day(2029, 4, 1))
    }

    func testImpossibleBirthdaysAreRefused() {
        XCTAssertNil(allowedFrom(0, 1985))
        XCTAssertNil(allowedFrom(13, 1985))
        XCTAssertNil(allowedFrom(1, 2027))
        XCTAssertNil(allowedFrom(6, 85))
        XCTAssertNil(FeedAge.allowedFrom(month: 7, year: 2026, now: day(2026, 6, 15), calendar: calendar))
        XCTAssertNotNil(allowedFrom(12, 2026))
    }
}
