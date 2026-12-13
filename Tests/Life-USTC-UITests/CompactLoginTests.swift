import UIKit
import XCTest

/// Observe the empty form only. The disposable simulator never submits credentials.
final class CompactLoginTests: XCTestCase {
    @MainActor
    func testEnglish() throws {
        try observe(language: "en", locale: "en_US")
    }

    @MainActor
    func testChinese() throws {
        try observe(language: "zh-Hans", locale: "zh_CN")
    }

    @MainActor
    private func observe(language: String, locale: String) throws {
        continueAfterFailure = false
        let fixture = ServerJourneyHTTPFixture()
        let app = XCUIApplication()
        app.launchArguments = ["UI_TEST_RESET_ONBOARDING", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launchEnvironment["UI_TEST_SERVER_URL"] = try fixture.start().absoluteString
        defer {
            app.terminate()
            fixture.stop()
        }
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        let entry = app.buttons["welcome_university"]
        for _ in 0..<4 {
            if entry.exists && entry.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(entry.isHittable)
        entry.tap()

        let username = app.textFields["login_username_field"]
        let password = app.secureTextFields["login_password_field"]
        let submit = app.buttons["login_submit_button"]
        let formAppeared = username.waitForExistence(timeout: 10)
        let chinese = language.hasPrefix("zh")
        let fields: [(String, XCUIElement)] = [
            ("username", username), ("password", password), ("submit", submit),
            ("username-label", app.staticTexts[chinese ? "用户名：" : "Username:"]),
            ("password-label", app.staticTexts[chinese ? "密码：" : "Password:"]),
            ("type-label", app.staticTexts[chinese ? "类型：" : "Type:"]),
            ("undergraduate", app.buttons[chinese ? "本科生" : "Undergraduate"]),
            ("graduate", app.buttons[chinese ? "研究生" : "Graduate"]),
            ("keyboard", app.keyboards.firstMatch),
        ]
        func capture(_ state: String) {
            let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            image.name = "\(language)-\(state)"
            image.lifetime = .keepAlways
            add(image)
            var rows = ["viewport \(app.frame)"]
            for (name, element) in fields {
                rows.append(element.exists ? "\(name) \(element.frame) hit=\(element.isHittable)" : "\(name) absent")
            }
            let geometry = XCTAttachment(string: rows.joined(separator: "\n"))
            geometry.name = "\(language)-\(state)-frames"
            geometry.lifetime = .keepAlways
            add(geometry)
        }
        capture("initial")
        XCTAssertTrue(formAppeared && password.exists && submit.exists)
        if password.isHittable && !password.frame.intersects(submit.frame) && app.frame.contains(password.frame) {
            password.tap()
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 5)
            capture("password-focus")
        }
        XCTAssertFalse(fixture.requests.contains { $0.method != "GET" || $0.headers["authorization"] != nil })
    }
}
