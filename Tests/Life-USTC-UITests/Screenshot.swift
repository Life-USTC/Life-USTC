import XCTest

final class Life_USTC_ScreenshotTests: XCTestCase {
    private let sidebarLabels = ["Show Sidebar", "Hide Sidebar", "Sidebar", "显示边栏", "隐藏边栏", "边栏"]

    @MainActor
    private func selectTab(_ name: String, index: Int, in app: XCUIApplication) {
        PrimaryNavigation.select(name, index: index, in: app, timeout: 5)
    }

    private func navigateBack(in app: XCUIApplication) {
        let back = app.navigationBars.buttons.matching(NSPredicate(format: "NOT (label IN %@) AND NOT (identifier IN %@)", sidebarLabels, ["account_menu", "account_destination_done"])).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Back control should be available")
        back.tap()
    }

    @MainActor
    func testScreenshots() throws {
        let app = XCUIApplication()

        addUIInterruptionMonitor(withDescription: "Save Password") { (alert) -> Bool in
            let labels = ["Not Now", "以后", "Never for This Website", "不再提示"]
            for label in labels {
                let button = alert.buttons[label]
                if button.exists {
                    button.tap()
                    return true
                }
            }
            return false
        }

        app.launchArguments.append("UI_TEST_RESET_ONBOARDING")
        setupSnapshot(app)
        app.launch()
        XCTAssertTrue(app.buttons["welcome_university"].waitForExistence(timeout: 10))
        app.buttons["welcome_university"].tap()

        XCTAssertTrue(app.textFields["login_username_field"].waitForExistence(timeout: 10))
        app.textFields["login_username_field"].tap()
        app.textFields["login_username_field"].typeText("demo")
        XCTAssertTrue(app.secureTextFields["login_password_field"].waitForExistence(timeout: 5))
        app.secureTextFields["login_password_field"].tap()
        app.secureTextFields["login_password_field"].typeText("demo")
        app.tap()

        app.buttons["login_submit_button"].tap()

        // Handle possible "Save Password" alert by backgrounding the app and returning.
        XCUIDevice.shared.press(.home)
        _ = app.wait(for: .runningBackground, timeout: 5)
        app.activate()
        _ = app.wait(for: .runningForeground, timeout: 5)

        app.buttons["onboarding_add_button"].tap()

        // Dismiss add course sheet if present, then finish onboarding
        if app.buttons["additional_course_done"].waitForExistence(timeout: 5) {
            app.buttons["additional_course_done"].tap()
        }

        if app.buttons["onboarding_done_button"].waitForExistence(timeout: 5) {
            app.buttons["onboarding_done_button"].tap()
        } else if app.buttons["onboarding_close_button"].waitForExistence(timeout: 2) {
            app.buttons["onboarding_close_button"].tap()
        }

        selectTab("Workspace", index: 0, in: app)
        snapshot("04_Home")

        // 05 Features through Discover on both tab bar and sidebar layouts.
        selectTab("Campus", index: 2, in: app)
        app.buttons["discover_university"].tap()
        snapshot("05_Features")

        // 06 Curriculum detail via feature tile
        XCTAssertTrue(app.buttons["feature_curriculum"].waitForExistence(timeout: 5))
        app.buttons["feature_curriculum"].tap()
        snapshot("06_Curriculum")
        navigateBack(in: app)

        // 07 Exam detail
        XCTAssertTrue(app.buttons["feature_exam"].waitForExistence(timeout: 3))
        app.buttons["feature_exam"].tap()
        snapshot("07_Exam")
        navigateBack(in: app)

        // 08 Score detail
        XCTAssertTrue(app.buttons["feature_score"].waitForExistence(timeout: 3))
        app.buttons["feature_score"].tap()
        snapshot("08_Score")
        navigateBack(in: app)

        // 09 Feed (tab index 2)
        selectTab("Campus", index: 2, in: app)
        if !app.buttons["discover_feed"].exists {
            navigateBack(in: app)
        }
        app.buttons["discover_feed"].tap()
        snapshot("09_Feed")

        navigateBack(in: app)
        XCTAssertTrue(app.buttons["discover_catalog"].waitForExistence(timeout: 5))
        snapshot("10_Campus")
        selectTab("Activities", index: 3, in: app)
        XCTAssertTrue(app.buttons["activities_list"].waitForExistence(timeout: 5))
        snapshot("11_Activities")
        let avatar = app.buttons.matching(identifier: "account_menu").element
        if !avatar.isHittable {
            let toggle = app.buttons.matching(NSPredicate(format: "label IN %@", sidebarLabels)).element
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            toggle.tap()
        }
        XCTAssertTrue(avatar.waitForExistence(timeout: 5))
        avatar.tap()
        let settings = app.buttons.matching(identifier: "account_menu_settings").element
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        snapshot("12_AccountMenu")
        settings.tap()
        XCTAssertTrue(app.buttons["settings_about"].waitForExistence(timeout: 5))
        snapshot("13_Settings")
        app.buttons.matching(identifier: "account_destination_done").element.tap()
        PrimaryNavigation.openAccount("account", in: app, timeout: 5)
        let info = Snapshot.deviceLanguage.hasPrefix("zh") ? "服务器信息" : "Server Info"
        XCTAssertTrue(app.staticTexts[info].waitForExistence(timeout: 5))
        snapshot("14_Account")
    }
}
