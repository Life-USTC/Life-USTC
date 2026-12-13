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
            func ready() -> Bool {
                guard entry.exists && entry.isEnabled && entry.isHittable else { return false }
                let frame = entry.frame
                let bar = app.navigationBars.firstMatch
                return app.frame.contains(frame) && (!bar.exists || bar.frame.maxY <= frame.minY)
            }
            for _ in 0..<4 {
                if ready() { break }
                app.swipeUp()
            }
            XCTAssertTrue(ready())
            entry.press(forDuration: 0.2)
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
        let bar = app.navigationBars.firstMatch
        let fields: [(String, XCUIElement)] = [
            ("navigation", bar),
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
                if state.hasPrefix("choices-") && ["username", "password", "type-label"].contains(name) { continue }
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
        var noticeHeight: CGFloat?
        var covered: CGFloat = 0
        for index in 0...7 {
            capture("choices-\(index)")
            XCTAssertTrue(bar.exists && submit.isHittable)
            let top = bar.frame.maxY
            let bottom = submit.frame.minY - 8
            XCTAssertGreaterThan(bottom - top, 240)
            for (name, field) in [("undergraduate", undergraduate), ("graduate", graduate)] {
                if field.exists && field.isHittable && field.frame.maxY <= bottom
                    && field.frame.minY >= top && app.frame.contains(field.frame) {
                    seen.insert(name)
                }
            }
            if notice.exists {
                let frame = notice.frame
                let start = max(0, top - frame.minY)
                let end = min(frame.height, bottom - frame.minY)
                if end > start {
                    XCTAssertTrue(notice.isHittable)
                    XCTAssertTrue(frame.minX >= app.frame.minX && frame.maxX <= app.frame.maxX)
                    XCTAssertLessThanOrEqual(start, max(0, covered - 16))
                    XCTAssertEqual(noticeHeight ?? frame.height, frame.height)
                    XCTAssertTrue(notice.label.contains("Life@USTC"))
                    XCTAssertTrue(notice.label.contains(chinese ? "钥匙串" : "Keychain"))
                    noticeHeight = frame.height
                    covered = max(covered, end)
                }
            }
            if seen.count == 2 && noticeHeight == covered { break }
            if index == 7 { break }
            // A short pan keeps successive cuts of the same notice overlapping.
            let screen = app.frame
            let startY = bottom - 36
            let endY = startY - min(210, (bottom - top) / 2)
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: (startY - screen.minY) / screen.height))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: (endY - screen.minY) / screen.height))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: 230, thenHoldForDuration: 0.2)
        }
        XCTAssertEqual(seen, ["undergraduate", "graduate"])
        XCTAssertGreaterThan(covered, 0)
        XCTAssertEqual(try XCTUnwrap(noticeHeight), covered)
        XCTAssertFalse(fixture.requests.contains { $0.method != "GET" || $0.headers["authorization"] != nil })
    }
}
