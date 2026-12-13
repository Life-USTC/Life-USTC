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
        func openForm() {
            app.launch()
            let entry = app.buttons["welcome_university"]
            for _ in 0..<4 {
                if entry.exists && entry.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(entry.isHittable)
            entry.tap()
        }
        openForm()

        let username = app.textFields["login_username_field"]
        let password = app.secureTextFields["login_password_field"]
        let submit = app.buttons["login_submit_button"]
        let formAppeared = username.waitForExistence(timeout: 10)
        let chinese = language.hasPrefix("zh")
        let keyboard = app.keyboards.firstMatch
        let undergraduate = app.buttons[chinese ? "本科生" : "Undergraduate"]
        let graduate = app.buttons[chinese ? "研究生" : "Graduate"]
        let notice = app.staticTexts["login_privacy_notice"]
        let fields: [(String, XCUIElement)] = [
            ("username", username), ("password", password), ("submit", submit),
            ("type-label", app.staticTexts[chinese ? "学生类别" : "Student Type"]),
            ("undergraduate", undergraduate), ("graduate", graduate),
            ("notice", notice), ("keyboard", keyboard),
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
        XCTAssertEqual(username.placeholderValue, chinese ? "用户名" : "Username")
        XCTAssertEqual(password.placeholderValue, chinese ? "密码" : "Password")
        XCTAssertEqual(submit.label, chinese ? "登录" : "Sign In")
        func verifyInputs(above limit: CGFloat) {
            for field in [password, submit] {
                XCTAssertTrue(field.isHittable)
                XCTAssertTrue(app.frame.contains(field.frame))
                XCTAssertLessThanOrEqual(field.frame.maxY, limit)
            }
            XCTAssertFalse(password.frame.intersects(submit.frame))
            XCTAssertGreaterThanOrEqual(submit.frame.height, 44)
        }
        verifyInputs(above: app.frame.maxY)
        password.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(keyboard.frame.height, 100)
        capture("password-focus")
        verifyInputs(above: keyboard.frame.minY)

        // Reopen without the keyboard so gestures cannot type or submit anything.
        app.terminate()
        openForm()
        XCTAssertTrue(username.waitForExistence(timeout: 10))
        XCTAssertFalse(keyboard.exists)
        var seen = Set<String>()
        for index in 0...4 {
            capture("choices-\(index)")
            let bar = app.navigationBars.firstMatch
            let top = bar.exists ? bar.frame.maxY : app.frame.minY
            for (name, field) in [("undergraduate", undergraduate), ("graduate", graduate), ("notice", notice)] {
                if field.exists && field.isHittable && field.frame.maxY <= submit.frame.minY
                    && field.frame.minY >= top && app.frame.contains(field.frame) {
                    seen.insert(name)
                }
            }
            if seen.count == 3 || index == 4 { break }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertEqual(seen, ["undergraduate", "graduate", "notice"])
        XCTAssertFalse(fixture.requests.contains { $0.method != "GET" || $0.headers["authorization"] != nil })
    }
}
