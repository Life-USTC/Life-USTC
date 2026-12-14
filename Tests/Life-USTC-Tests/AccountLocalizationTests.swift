import XCTest
@testable import Life_USTC

final class AccountLocalizationTests: XCTestCase {
    func testAccountCopyIsPackagedInBothLanguages() throws {
        let app = Bundle(for: AppDelegate.self)
        let keys = [
            "User", "Loading account…", "Signed in", "Not signed in", "Sign In", "Sign Out",
            "Server Info", "Server", "Sign-in status", "Sign in for Todos, Comments & sync",
            "Sign in to Life@USTC to manage tasks, post comments and sync your data.",
        ]
        for language in ["en", "zh-Hans"] {
            let folder = try XCTUnwrap(app.url(forResource: language, withExtension: "lproj"))
            let resources = try XCTUnwrap(Bundle(url: folder))
            for key in keys {
                let value = resources.localizedString(forKey: key, value: "<missing>", table: nil)
                XCTAssertNotEqual(value, "<missing>", "\(language) is missing \(key)")
                XCTAssertFalse(value.isEmpty)
                if language == "zh-Hans" {
                    XCTAssertNotEqual(value, key, "Untranslated \(key)")
                }
            }
        }
    }
}
