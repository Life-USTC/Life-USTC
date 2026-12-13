import SwiftUI
import XCTest
@testable import Life_USTC

final class FeatureSectionTests: XCTestCase {
    private func feature(_ title: String, _ subtitle: String = "", id: String? = nil) -> FeatureWithView {
        FeatureWithView(
            image: "book",
            title: title,
            subTitle: subtitle,
            destinationView: { EmptyView() },
            identifier: id
        )
    }

    func testSearchFindsVisibleNamesAndEnglishKeysWithoutChangingIdentity() {
        let groups = [
            "AAS": [feature("Curriculum", id: "feature_curriculum"), feature("Exam")],
            "Public": [feature("Academic Calendar")],
        ]
        let translations = ["Curriculum": "课表", "Academic Calendar": "教学日历"]
        func results(_ query: String) -> [String] {
            FeatureSection.matching(query, in: groups) { translations[$0] ?? $0 }
                .flatMap(\.features).map(\.id)
        }

        XCTAssertEqual(results(" 课表\n"), ["feature_curriculum"])
        XCTAssertEqual(results("CUrrIC"), ["feature_curriculum"])
        XCTAssertEqual(results("教学日历"), ["Academic Calendar"])
        XCTAssertEqual(results(" calendar "), ["Academic Calendar"])
        XCTAssertEqual(results(" \n"), ["Academic Calendar", "feature_curriculum", "Exam"])
    }

    func testSearchIncludesDescriptionsAndExcludesEmptyGroupsAndDebugMetadata() {
        let groups = [
            "Public": [feature("Todos", "Manage your tasks"), feature("Public Query", "查询教室使用情况")],
            "Web": [feature("TA")],
        ]
        func matches(_ query: String) -> [FeatureSection] {
            FeatureSection.matching(query, in: groups) { $0 == "Manage your tasks" ? "管理待办事项" : $0 }
        }
        XCTAssertEqual(matches("待办").map(\.id), ["Public"])
        XCTAssertEqual(matches("TASKS").flatMap(\.features).map(\.title), ["Todos"])
        XCTAssertEqual(matches("教室").flatMap(\.features).map(\.title), ["Public Query"])
        XCTAssertTrue(matches("LocalizedStringKey").isEmpty)
        XCTAssertTrue(matches("arguments").isEmpty)
    }

    @MainActor
    func testServiceDescriptionsFindTheSameDestinationInBothLanguages() throws {
        let app = Bundle(for: AppDelegate.self)
        let groups = USTCSchool.ustcFeatures
        let examples = [
            ("classroom", "教室", "Public Query"),
            ("scholarship", "奖学金", "Student Affairs"),
            ("teaching assistant", "助教", "TA"),
            ("password", "密码", "Web Service"),
            ("meeting room", "青年之家", "Central Room"),
        ]
        for language in ["en", "zh-Hans"] {
            let folder = try XCTUnwrap(app.url(forResource: language, withExtension: "lproj"))
            let resources = try XCTUnwrap(Bundle(url: folder))
            for (english, chinese, title) in examples {
                // The original descriptions remain searchable in the English interface.
                for query in language == "en" ? [english, chinese] : [chinese] {
                    let matches = FeatureSection.matching(query, in: groups) {
                        resources.localizedString(forKey: $0, value: nil, table: nil)
                    }
                    XCTAssertTrue(matches.flatMap(\.features).contains { $0.title == title }, "\(language) · \(query)")
                }
            }
        }
    }

    func testSectionOrderIsStableEvenForUnknownSchoolGroups() {
        let keys = ["Feed", "Z", "Meeting Rooms", "Public", "Web", "A", "AAS"]
        let groups = Dictionary(uniqueKeysWithValues: keys.map { ($0, [feature($0)]) })
        XCTAssertEqual(
            FeatureSection.matching("", in: groups).map(\.id),
            ["Public", "AAS", "Meeting Rooms", "Web", "Feed", "A", "Z"]
        )
    }

    @MainActor
    func testLargeTextMakesRoomForMultilineLabels() {
        XCTAssertEqual(FeatureLabelStyle.columns(for: .large).count, 4)
        XCTAssertEqual(FeatureLabelStyle.columns(for: .xxLarge).count, 3)
        XCTAssertEqual(FeatureLabelStyle.columns(for: .accessibility1).count, 1)
        XCTAssertEqual(FeatureLabelStyle.columns(for: .accessibility5).count, 1)
    }
}
