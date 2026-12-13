import XCTest
@testable import Life_USTC

final class ExamClockTests: XCTestCase {
    private let day = ISO8601DateFormatter().date(from: "2027-01-08T00:00:00+08:00")!

    func testDemoExamsKeepTheirCampusDatesAndClocks() throws {
        let now = day.addingTimeInterval(5 * 60)
        let exams = DemoData.exams(relativeTo: now).staged(at: now)
        XCTAssertEqual(exams.map(\.courseName), ["大学物理 B1", "数学分析 B1"])

        let physics = try XCTUnwrap(exams.first)
        let calculus = try XCTUnwrap(exams.last)
        let formatter = ISO8601DateFormatter()
        XCTAssertEqual(physics.publishedStart, formatter.date(from: "2027-01-15T09:00:00+08:00"))
        XCTAssertEqual(physics.publishedEnd, formatter.date(from: "2027-01-15T11:00:00+08:00"))
        XCTAssertEqual(calculus.publishedStart, formatter.date(from: "2027-01-07T14:00:00+08:00"))
        XCTAssertEqual(calculus.publishedEnd, formatter.date(from: "2027-01-07T16:30:00+08:00"))
        XCTAssertFalse(calculus.clock.isOvernight)
    }

    func testSchoolRowsSeparateCalendarDigitsFromOptionalClocks() throws {
        let startOnly = try XCTUnwrap(USTCExamSchedule("2027-01-08 08:30"))
        XCTAssertEqual(startOnly.day, day)
        XCTAssertEqual(startOnly.clock.start, 830)
        XCTAssertNil(startOnly.clock.end)
        XCTAssertEqual(startOnly.clock.completion(on: day), day.addingTimeInterval(86_399.999))

        let endOnly = try XCTUnwrap(USTCExamSchedule("2027-01-08 - 10:45"))
        XCTAssertNil(endOnly.clock.start)
        XCTAssertEqual(endOnly.clock.end, 1045)
        let dateOnly = try XCTUnwrap(USTCExamSchedule("2027-01-08"))
        XCTAssertNil(dateOnly.clock.start)
        XCTAssertNil(dateOnly.clock.end)
        XCTAssertNil(USTCExamSchedule("待定"))
        XCTAssertNil(USTCExamSchedule("2027-02-29 08:30-10:00"))
    }

    func testSchoolRowsPreserveMidnightAndOvernightRanges() throws {
        let ordinary = try XCTUnwrap(USTCExamSchedule("2027-01-08 14:00-16:00"))
        XCTAssertEqual(ordinary.clock.start, 1400)
        XCTAssertEqual(ordinary.clock.end, 1600)
        let overnight = try XCTUnwrap(USTCExamSchedule(" 2027-01-08 星期五 23:00 – 00:00 "))
        XCTAssertEqual(overnight.clock.startDate(on: day), day.addingTimeInterval(23 * 3600))
        XCTAssertEqual(overnight.clock.endDate(on: day), day.addingTimeInterval(24 * 3600))
        let incomplete = try XCTUnwrap(USTCExamSchedule("2027-01-08 0：00至待定"))
        XCTAssertEqual(incomplete.clock.start, 0)
        XCTAssertNil(incomplete.clock.end)
    }

    func testOvernightEndIsOnTheFollowingCampusDay() {
        let exam = CampusTimeRange(start: 2300, end: 100)
        XCTAssertEqual(exam.startDate(on: day), day.addingTimeInterval(23 * 3600))
        XCTAssertEqual(exam.completion(on: day), day.addingTimeInterval(25 * 3600))
        XCTAssertTrue(exam.isOvernight)
        XCTAssertTrue(exam.displayText.contains("23:00"))
        XCTAssertTrue(exam.displayText.contains("01:00"))
    }

    func testMidnightAndEqualClocksArePublishedTimes() {
        let midnight = CampusTimeRange(start: 0, end: 0)
        XCTAssertEqual(midnight.startDate(on: day), day)
        XCTAssertEqual(midnight.endDate(on: day), day)
        XCTAssertFalse(midnight.isOvernight)
        XCTAssertEqual(midnight.displayText, "00:00 – 00:00")
        XCTAssertEqual(CampusTimeRange(start: 2300, end: 0).endDate(on: day), day.addingTimeInterval(86400))
    }

    func testWidgetDatesIncludeOnlyUpcomingChangesAndCampusMidnight() {
        let now = day.addingTimeInterval(22 * 3600)
        let start = day.addingTimeInterval(23 * 3600)
        let midnight = day.addingTimeInterval(24 * 3600)
        let end = day.addingTimeInterval(25 * 3600)
        let later = day.addingTimeInterval(48 * 3600)
        XCTAssertEqual(ProductCalendar.widgetDates(at: now, changes: []), [now, midnight])
        XCTAssertEqual(ProductCalendar.widgetDates(at: now, changes: [end, later, day, start, start, now, midnight]),
                       [now, start, midnight, end])
    }

    func testIncompleteClocksDoNotPublishTheFilteringBoundary() {
        for start in [nil, 1400] as [Int?] {
            let exam = CampusTimeRange(start: start, end: nil)
            XCTAssertNil(exam.endDate(on: day))
            XCTAssertEqual(exam.completion(on: day), day.addingTimeInterval(86400 - 0.001))
            XCTAssertFalse(exam.displayText.contains("00:00"))
            XCTAssertFalse(exam.displayText.contains("23:59"))
            XCTAssertEqual(exam.displayText.contains("14:00"), start != nil)
        }
        let endOnly = CampusTimeRange(start: nil, end: 815)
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
            let exam = CampusTimeRange(start: invalid, end: invalid)
            XCTAssertNil(exam.startDate(on: day))
            XCTAssertNil(exam.endDate(on: day))
        }
    }
}
