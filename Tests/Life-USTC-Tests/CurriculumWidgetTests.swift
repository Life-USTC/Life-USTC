import SwiftData
import XCTest
@testable import Life_USTC

final class CurriculumWidgetTests: XCTestCase {
    private func date(_ timestamp: String) -> Date {
        ISO8601DateFormatter().date(from: timestamp)!
    }

    func testWidgetTimelineIncludesTheNextCampusDayAndExactMeetingBoundaries() {
        let now = date("2026-12-12T15:00:00Z")
        let sunday = date("2026-12-12T16:00:00Z")
        let morning = date("2026-12-12T23:50:00Z")
        let end = date("2026-12-13T01:25:00Z")
        XCTAssertEqual(ProductCalendar.widgetDates(at: now, changes: []), [now, sunday])
        let changes = [end, morning, morning, sunday, now, now.addingTimeInterval(-1), sunday.addingTimeInterval(86400)]
        XCTAssertEqual(ProductCalendar.widgetDates(at: now, changes: changes), [now, sunday, morning, end])
    }

    @MainActor
    func testDayWeekAndNextQueriesUseTheEntryDateEvenWhenPrerendered() throws {
        let schema = Schema([Curriculum.self, Semester.self, Course.self, Lecture.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = ModelContext(container)
        let sunday = date("2026-12-12T16:00:00Z")
        let monday = date("2026-12-13T16:00:00Z")
        let followingWeek = date("2026-12-19T16:00:00Z")
        let nextMorning = date("2026-12-19T23:50:00Z")
        let saturday = sunday.addingTimeInterval(-3600)
        for (name, start) in [("Saturday", saturday), ("Sunday", sunday), ("Monday", monday), ("Next week", nextMorning)] {
            context.insert(Lecture(startDate: start, endDate: start.addingTimeInterval(3600), name: name))
        }
        try context.save()

        func names(_ kind: CurriculumWidgetKind, at date: Date) throws -> [String] {
            try context.fetch(kind.descriptor(at: date)).map(\.name)
        }
        XCTAssertEqual(try names(.today, at: sunday.addingTimeInterval(-1)), ["Saturday"])
        XCTAssertEqual(try names(.today, at: sunday), ["Sunday"])
        XCTAssertEqual(try names(.today, at: monday), ["Monday"])
        XCTAssertEqual(try names(.week, at: sunday), ["Sunday", "Monday"])
        XCTAssertEqual(try names(.week, at: followingWeek), ["Next week"])
        for (date, expected) in [
            (saturday, ["Saturday"]), (sunday, ["Sunday", "Monday"]), (followingWeek, ["Next week"])
        ] {
            let request = Lecture.scheduled(startingIn: ProductCalendar.weekRange(containing: date))
            XCTAssertEqual(try context.fetch(request).map(\.name), expected)
        }
        XCTAssertEqual(try names(.next, at: sunday.addingTimeInterval(-1)), ["Saturday"])
        XCTAssertEqual(try names(.next, at: sunday), ["Sunday"])
        XCTAssertEqual(try names(.next, at: sunday.addingTimeInterval(3599)), ["Sunday"])
        XCTAssertEqual(try names(.next, at: sunday.addingTimeInterval(3600)), ["Monday"])

        let emptyEvening = followingWeek.addingTimeInterval(-3600)
        let morningEnd = nextMorning.addingTimeInterval(3600)
        let timeline = try CurriculumWidgetKind.timelineDates(at: emptyEvening, in: context)
        XCTAssertEqual(timeline, [emptyEvening, followingWeek, nextMorning, morningEnd])
        XCTAssertEqual(try timeline.map { try names(.today, at: $0) }, [[], ["Next week"], ["Next week"], ["Next week"]])
        XCTAssertEqual(try timeline.map { try names(.next, at: $0) }, [["Next week"], ["Next week"], ["Next week"], []])
    }
}
