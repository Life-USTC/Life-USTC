import Foundation
import SwiftData
import XCTest
@testable import Life_USTC

final class DemoDataTests: XCTestCase {
    private func sample(at timestamp: String) throws -> ModelContext {
        let schema = SwiftDataStack.schema
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let instant = try XCTUnwrap(ProductCalendar.date(from: timestamp))
        DemoData.seed(ModelContext(container), at: instant)
        return ModelContext(container)
    }

    func testSemesterLabelsAndLecturesFollowTheShanghaiWeek() throws {
        for (timestamp, monday) in [
            ("2026-12-12T15:59:59Z", "2026-12-07 09:45"),
            ("2026-12-12T16:00:00Z", "2026-12-14 09:45"),
        ] {
            let context = try sample(at: timestamp)
            let semesters = try context.fetch(FetchDescriptor<Semester>())
            XCTAssertEqual(semesters.count, 2)
            let current = try XCTUnwrap(semesters.first { $0.jw_id == "251" })
            let previous = try XCTUnwrap(semesters.first { $0.jw_id == "241" })
            XCTAssertEqual(current.name, NSLocalizedString("Current semester", comment: ""))
            XCTAssertEqual(previous.name, NSLocalizedString("Previous semester", comment: ""))
            let day = ProductCalendar.dayStart(try XCTUnwrap(ProductCalendar.date(from: timestamp)))
            XCTAssertEqual(current.startDate, ProductCalendar.addingDays(-30, to: day))
            XCTAssertEqual(current.endDate, ProductCalendar.addingDays(120, to: day))
            XCTAssertLessThan(previous.endDate, day)
            let math = try XCTUnwrap(current.courses.first { $0.courseCode == "MATH1006" })
            XCTAssertEqual(math.lectures.count, 3)
            let first = try XCTUnwrap(math.lectures.map(\.startDate).min())
            XCTAssertEqual(ProductCalendar.dateTimeLabel(for: first), monday)
        }
    }

    func testNewYearSamplesShareOneReferenceDateAndKeepHistoricalGrades() throws {
        let context = try sample(at: "2026-12-31T16:00:00Z")
        let exams = try context.fetch(FetchDescriptor<Exam>())
        let homework = try context.fetch(FetchDescriptor<Homework>())
        let stories = try context.fetch(FetchDescriptor<Feed>())
        func labels(_ dates: [Date]) -> [String] {
            dates.sorted().map { ProductCalendar.dateTimeLabel(for: $0) }
        }
        XCTAssertEqual(labels(exams.map(\.startDate)), ["2026-12-31 14:00", "2027-01-08 09:00"])
        XCTAssertEqual(labels(homework.map(\.dueDate)), ["2027-01-03 20:00", "2027-01-06 20:00"])
        XCTAssertEqual(labels(stories.map(\.datePosted)), ["2026-12-26 00:00", "2026-12-30 00:00"])

        let grades = try XCTUnwrap(context.fetch(FetchDescriptor<ScoreSheet>()).first)
        XCTAssertEqual(Set(grades.entries.map(\.semesterName)), ["2024 春季学期", "2023 秋季学期"])
        XCTAssertEqual(grades.entries.count, 7)
        let courses = try context.fetch(FetchDescriptor<Course>())
        let source = try XCTUnwrap(context.fetch(FetchDescriptor<FeedSource>()).first)
        let descriptions = courses.compactMap(\.detailText) + exams.map(\.detailText)
            + stories.compactMap(\.detailText) + [source.detailText, grades.additionalMessage].compactMap { $0 }
        XCTAssertEqual(descriptions.count, 12)
        XCTAssertTrue(descriptions.allSatisfy { !$0.isEmpty && !$0.contains(" - -") })
    }
}
