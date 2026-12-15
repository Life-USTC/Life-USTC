import Foundation
import XCTest
@testable import Life_USTC

final class CurriculumWeekNavigationTests: XCTestCase {
    private func date(_ value: String) throws -> Date {
        try XCTUnwrap(ProductCalendar.date(from: value))
    }

    func testChoosingTodayFollowsShanghaiSundayAgain() throws {
        let saturday = try date("2026-12-12T15:59:59Z")
        var week = CurriculumWeekNavigation(now: saturday)
        XCTAssertTrue(week.isCurrent)
        week.move(byWeeks: -1)
        XCTAssertEqual(week.date, try date("2026-12-05T15:59:59Z"))
        XCTAssertFalse(week.isCurrent)
        let sunday = saturday.addingTimeInterval(1)
        week.updateClock(sunday)
        XCTAssertEqual(week.date, try date("2026-12-05T15:59:59Z"))
        week.showToday()
        XCTAssertEqual(week.date, sunday)
        XCTAssertTrue(week.isCurrent)
        week.updateClock(try date("2027-01-01"))
        XCTAssertEqual(week.date, try date("2027-01-01"))
    }

    func testReturningToThisWeekByMovingOrWaitingResumesFollowingTheClock() throws {
        var week = CurriculumWeekNavigation(now: try date("2026-12-12T15:59:59Z"))
        week.move(byWeeks: 1)
        week.move(byWeeks: -1)
        XCTAssertTrue(week.isCurrent)
        week.move(byWeeks: 1)
        XCTAssertFalse(week.isCurrent)
        week.updateClock(try date("2026-12-12T16:00:00Z"))
        XCTAssertTrue(week.isCurrent)
        week.updateClock(try date("2026-12-20"))
        XCTAssertEqual(week.date, try date("2026-12-20"))
    }

    func testBothLanguagesNameTheTwoYearsOfACampusWeek() throws {
        let week = CurriculumWeekNavigation(now: try date("2026-12-26T16:00:00Z"))
        let english = week.label(locale: Locale(identifier: "en_US"))
        XCTAssertTrue(english.contains("Dec") && english.contains("Jan"), english)
        XCTAssertEqual(english.split { !$0.isNumber }.compactMap { Int($0) }, [27, 2026, 2, 2027])
        let chinese = week.label(locale: Locale(identifier: "zh_CN"))
        XCTAssertTrue(chinese.contains("2026年12月27日"), chinese)
        XCTAssertTrue(chinese.contains("2027年1月2日"), chinese)
    }

    func testOnlyHorizontalTimetableSwipesMoveByOneWeek() throws {
        let today = try date("2026-12-30")
        var week = CurriculumWeekNavigation(now: today)
        week.swipe(from: 3, translation: CGSize(width: 130, height: 0))
        XCTAssertEqual(week.date, today)
        week.swipe(from: 80, translation: CGSize(width: -25, height: 300))
        XCTAssertEqual(week.date, today)
        week.swipe(from: 80, translation: CGSize(width: 19, height: 0))
        XCTAssertTrue(week.isCurrent)
        week.swipe(from: 270, translation: CGSize(width: -240, height: 6))
        XCTAssertEqual(week.date, try date("2027-01-06"))
        week.swipe(from: 50, translation: CGSize(width: 160, height: -2))
        XCTAssertTrue(week.isCurrent)
        XCTAssertEqual(week.date, today)
    }
}
