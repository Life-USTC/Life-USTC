import Foundation
import XCTest
@testable import Life_USTC

final class CurriculumTimingTests: XCTestCase {
    private let english = Locale(identifier: "en_US")
    private let chinese = Locale(identifier: "zh_Hans_CN")

    private func date(_ timestamp: String) -> Date {
        ISO8601DateFormatter().date(from: timestamp)!
    }

    func testCardsAndChartUseTheSameCampusClock() {
        let morning = date("2026-09-16T23:50:00Z")
        XCTAssertEqual(ProductCalendar.clockLabel(for: morning), "07:50")
        XCTAssertEqual(ProductCalendar.minuteOfDay(morning), 470)
        XCTAssertEqual(ProductCalendar.weekdayLabel(for: morning, locale: english), "Thu")
        XCTAssertEqual(ProductCalendar.weekdayLabel(for: morning, locale: chinese), "周四")
        XCTAssertEqual(ProductCalendar.shortDayLabel(for: morning, locale: english), "Sep 17")
        XCTAssertEqual(ProductCalendar.shortDayLabel(for: morning, locale: chinese), "9月17日")
        let evening = date("2026-09-17T11:30:00Z")
        let behavior = CurriculumBehavior.ustc
        let position = behavior.convertTo(ProductCalendar.minuteOfDay(evening))
        XCTAssertTrue(behavior.shownTimes.contains(position))
        XCTAssertEqual(behavior.convertFrom(position), 19 * 60 + 30)
    }

    func testSemesterCoversItsFirstAndLastCampusDaysAndRejectsReversedDates() {
        let semester = Semester(
            jw_id: "301", name: "Fall",
            startDate: date("2026-09-17T09:45:00+08:00"), endDate: date("2026-09-20T00:00:00+08:00")
        )
        XCTAssertFalse(semester.containsCampusDay(date("2026-09-16T15:59:59Z")))
        XCTAssertTrue(semester.containsCampusDay(date("2026-09-16T16:00:00Z")))
        XCTAssertTrue(semester.containsCampusDay(date("2026-09-20T15:59:59Z")))
        XCTAssertFalse(semester.containsCampusDay(date("2026-09-20T16:00:00Z")))

        semester.endDate = semester.startDate.addingTimeInterval(-1)
        XCTAssertFalse(semester.containsCampusDay(semester.startDate))
        semester.endDate = Date(timeIntervalSince1970: 0)
        XCTAssertFalse(semester.containsCampusDay(semester.startDate))
    }

