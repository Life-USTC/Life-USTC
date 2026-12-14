import SwiftUI
import UIKit
import XCTest
@testable import Life_USTC

final class LearningRowRenderingTests: XCTestCase {
    func testGradeAndCreditLabelsAreAvailableInBothLanguages() throws {
        try checkLabels(["Grade", "Grade point", "Grade unavailable", "Credits %@", "Course code %@"])
    }

    func testActivitySyncLabelsAreAvailableInBothLanguages() throws {
        try checkLabels([
            "Last synced %@ (Shanghai)", "Last listed %@ (Shanghai)",
            "Last sync time unavailable", "Activity details may be out of date.", "Catalog status unknown"
        ])
    }

    private func checkLabels(_ keys: [String]) throws {
        let app = Bundle(for: AppDelegate.self)
        for language in ["en", "zh-Hans"] {
            let folder = try XCTUnwrap(app.url(forResource: language, withExtension: "lproj"))
            let resources = try XCTUnwrap(Bundle(url: folder))
            for key in keys {
                let value = resources.localizedString(forKey: key, value: "<missing>", table: nil)
                XCTAssertNotEqual(value, "<missing>")
                XCTAssertEqual(value.contains("%@"), key.contains("%@"))
                if language == "zh-Hans" { XCTAssertNotEqual(value, key) }
            }
        }
    }

    @MainActor
    func testGradeRowsWrapLongTitlesAndLargeValues() throws {
        let title = "Topics in probability and mathematical statistics 概率与数理统计专题"
        let entry = grade(title: title, code: "MATH-EXPERIMENTAL-2026", score: "98", point: 4.3)
        let ordinary = grade(title: "Algebra", code: "MATH", score: "98", point: 4.3)
        let compact = try render(ScoreEntryView(entry: entry, average: 3.5), width: 280)
        let short = try render(ScoreEntryView(entry: ordinary, average: 3.5), width: 280)
        let wide = try render(ScoreEntryView(entry: entry, average: 3.5), width: 700)
        XCTAssertGreaterThan(compact.size.height, short.size.height)
        XCTAssertGreaterThan(compact.size.height, wide.size.height)

        let missing = grade(title: "Studio", code: "ART", score: "", point: nil)
        let pass = grade(title: "Practice", code: "PE", score: "通过", point: nil)
        let low = grade(title: "Writing", code: "ENG", score: "85", point: 3.3)
        let sample = VStack(alignment: .leading, spacing: 12) {
            ForEach([entry, low, pass, missing], id: \.lessonCode) { item in
                ScoreEntryView(entry: item, average: 3.5)
            }
        }
        try checkSizesAndAppearances(sample, name: "grade-rows")
    }

    @MainActor
    func testAssignmentDeadlinesFitCompactWidthsAtLargeType() throws {
        let now = Date.now
        let title = "Project draft and annotated bibliography"
        let course = "Academic writing 学术写作"
        let near = Homework(title: title, courseName: course, dueDate: now.addingTimeInterval(3_600))
        let later = Homework(title: "Lab report", courseName: "Physics", dueDate: now.addingTimeInterval(4 * 86_400))
        let past = Homework(title: "Reading", courseName: "History", dueDate: now)
        let sample = VStack(alignment: .leading, spacing: 12) {
            BlackboardAssignmentRow(homework: near, date: now)
            BlackboardAssignmentRow(homework: later, date: now)
            BlackboardAssignmentRow(homework: past, date: now)
        }
        try checkSizesAndAppearances(sample, name: "assignment-rows")
    }

    @MainActor
    func testActivityDatesWrapAcrossYearsAtLargeType() throws {
        let fixture = """
        {
            "youngId": "workshop", "name": "New Year Workshop", "isActive": true,
            "upstreamOrganizerIds": [], "upstreamSponsorIds": [], "tagIds": [],
            "signupDepartmentIds": [], "allowedAttachmentTypes": [],
            "startAt": "2035-12-31T15:45:00Z", "endAt": "2035-12-31T16:15:00Z",
            "applyStartAt": "2035-09-16T01:00:00Z", "applyEndAt": "2035-09-16T03:00:00Z"
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let event = try decoder.decode(ServerYoungEvent.self, from: Data(fixture.utf8))
        let syncTime = try XCTUnwrap(event.endAt)
        let recent = YoungSourceFreshnessView(source: .init(status: "fresh", lastSyncedAt: syncTime))
        let stale = YoungSourceFreshnessView(source: .init(status: "stale", lastSyncedAt: syncTime))
        let recentImage = try render(recent, width: 280)
        let staleImage = try render(stale, width: 280)
        XCTAssertGreaterThan(staleImage.size.height, recentImage.size.height)
        let sample = VStack(alignment: .leading, spacing: 12) {
            recent
            stale
            YoungSourceFreshnessView(source: .init(status: "unknown", lastSyncedAt: nil))
            YoungEventRow(event: event, basis: .activity)
            YoungEventRow(event: event, basis: .registration)
        }
        try checkSizesAndAppearances(sample, name: "activity-dates")
    }

    @MainActor
    private func grade(title: String, code: String, score: String, point: Double?) -> ScoreEntry {
        ScoreEntry(
            courseName: title, courseCode: code, lessonCode: code + ".01",
            semesterID: "1", semesterName: "Spring", credit: 2.5, gpa: point, score: score
        )
    }

    @MainActor
    private func checkSizesAndAppearances(_ sample: some View, name: String) throws {
        for language in ["en", "zh-Hans"] {
            for scheme in [ColorScheme.light, .dark] {
                let row = sample.environment(\.locale, Locale(identifier: language))
                let regular = try render(row, width: 300, scheme: scheme)
                let large = try render(row, width: 300, scheme: scheme, size: .accessibility5)
                XCTAssertGreaterThan(large.size.height, regular.size.height)
                for (label, image) in [("regular", regular), ("largest", large)] {
                    let attachment = XCTAttachment(data: try XCTUnwrap(image.pngData()), uniformTypeIdentifier: "public.png")
                    attachment.name = "\(name)-\(language)-\(scheme)-\(label)"
                    attachment.lifetime = .keepAlways
                    add(attachment)
                }
            }
        }
    }

    @MainActor
    private func render(
        _ row: some View, width: CGFloat, scheme: ColorScheme = .light, size: DynamicTypeSize = .large
    ) throws -> UIImage {
        let renderer = ImageRenderer(content: row
            .frame(width: width, alignment: .leading)
            .padding(12)
            .background(scheme == .light ? Color.white : Color.black)
            .environment(\.colorScheme, scheme)
            .environment(\.dynamicTypeSize, size)
        )
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.uiImage)
        XCTAssertEqual(image.size.width, width + 24)
        XCTAssertGreaterThan(image.size.height, 24)
        return image
    }
}
