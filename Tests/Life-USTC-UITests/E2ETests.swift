//
//  E2ETests.swift
//  Life@USTC
//
//  End-to-end UI tests covering login, navigation, and feature access.
//

import UIKit
import XCTest

final class E2ETests: XCTestCase {

    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments.append("UI_TEST_RESET_ONBOARDING")

        addUIInterruptionMonitor(withDescription: "Save Password") { alert in
            for label in ["Not Now", "以后", "Never for This Website", "不再提示"] {
                let button = alert.buttons[label]
                if button.exists { button.tap(); return true }
            }
            return false
        }
    }

    // MARK: - Helpers

    /// Complete the USTC CAS demo login flow (username: demo, password: demo).
    private func performDemoLogin() {
        let university = app.buttons["welcome_university"]
        XCTAssertTrue(university.waitForExistence(timeout: 10))
        university.tap()
        let username = app.textFields["login_username_field"]
        XCTAssertTrue(username.waitForExistence(timeout: 10), "Login screen should appear")
        replaceLoginText(username, with: "demo")

        let password = app.secureTextFields["login_password_field"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        replaceLoginText(password, with: "demo")

        // Dismiss keyboard
        app.tap()
        app.buttons["login_submit_button"].tap()

        // Handle the "Save Password" system alert by backgrounding and returning
        XCUIDevice.shared.press(.home)
        _ = app.wait(for: .runningBackground, timeout: 5)
        app.activate()
        _ = app.wait(for: .runningForeground, timeout: 5)
    }

    private func replaceLoginText(_ field: XCUIElement, with text: String) {
        // CAS credentials persist in Keychain between launches.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        let previous = field.value as? String ?? ""
        if !previous.isEmpty && previous != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
        }
        field.typeText(text)
        if field.elementType == .secureTextField {
            XCTAssertEqual((field.value as? String)?.count, text.count)
        } else {
            XCTAssertEqual(field.value as? String, text)
        }
    }

    /// Complete the onboarding flow after login.
    private func completeOnboarding() {
        let addButton = app.buttons["onboarding_add_button"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 10), "Onboarding should appear after login")
        addButton.tap()

        if app.buttons["additional_course_done"].waitForExistence(timeout: 5) {
            app.buttons["additional_course_done"].tap()
        }
        let done = app.buttons["onboarding_done_button"]
        let close = app.buttons["onboarding_close_button"]
        let completion = done.waitForExistence(timeout: 5) ? done : close
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND enabled == true AND hittable == true"),
            object: completion)
        guard XCTWaiter.wait(for: [ready], timeout: 5) == .completed else {
            XCTFail("Onboarding completion should be reachable")
            return
        }
        completion.tap()
        // Check both identifiers in a single accessibility query within the original deadline.
        let remaining = app.buttons.matching(NSPredicate(
            format: "identifier IN %@", ["onboarding_done_button", "onboarding_close_button"]
        )).firstMatch
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: remaining)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 5), .completed,
                       "Onboarding should dismiss before tab navigation")
    }

    /// Navigate to a tab, handling both iPhone tab bar and iPad sidebar.
    @MainActor
    private func selectTab(_ tabName: String) {
        if tabName == "Settings" {
            PrimaryNavigation.openAccount("settings", in: app, timeout: 5)
            return
        }
        let destination = ["Features": "Campus", "Feed": "Campus", "Home": "Workspace"][tabName] ?? tabName
        let index = ["Workspace": 0, "Calendar": 1, "Campus": 2, "Activities": 3][destination]!
        PrimaryNavigation.select(destination, index: index, in: app, timeout: 5)
        if tabName == "Features" || tabName == "Feed" {
            if !app.buttons["discover_university"].exists { navigateBack() }
            let entry = app.buttons[tabName == "Features" ? "discover_university" : "discover_feed"]
            XCTAssertTrue(entry.waitForExistence(timeout: 5))
            entry.tap()
        }
    }

    private let sidebarLabels = ["Show Sidebar", "Hide Sidebar", "Sidebar", "显示边栏", "隐藏边栏", "边栏"]

    private func sidebarTab(_ name: String) -> XCUIElement {
        let tab = app.buttons["Tab.\(name)"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: tab)
        if XCTWaiter.wait(for: [ready], timeout: 3) != .completed {
            let toggle = app.buttons.matching(NSPredicate(format: "label IN %@", sidebarLabels)).firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 5), "Sidebar should be available")
            toggle.tap()
        }
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "Tab \(name) should exist")
        XCTAssertTrue(tab.isHittable, "Tab \(name) should be reachable")
        return tab
    }

    private func navigateBack() {
        let back = app.navigationBars.buttons.matching(NSPredicate(format: "NOT (label IN %@) AND NOT (identifier IN %@)", sidebarLabels, ["account_menu", "account_destination_done"])).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Back control should be available")
        back.tap()
    }

    /// Launch app, log in with demo credentials, and complete onboarding.
    private func launchAndLogin() {
        app.launch()
        performDemoLogin()
        completeOnboarding()
    }

    // MARK: - Tests

    @MainActor
    func testLoginScreenAppears() {
        app.launch()

        XCTAssertTrue(app.buttons["welcome_sign_in"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["welcome_browse"].exists)
        app.buttons["welcome_university"].tap()
        let username = app.textFields["login_username_field"]
        XCTAssertTrue(username.waitForExistence(timeout: 10), "University login remains available from optional setup")

        let password = app.secureTextFields["login_password_field"]
        XCTAssertTrue(password.exists, "Login password field should be present")

        let submit = app.buttons["login_submit_button"]
        XCTAssertTrue(submit.exists, "Login submit button should be present")

        password.tap()
        let viewport = app.frame
        let keyboard = app.keyboards.firstMatch
        let reachable = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let blocked = keyboard.exists ? keyboard.frame : CGRect.null
            return [password, submit].allSatisfy { control in
                let frame = control.frame
                return control.isHittable && viewport.contains(frame) && !blocked.intersects(frame)
            }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [reachable], timeout: 10), .completed,
                       "The password and Sign In action must remain visible above the keyboard")
    }

    @MainActor
    func testDemoLoginSucceeds() {
        app.launch()
        performDemoLogin()

        // After demo login, onboarding should appear
        let addButton = app.buttons["onboarding_add_button"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 10), "Onboarding should appear after successful demo login")
    }

    @MainActor
    func testAdditionalCoursesRetriesPublicCatalogAndPreservesSelection() throws {
        let fixture = ServerJourneyHTTPFixture()
        app.launchEnvironment["UI_TEST_SERVER_URL"] = try fixture.start().absoluteString
        defer { fixture.stop() }
        let index = "/api/catalog/semesters/101/section-index"
        fixture.failNextRequest(method: "GET", path: index)
        app.launch()
        performDemoLogin()

        func ready(_ id: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
            let button = app.buttons.matching(identifier: id).element
            requireJourneyCondition("Missing or unavailable \(id)", timeout: 10, condition: {
                button.exists && button.isEnabled && button.isHittable
            }, file: file, line: line)
            return button
        }

        ready("onboarding_add_button").tap()
        ready("additional_term_101").tap()
        let retry = ready("additional_courses_retry")
        XCTAssertEqual(fixture.requests.filter { $0.path == index }.count, 1)
        retry.tap()
        let row = ready("additional_section_42")
        XCTAssertTrue(row.label.contains("Geometry workshop"))
        XCTAssertTrue(row.label.contains("DEMO.42"))
        let original = row.isSelected
        row.tap()
        requireJourneyCondition("Course choice did not change", timeout: 5) { row.isSelected != original }
        let proof = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        proof.name = "additional-course-options"
        proof.lifetime = .keepAlways
        add(proof)

        PrimaryNavigation.back(through: ["2026 Fall"], in: app, timeout: 5)
        ready("additional_term_101").tap()
        let restored = ready("additional_section_42")
        XCTAssertNotEqual(restored.isSelected, original)
        restored.tap()
        requireJourneyCondition("Could not restore course choice", timeout: 5) { restored.isSelected == original }
        PrimaryNavigation.back(through: ["2026 Fall"], in: app, timeout: 5)
        ready("additional_course_done").tap()
        _ = ready("onboarding_done_button")

        let requests = fixture.requests.filter { $0.path == index }
        XCTAssertEqual(requests.map(\.method), ["GET", "GET", "GET"])
        for request in requests {
            XCTAssertTrue(request.query.isEmpty && request.body.isEmpty)
            XCTAssertNil(request.headers["authorization"])
            XCTAssertNil(request.headers["cookie"])
        }
    }

    @MainActor
    func testOnboardingCompletesToMainScreen() {
        launchAndLogin()

        // After onboarding, the main tab interface should be visible
        let tabBar = app.tabBars.firstMatch
        let hasTabBar = tabBar.waitForExistence(timeout: 10)

        if !hasTabBar {
            // iPad — sidebar tab buttons should exist
            XCTAssertTrue(
                sidebarTab("Workspace").exists,
                "Home tab should be accessible after onboarding"
            )
        } else {
            XCTAssertEqual(tabBar.buttons.count, 4, "Primary navigation has exactly four destinations")
            XCTAssertEqual(tabBar.buttons.allElementsBoundByIndex.map(\.label), ["Workspace", "Calendar", "Campus", "Activities"])
        }
    }

    @MainActor
    func testTabNavigation() {
        launchAndLogin()

        // Wait for main UI
        let tabBar = app.tabBars.firstMatch
        _ = tabBar.waitForExistence(timeout: 10)

        // Navigate to Features tab
        selectTab("Features")
        let featureCurriculum = app.buttons["feature_curriculum"]
        XCTAssertTrue(featureCurriculum.waitForExistence(timeout: 10), "Features tab should show curriculum feature")

        // Navigate to Feed tab
        selectTab("Feed")
        XCTAssertTrue(app.buttons["feed.settings"].waitForExistence(timeout: 5))
        let article = app.descendants(matching: .any).matching(identifier: "feed.article").firstMatch
        XCTAssertTrue(article.waitForExistence(timeout: 5), "The cached demo feed should be visible")

        selectTab("Activities")
        XCTAssertTrue(app.buttons["activities_list"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["activities_calendar"].exists)
        XCTAssertTrue(app.buttons["activities_organizers"].exists)
        XCTAssertFalse(app.buttons["My Activities"].exists)
        XCTAssertFalse(app.buttons["Followed Organizers"].exists)
        XCTAssertFalse(app.buttons["Notifications"].exists)

        // Personal settings are reached through the actual avatar menu.
        selectTab("Settings")
        // Settings should contain identifiable elements
        let aboutExists = app.buttons["settings_about"].waitForExistence(timeout: 5)
            || app.staticTexts["About"].waitForExistence(timeout: 2)
        XCTAssertTrue(aboutExists, "Settings tab should contain About section")

        // Navigate back to Home
        selectTab("Home")
    }

    @MainActor
    func testFeaturesTabShowsAllFeatures() {
        launchAndLogin()

        selectTab("Features")

        let curriculum = app.buttons["feature_curriculum"]
        XCTAssertTrue(curriculum.waitForExistence(timeout: 10), "Curriculum feature should be visible")

        let exam = app.buttons["feature_exam"]
        XCTAssertTrue(exam.exists, "Exam feature should be visible")

        let score = app.buttons["feature_score"]
        XCTAssertTrue(score.exists, "Score feature should be visible")
    }

    @MainActor
    func testCurriculumFeatureNavigation() {
        launchAndLogin()

        selectTab("Features")

        let curriculum = app.buttons["feature_curriculum"]
        XCTAssertTrue(curriculum.waitForExistence(timeout: 10))
        curriculum.tap()

        let back = app.navigationBars.buttons["BackButton"]
        guard requireJourneyCondition(
            "The weekly grid should fit the morning and evening lectures and allow Back", timeout: 5, condition: {
                guard let screen = try? self.app.snapshot() else { return false }
                var expected = [
                    ("力学 A", "07:50 – 09:25"),
                    ("数学分析 B1", "09:45 – 11:20"),
                    ("计算机程序设计 A", "19:30 – 21:55"),
                ]
                var pending = screen.children
                while let node = pending.popLast() {
                    if node.elementType == .button, node.identifier == "curriculum.lecture",
                       !node.frame.isEmpty, screen.frame.contains(node.frame) {
                        expected.removeAll { node.label.hasPrefix($0.0 + ", ") && node.label.contains($0.1) }
                    }
                    pending.append(contentsOf: node.children)
                }
                return expected.isEmpty && back.exists && back.isEnabled && back.isHittable
            }
        ) else { return }
        back.tap()
        XCTAssertTrue(curriculum.isHittable, "Back should return to the curriculum tile on Features")
    }

    @MainActor
    func testCurriculumWeekButtonsAndSwipeReturnToToday() {
        launchAndLogin()
        selectTab("Features")
        guard app.openJourneyButton(app.buttons["feature_curriculum"], named: "Curriculum") else { return }
        let range = app.staticTexts["curriculum.week.range"]
        let today = app.buttons["curriculum.week.today"]
        let previous = app.buttons["curriculum.week.previous"]
        let next = app.buttons["curriculum.week.next"]
        guard requireJourneyCondition("Current timetable and week controls", timeout: 5, condition: {
            range.exists && !range.label.isEmpty && today.exists && !today.isEnabled
                && previous.isHittable && next.isHittable
        }) else { return }
        let current = range.label
        let hideWeekend = app.buttons["Hide weekend"]
        let weekendsWereShown = hideWeekend.exists
        if weekendsWereShown {
            guard app.openJourneyButton(hideWeekend, named: "Hide weekend") else { return }
        }
        guard app.openJourneyButton(next, named: "Next week") else { return }
        guard requireJourneyCondition("Next week enables Today", timeout: 5, condition: {
            let label = range.label
            return !label.isEmpty && label != current && today.isEnabled && today.isHittable
        }) else { return }
        let following = range.label
        // The demo has a Sunday lab seven days after the start of this campus week.
        let weekend = app.staticTexts["Only weekend classes this week"]
        XCTAssertTrue(weekend.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["curriculum.lecture"].firstMatch.exists)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "curriculum-week-next"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let reveal = app.buttons["curriculum.week.showWeekend"]
        guard app.openJourneyButton(reveal, named: "Show weekend") else { return }
        let lab = app.buttons.matching(identifier: "curriculum.lecture").element
        XCTAssertTrue(lab.waitForExistence(timeout: 5))
        XCTAssertTrue(lab.label.hasPrefix("大学物理-综合实验 B, "))
        XCTAssertTrue(lab.label.contains("19:30 – 21:55"))
        XCTAssertTrue(lab.label.contains("东区教1楼物理实验室"))
        XCTAssertFalse(weekend.exists)
        if !weekendsWereShown {
            guard app.openJourneyButton(hideWeekend, named: "Hide weekend") else { return }
            XCTAssertTrue(weekend.waitForExistence(timeout: 5))
        }

        app.swipeRight()
        guard requireJourneyCondition("A right swipe returns one week", timeout: 5, condition: {
            range.label == current && !today.isEnabled
        }) else { return }
        guard app.openJourneyButton(previous, named: "Previous week") else { return }
        guard requireJourneyCondition("Previous week differs from next week", timeout: 5, condition: {
            let label = range.label
            return !label.isEmpty && label != current && label != following && today.isEnabled
        }) else { return }
        let message = app.staticTexts["curriculum.week.empty"]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        XCTAssertEqual(message.label, "No lectures this week")
        XCTAssertFalse(app.buttons["curriculum.lecture"].firstMatch.exists)
        let empty = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        empty.name = "curriculum-week-empty"
        empty.lifetime = .keepAlways
        add(empty)
        guard app.openJourneyButton(today, named: "Today") else { return }
        requireJourneyCondition("Today restores the current timetable", timeout: 5, condition: {
            range.label == current && !today.isEnabled && self.app.buttons["curriculum.lecture"].firstMatch.exists
        })
    }

    @MainActor
    func testAccessibleCurriculumScrollsFromTheWeekHeaderToLectureDetails() {
        launchAndLogin()
        app.terminate()
        app.launchArguments.removeAll { $0 == "UI_TEST_RESET_ONBOARDING" }
        app.launchArguments += [
            "-UIPreferredContentSizeCategoryName", UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue
        ]
        app.launch()
        // University services is below the fold at the largest Dynamic Type size.
        PrimaryNavigation.select("Campus", index: 2, in: app, timeout: 5)
        guard app.openJourneyButton(app.buttons["discover_university"], named: "University services") else { return }
        let curriculum = app.buttons["feature_curriculum"]
        let firstService = app.buttons["feature_young_community"]
        guard requireJourneyCondition("University services loaded", timeout: 5, condition: {
            firstService.exists || curriculum.exists
        }) else { return }
        // Curriculum follows Second Classroom. A full swipe can skip over the second row.
        if !curriculum.exists || !curriculum.isHittable {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let end = start.withOffset(CGVector(dx: 0, dy: -min(230, app.frame.height * 0.3)))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: 230, thenHoldForDuration: 0.2)
        }
        guard app.openJourneyButton(curriculum, named: "Curriculum") else { return }
        let range = app.staticTexts["curriculum.week.range"]
        XCTAssertTrue(range.waitForExistence(timeout: 5))
        let label = range.label
        XCTAssertFalse(label.isEmpty)
        let first = app.buttons.matching(identifier: "curriculum.lecture")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "数学分析 B1,")).firstMatch
        XCTAssertTrue(app.revealJourneyButton(first))
        XCTAssertTrue(first.label.contains("09:45 – 11:20"))
        XCTAssertTrue(first.label.contains("5104"))
        XCTAssertTrue(first.label.contains("程艺"))
        XCTAssertGreaterThan(first.frame.width, app.frame.width / 2)
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "curriculum-week-accessible"
        image.lifetime = .keepAlways
        add(image)

        let evening = app.buttons.matching(identifier: "curriculum.lecture")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "计算机程序设计 A,")).firstMatch
        XCTAssertTrue(app.revealJourneyButton(evening))
        XCTAssertTrue(evening.label.contains("19:30 – 21:55"))
        let previous = app.buttons["curriculum.week.previous"]
        for _ in 0..<6 {
            if previous.exists && previous.isHittable { break }
            app.swipeDown()
        }
        XCTAssertTrue(previous.isHittable)
        XCTAssertEqual(range.label, label)
        XCTAssertFalse(app.buttons["curriculum.week.today"].isEnabled)
    }

    @MainActor
    func testBlackboardShowsBothDemoDeadlinesInCampusTime() {
        var campus = Calendar(identifier: .gregorian)
        campus.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let format = Date.FormatStyle(
            date: .abbreviated, time: .shortened, locale: Locale(identifier: "en_US"),
            calendar: campus, timeZone: campus.timeZone
        )
        // Localized clock labels can use a narrow no-break space before AM or PM.
        func normalized(_ text: String) -> String {
            text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        func labels(for launch: Date) -> [String] {
            let evening = campus.startOfDay(for: launch).addingTimeInterval(20 * 3600)
            return [
                "第一次作业, 数学分析 B1, \(evening.addingTimeInterval(2 * 86_400).formatted(format))",
                "Project draft, 计算机程序设计 A, \(evening.addingTimeInterval(5 * 86_400).formatted(format))",
            ].map(normalized)
        }

        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        let started = Date.now
        launchAndLogin()
        selectTab("Features")
        let entry = app.buttons["feature_blackboard_homework"]
        guard app.openJourneyButton(entry, named: "Homework (BB)") else { return }

        // The demo store may be seeded on either side of campus midnight during login.
        let expected = [labels(for: started), labels(for: .now)]
        let back = app.navigationBars.buttons["BackButton"]
        guard requireJourneyCondition(
            "Both demo assignments should show their campus deadlines and allow Back", timeout: 5, condition: {
                guard let screen = try? self.app.snapshot() else { return false }
                var rows: [XCUIElementSnapshot] = []
                var pending = screen.children
                while let node = pending.popLast() {
                    if node.identifier == "blackboard.assignment", !node.frame.isEmpty, screen.frame.contains(node.frame) {
                        rows.append(node)
                    }
                    pending.append(contentsOf: node.children)
                }
                let labels = rows.sorted { $0.frame.minY < $1.frame.minY }.map { normalized($0.label) }
                return expected.contains(labels) && back.exists && back.isEnabled && back.isHittable
            }
        ) else { return }
        let proof = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        proof.name = "demo-blackboard-deadlines"
        proof.lifetime = .keepAlways
        add(proof)
        back.tap()
        requireJourneyCondition("Back should return to Homework (BB) on Features", timeout: 5) {
            entry.exists && entry.isEnabled && entry.isHittable
        }
    }

    @MainActor
    func testExamFeatureNavigation() {
        launchAndLogin()

        selectTab("Features")

        let exam = app.buttons["feature_exam"]
        XCTAssertTrue(exam.waitForExistence(timeout: 10))
        exam.tap()

        let back = app.navigationBars.buttons["BackButton"]
        guard requireJourneyCondition(
            "The exam list should show both demo courses and allow Back", timeout: 5, condition: {
                guard let screen = try? self.app.snapshot() else { return false }
                var expected: Set<String> = ["大学物理 B1", "数学分析 B1"]
                var pending = screen.children
                while let node = pending.popLast() {
                    if node.elementType == .staticText, !node.frame.isEmpty, screen.frame.intersects(node.frame) {
                        expected.remove(node.label)
                    }
                    pending.append(contentsOf: node.children)
                }
                return expected.isEmpty && back.exists && back.isEnabled && back.isHittable
            }
        ) else { return }
        back.tap()
        XCTAssertTrue(exam.isHittable, "Back should return to the exam tile on Features")
    }

    @MainActor
    func testSettingsServerAccountAccess() {
        launchAndLogin()

        PrimaryNavigation.openAccount("account", in: app, timeout: 5)
        XCTAssertTrue(app.staticTexts["Server Info"].waitForExistence(timeout: 5))
        let close = app.buttons.matching(identifier: "account_destination_done").element
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        selectTab("Settings")

        let serverAccount = app.buttons["settings_server_account"]
        XCTAssertTrue(
            serverAccount.waitForExistence(timeout: 10),
            "Settings should contain the server account control"
        )
        if app.staticTexts["Not signed in"].waitForExistence(timeout: 2) {
            // The CAS demo login does not grant a separate server OAuth session.
            // Verify the signed-out account CTA without launching an external flow.
            XCTAssertTrue(app.staticTexts["Sign in for Todos, Comments & sync"].exists)
            return
        }

        serverAccount.tap()
        // Server Account view should show server info
        let serverText = app.staticTexts["Server Info"]
            .exists ? true : app.staticTexts["Server Account"].waitForExistence(timeout: 5)
        XCTAssertTrue(serverText, "Server Account view should be accessible")
    }

    @MainActor
    func testSettingsAboutAccess() {
        launchAndLogin()

        selectTab("Settings")

        let about = app.buttons["settings_about"]
        XCTAssertTrue(about.waitForExistence(timeout: 10))
        about.tap()
        XCTAssertTrue(app.images["about_app_logo"].waitForExistence(timeout: 10))
    }
}