    func testWeekendPreferenceChangesOnlyTheVisibleColumns() {
        let sunday = date("2026-12-12T16:00:00Z")
        let monday = date("2026-12-13T16:00:00Z")
        let before = ProductCalendar.weekDays(containing: sunday.addingTimeInterval(-1), hideWeekend: false)
        XCTAssertEqual(before.last, sunday.addingTimeInterval(-86400))
        let week = ProductCalendar.weekDays(containing: sunday, hideWeekend: false)
        XCTAssertEqual(week.map { ProductCalendar.weekdayLabel(for: $0, locale: english) },
                       ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"])
        XCTAssertEqual(week, ProductCalendar.weekDays(containing: monday, hideWeekend: false))
        let weekdays = ProductCalendar.weekDays(containing: monday, hideWeekend: true)
        XCTAssertEqual(weekdays.first, monday)
        XCTAssertEqual(weekdays.map { ProductCalendar.weekdayLabel(for: $0, locale: chinese) },
                       ["周一", "周二", "周三", "周四", "周五"])
        XCTAssertEqual(ProductCalendar.clockLabel(for: monday.addingTimeInterval(-1)), "23:59")
        XCTAssertEqual(ProductCalendar.clockLabel(for: monday), "00:00")
    }

    func testLectureLabelsKeepTheDayTimeRoomAndTeacherWhenReadWithoutTheGrid() {
        let lecture = Lecture(
            startDate: date("2026-09-17T11:30:00Z"), endDate: date("2026-09-17T13:55:00Z"),
            name: "Studio", location: "GH-206", teacherName: "Li"
        )
        XCTAssertEqual(lecture.timeRangeLabel(locale: english), "19:30 – 21:55")
        XCTAssertEqual(lecture.timeRangeLabel(locale: english, separator: " –\n"), "19:30 –\n21:55")
        for (locale, weekday) in [(english, "Thu"), (chinese, "周四")] {
            let label = lecture.spokenSummary(locale: locale)
            for field in ["Studio", weekday, "19:30 – 21:55", "GH-206", "Li"] {
                XCTAssertTrue(label.contains(field), "Missing \(field) from \(label)")
            }
        }
        let late = Lecture(
            startDate: date("2026-09-17T15:00:00Z"), endDate: date("2026-09-17T16:00:00Z"), name: "Lab"
        )
        XCTAssertEqual(late.timeRangeLabel(locale: chinese), "23:00 – 9月18日 00:00")
        XCTAssertEqual(late.timeRangeLabel(locale: chinese, separator: " –\n"), "23:00 –\n9月18日 00:00")
        XCTAssertTrue(late.spokenSummary(locale: english).hasSuffix("23:00 – Sep 18 00:00"))
    }

    func testCompressedBreaksMaintainOrderAndPreserveEveryAxisLabel() {
        let behavior = CurriculumBehavior.ustc
        let minutes = (0..<1440).map(behavior.convertTo)
        XCTAssertEqual(minutes, minutes.sorted())
        XCTAssertEqual(behavior.shownTimes.map(behavior.convertFrom), [470, 585, 680, 840, 955, 1050, 1170, 1265])
        XCTAssertEqual(behavior.highLightTimes.map(behavior.convertFrom), [730, 1100, 1315])
        XCTAssertEqual(behavior.convertTo(840) - behavior.convertTo(730), 5)
        XCTAssertEqual(behavior.convertTo(1170) - behavior.convertTo(1100), 5)
    }

    func testChartUsesAnEdgeMarkerInsteadOfInventingAnOffGridDuration() {
        let behavior = CurriculumBehavior.ustc
        let start = date("2026-09-17T09:45:00+08:00")
        let end = date("2026-09-17T12:10:00+08:00")
        let dawn = date("2026-09-17T04:30:00+08:00")
        let night = date("2026-09-17T23:00:00+08:00")
        let tomorrow = date("2026-09-18T01:00:00+08:00")
        XCTAssertEqual(behavior.placement(start: start, end: end), .interval(585...730))
        XCTAssertEqual(behavior.placement(start: start, end: dawn), .marker(585))
        XCTAssertEqual(behavior.placement(start: dawn, end: start), .marker(behavior.chartBounds.lowerBound))
        XCTAssertEqual(behavior.placement(start: night, end: tomorrow), .marker(behavior.chartBounds.upperBound))
    }

    func testPublishedPeriodsWinAndZeroUnitsUseTheMeetingClock() {
        let start = date("2026-09-17T19:30:00+08:00")
        let end = date("2026-09-17T21:55:00+08:00")
        XCTAssertEqual(USTCTeachingPeriods.placement(start: start, end: end, first: 9, last: 10), 9...10)
        XCTAssertEqual(USTCTeachingPeriods.placement(start: start, end: end), 11...13)
        let customEnd = date("2026-09-17T21:00:00+08:00")
        XCTAssertEqual(USTCTeachingPeriods.placement(start: start, end: customEnd, first: 0, last: 0), 11...12)
        XCTAssertNil(USTCTeachingPeriods.published(first: 0, last: 0))
        XCTAssertEqual(USTCTeachingPeriods.placement(start: start, end: end, first: 10), 10...13)
        XCTAssertEqual(USTCTeachingPeriods.placement(start: start, end: end, last: 12), 11...12)
    }

    func testOnlyThePlacementIsBoundedForInvalidAndOffGridIntervals() {
        let dawn = date("2026-09-17T05:30:00+08:00")
        let night = date("2026-09-17T23:15:00+08:00")
        let midnight = date("2026-09-18T00:00:00+08:00")
        XCTAssertEqual(USTCTeachingPeriods.placement(start: dawn, end: night, first: -1, last: 99), 1...13)
        XCTAssertEqual(USTCTeachingPeriods.placement(start: night, end: midnight), 13...13)
        XCTAssertEqual(USTCTeachingPeriods.placement(start: night, end: dawn), 13...13)
        let atThird = date("2026-09-17T09:45:00+08:00")
        let lecture = Lecture(startDate: dawn, endDate: atThird, name: "Studio", startIndex: 0, endIndex: 0)
        XCTAssertEqual(lecture.gridPeriods, 1...2)
        XCTAssertEqual(lecture.startDate, dawn)
        XCTAssertEqual(lecture.endDate, atThird)
        XCTAssertEqual(lecture.startIndex, 0)
        XCTAssertEqual(lecture.endIndex, 0)
    }

    func testWidgetOrdersOngoingAndUpcomingLecturesBeforeThoseAlreadyEnded() {
        let now = date("2026-09-17T09:45:00+08:00")
        let ended = Lecture(startDate: now.addingTimeInterval(-3600), endDate: now, name: "Ended")
        let current = Lecture(startDate: now, endDate: now.addingTimeInterval(3600), name: "Current")
        let next = Lecture(startDate: now.addingTimeInterval(3600), endDate: now.addingTimeInterval(7200), name: "Next")
        let lectures = [next, ended, current]
        XCTAssertEqual(lectures.staged(at: now).map(\.name), ["Current", "Next", "Ended"])
        XCTAssertEqual(lectures.staged(at: next.startDate).map(\.name), ["Next", "Current", "Ended"])
    }
}
