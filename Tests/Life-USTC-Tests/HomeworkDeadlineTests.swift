import XCTest
@testable import Life_USTC

final class HomeworkDeadlineTests: XCTestCase {
    private let midnight = ISO8601DateFormatter().date(from: "2026-12-14T00:00:00+08:00")!

    private func assignment(_ title: String, offset: TimeInterval) -> Homework {
        Homework(title: title, courseName: "Practice", dueDate: midnight.addingTimeInterval(offset))
    }

    func testDeadlineUsesTheMondayCampusClockInBothLanguages() {
        let item = assignment("Reading", offset: 300)
        let wallClock = ISO8601DateFormatter().date(from: "2026-12-14T00:05:00Z")!
        for locale in [Locale(identifier: "en_US"), Locale(identifier: "zh_CN")] {
            let expected = wallClock.formatted(Date.FormatStyle(
                date: .abbreviated, time: .shortened, locale: locale,
                calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(secondsFromGMT: 0)!
            ))
            XCTAssertEqual(item.deadlineLabel(locale: locale), expected)
        }
    }

    func testEqualDeadlinesMoveTogetherExactlyOnce() {
        let first = assignment("A", offset: 300)
        let second = assignment("B", offset: 300)
        let rows = [assignment("Past", offset: -1), first, second, assignment("Next", offset: 600)]
        let before = first.dueDate.addingTimeInterval(-0.001)
        let initial = HomeworkSchedule(sortedByDeadline: rows, at: before)
        XCTAssertEqual(initial.rows.map(\.title), ["A", "B", "Next", "Past"])
        XCTAssertEqual(initial.nextUpdate, first.dueDate)
        XCTAssertFalse(first.deadlinePassed(at: before))

        let atDeadline = HomeworkSchedule(sortedByDeadline: rows, at: first.dueDate)
        XCTAssertTrue(first.deadlinePassed(at: first.dueDate))
        XCTAssertEqual(atDeadline.rows.map(\.title), ["Next", "B", "A", "Past"])
        XCTAssertEqual(atDeadline.nextUpdate, midnight.addingTimeInterval(600))
    }

    func testUrgencyChangesAtCampusMidnightBeforeTheNextDeadline() {
        let item = assignment("Later", offset: 86_400 + 300)
        let sunday = midnight.addingTimeInterval(-1)
        XCTAssertEqual(item.daysLeft(at: sunday), 2)
        XCTAssertEqual(item.daysLeft(at: midnight), 1)
        XCTAssertEqual(HomeworkSchedule(sortedByDeadline: [item], at: sunday).nextUpdate, midnight)
        XCTAssertEqual(HomeworkSchedule(sortedByDeadline: [item], at: midnight).nextUpdate,
                       midnight.addingTimeInterval(86_400))
    }

    func testResumingAfterAllDeadlinesKeepsTheLatestFirstWithoutAnotherWakeup() {
        let rows = [assignment("First", offset: -1), assignment("Second", offset: 0)]
        let schedule = HomeworkSchedule(sortedByDeadline: rows, at: midnight.addingTimeInterval(30))
        XCTAssertEqual(schedule.rows.map(\.title), ["Second", "First"])
        XCTAssertNil(schedule.nextUpdate)
        let empty = HomeworkSchedule(sortedByDeadline: [], at: midnight)
        XCTAssertTrue(empty.rows.isEmpty)
        XCTAssertNil(empty.nextUpdate)
    }
}
