import SwiftUI
import UIKit
import XCTest
@testable import Life_USTC

final class CurriculumChartRenderingTests: XCTestCase {
    private let referenceDate = ISO8601DateFormatter().date(from: "2026-10-19T08:00:00+08:00")!

    @MainActor
    func testEmptyWeekRendersWithoutAppSchoolInitialization() throws {
        try assertRendersWithoutSelectedSchool(lectures: [])
    }

    @MainActor
    func testScheduledWeekRendersWithoutAppSchoolInitialization() throws {
        let lecture = Lecture(
            startDate: referenceDate,
            endDate: referenceDate.addingTimeInterval(90 * 60),
            name: "Calculus",
            location: "East 2201",
            startIndex: 1,
            endIndex: 2
        )
        try assertRendersWithoutSelectedSchool(lectures: [lecture])
    }

    @MainActor
    func testOffGridMeetingRendersWithoutExtendingTheChartDay() throws {
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-10-19T23:30:00+08:00"))
        let lecture = Lecture(startDate: start, endDate: start.addingTimeInterval(3600), name: "Studio")
        try assertRendersWithoutSelectedSchool(lectures: [lecture])
    }

    @MainActor
    func testVerticalGridRendersAnEveningMeetingAtBothWeekendSettings() throws {
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-10-19T19:30:00+08:00"))
        let lecture = Lecture(startDate: start, endDate: start.addingTimeInterval(145 * 60), name: "Studio")
        XCTAssertEqual(lecture.gridPeriods, 11...13)
        for hideWeekend in [true, false] {
            let renderer = ImageRenderer(content: CurriculumWeekViewVertical(
                lectures: [lecture], referenceDate: start, hideWeekend: .constant(hideWeekend)
            ).frame(width: 375, height: 650))
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width, 375)
            XCTAssertEqual(image.height, 650)
        }
    }

    @MainActor
    func testWeekendOnlyAndEmptyWeeksHaveDistinctStates() throws {
        let sunday = try XCTUnwrap(ProductCalendar.date(from: "2026-10-17T16:30:00Z"))
        let saturday = ProductCalendar.addingDays(6, to: sunday)
        func lecture(_ start: Date) -> Lecture {
            Lecture(startDate: start, endDate: start.addingTimeInterval(3600), name: "Studio")
        }
        func contents(_ dates: [Date], hideWeekend: Bool = true) -> CurriculumWeekContents {
            CurriculumWeekContents(
                lectures: dates.map(lecture), referenceDate: referenceDate, hideWeekend: hideWeekend
            )
        }
        XCTAssertEqual(contents([]).state, .empty)
        XCTAssertEqual(contents([ProductCalendar.addingDays(7, to: sunday)]).state, .empty)
        XCTAssertEqual(contents([sunday, saturday]).state, .weekendHidden)
        XCTAssertEqual(contents([sunday, referenceDate]).state, .visible)
        let expanded = contents([sunday, saturday], hideWeekend: false)
        XCTAssertEqual(expanded.state, .visible)
        XCTAssertEqual(expanded.days.first, ProductCalendar.dayStart(sunday))
        XCTAssertEqual(expanded.days.last, ProductCalendar.dayStart(saturday))
        XCTAssertEqual(expanded.byDay[ProductCalendar.dayStart(sunday)]?.count, 1)
    }

    @MainActor
    func testAccessibleAgendaIncludesTheFullOvernightLectureInBothLanguages() throws {
        let start = try XCTUnwrap(ProductCalendar.date(from: "2026-10-19T23:30:00+08:00"))
        let meeting = Lecture(
            startDate: start, endDate: start.addingTimeInterval(3600),
            name: "Introduction to Experimental Physics", location: "East 2201", teacherName: "周老师"
        )
        for language in ["en", "zh-Hans"] {
            let agenda = CurriculumWeekViewVertical(
                lectures: [meeting], referenceDate: start, hideWeekend: .constant(true)
            )
            .frame(width: 320)
            .environment(\.locale, Locale(identifier: language))
            .environment(\.dynamicTypeSize, .accessibility5)
            .environment(\.colorScheme, .light)
            .background(.white)
            let renderer = ImageRenderer(content: agenda)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.uiImage)
            XCTAssertGreaterThan(image.size.height, 320)
            let screenshot = XCTAttachment(data: try XCTUnwrap(image.pngData()), uniformTypeIdentifier: "public.png")
            screenshot.name = "curriculum-week-agenda-\(language)"
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }
    }

    @MainActor
    func testWeekHeaderWrapsAtLargeTypeInBothLanguages() throws {
        let start = try XCTUnwrap(ProductCalendar.date(from: "2026-12-20"))
        var week = CurriculumWeekNavigation(now: start)
        week.move(byWeeks: 1)
        for (language, name) in [("en", "Current semester"), ("zh-Hans", "当前学期")] {
            let semester = Semester(
                jw_id: "1", name: name, startDate: start,
                endDate: ProductCalendar.addingDays(60, to: start)
            )
            var heights: [CGFloat] = []
            for size in [DynamicTypeSize.large, .accessibility5] {
                let header = CurriculumWeekHeader(week: .constant(week), semester: semester)
                    .frame(width: 320)
                    .environment(\.locale, Locale(identifier: language))
                    .environment(\.dynamicTypeSize, size)
                    .environment(\.colorScheme, .light)
                    .background(.white)
                let renderer = ImageRenderer(content: header)
                renderer.scale = 2
                let image = try XCTUnwrap(renderer.uiImage)
                XCTAssertGreaterThanOrEqual(image.size.height, 44)
                heights.append(image.size.height)
                let screenshot = XCTAttachment(data: try XCTUnwrap(image.pngData()), uniformTypeIdentifier: "public.png")
                screenshot.name = "curriculum-week-header-\(language)-\(size == .large ? "regular" : "largest")"
                screenshot.lifetime = .keepAlways
                add(screenshot)
            }
            XCTAssertGreaterThan(heights[1], heights[0])
        }
    }

    @MainActor
    private func assertRendersWithoutSelectedSchool(lectures: [Lecture]) throws {
        let previousSchool: School? = SchoolSystem.current
        SchoolSystem.current = nil
        defer { SchoolSystem.current = previousSchool }

        let renderer = ImageRenderer(content: CurriculumChartView(
            lectures: lectures,
            referenceDate: referenceDate,
            behavior: .ustc
        ).frame(width: 720, height: 320))
        renderer.scale = 1

        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width, 720)
        XCTAssertEqual(image.height, 320)
        XCTAssertNil(SchoolSystem.current)
    }
}
