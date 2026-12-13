import XCTest
@testable import Life_USTC

final class CalendarPermissionTests: XCTestCase {
    func testCalendarPurposeIsPackagedInEachAppLanguage() throws {
        let app = Bundle(for: AppDelegate.self)
        for (language, calendar) in [("en", "Calendar"), ("zh-Hans", "日历")] {
            let folder = try XCTUnwrap(app.url(forResource: language, withExtension: "lproj"))
            let resources = try XCTUnwrap(Bundle(url: folder))
            for key in ["NSCalendarsUsageDescription", "NSCalendarsFullAccessUsageDescription"] {
                let purpose = resources.localizedString(forKey: key, value: nil, table: "InfoPlist")
                XCTAssertNotEqual(purpose, key, "\(language) is missing \(key)")
                XCTAssertTrue(purpose.localizedCaseInsensitiveContains(calendar), "\(language) \(key)")
            }
        }
    }
}
