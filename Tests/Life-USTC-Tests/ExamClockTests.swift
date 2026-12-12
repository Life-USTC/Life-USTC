import XCTest
@testable import Life_USTC

final class ExamClockTests: XCTestCase {
    private let day = ISO8601DateFormatter().date(from: "2027-01-08T00:00:00+08:00")!

    func testOvernightEndIsOnTheFollowingCampusDay() {
        let exam = ExamClock(start: 2300, end: 100)
        XCTAssertEqual(exam.startDate(on: day), day.addingTimeInterval(23 * 3600))
        XCTAssertEqual(exam.completion(on: day), day.addingTimeInterval(25 * 3600))
        XCTAssertTrue(exam.isOvernight)
        XCTAssertTrue(exam.displayText.contains("23:00"))
        XCTAssertTrue(exam.displayText.contains("01:00"))
    }

    func testMidnightAndEqualClocksArePublishedTimes() {
        let midnight = ExamClock(start: 0, end: 0)
        XCTAssertEqual(midnight.startDate(on: day), day)
        XCTAssertEqual(midnight.endDate(on: day), day)
        XCTAssertFalse(midnight.isOvernight)
        XCTAssertEqual(midnight.displayText, "00:00 – 00:00")
        XCTAssertEqual(ExamClock(start: 2300, end: 0).endDate(on: day), day.addingTimeInterval(86400))
    }

    func testIncompleteClocksDoNotPublishTheFilteringBoundary() {
        for start in [nil, 1400] as [Int?] {
            let exam = ExamClock(start: start, end: nil)
            XCTAssertNil(exam.endDate(on: day))
            XCTAssertEqual(exam.completion(on: day), day.addingTimeInterval(86400 - 0.001))
            XCTAssertFalse(exam.displayText.contains("00:00"))
            XCTAssertFalse(exam.displayText.contains("23:59"))
            XCTAssertEqual(exam.displayText.contains("14:00"), start != nil)
        }
        let endOnly = ExamClock(start: nil, end: 815)
        XCTAssertNil(endOnly.startDate(on: day))
        XCTAssertEqual(endOnly.completion(on: day), day.addingTimeInterval(8 * 3600 + 15 * 60))
        XCTAssertTrue(endOnly.displayText.contains("08:15"))
        XCTAssertFalse(endOnly.displayText.contains("00:00"))
    }

    func testAllDayExportKeepsTheCampusDateAcrossTimeZonesAndDST() throws {
        let formatter = ISO8601DateFormatter()
        let pacific = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let start = try XCTUnwrap(formatter.date(from: "2027-03-14T00:00:00+08:00"))
        let local = try XCTUnwrap(ProductCalendar.dayForExport(containing: start, in: pacific))
        XCTAssertEqual(local.start, formatter.date(from: "2027-03-14T00:00:00-08:00"))
        XCTAssertEqual(local.end, formatter.date(from: "2027-03-15T00:00:00-07:00"))
        XCTAssertEqual(ProductCalendar.dayForExport(containing: start, in: utc)?.start,
                       formatter.date(from: "2027-03-14T00:00:00Z"))
        XCTAssertEqual(ProductCalendar.dayForExport(containing: start, in: ProductCalendar.timeZone)?.start, start)
    }

    func testMalformedClocksStayUnknown() {
        for invalid in [-1, 60, 1260, 2400, Int.max] {
            let exam = ExamClock(start: invalid, end: invalid)
            XCTAssertNil(exam.startDate(on: day))
            XCTAssertNil(exam.endDate(on: day))
        }
    }
}
