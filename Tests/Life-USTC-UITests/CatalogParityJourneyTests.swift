import XCTest
import UIKit

final class CatalogParityJourneyTests: XCTestCase {
    private var fixture: ServerJourneyHTTPFixture!
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        fixture = ServerJourneyHTTPFixture(workspace: true, catalogHistory: true)
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "UI_TEST_SKIP_ONBOARDING"]
        app.launchEnvironment["UI_TEST_SERVER_URL"] = try fixture.start().absoluteString
        app.launchEnvironment["UI_TEST_SKIP_ONBOARDING"] = "1"
        app.launchEnvironment["UI_TEST_SERVER_ACCESS_TOKEN"] = ServerJourneyHTTPFixture.token
    }

    override func tearDownWithError() throws {
        if (testRun?.failureCount ?? 0) > 0 {
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screenshot.lifetime = .keepAlways
            add(screenshot)
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
            let requests = XCTAttachment(string: fixture.requests.map {
                "\($0.method) \($0.path) \($0.query)"
            }.joined(separator: "\n"))
            requests.lifetime = .keepAlways
            add(requests)
        }
        app.terminate()
        fixture.stop()
    }

    @MainActor
    func testEducationLevelFilterUsesCatalogMetadataAndCanonicalID() throws {
        app.launch()
        PrimaryNavigation.select("Campus", index: 2, in: app)
        open("discover_catalog")
        app.segmentedControls["catalog_kind"].buttons["Courses"].tap()
        waitForRequest("/api/catalog/metadata")
        open("catalog_education_level")
        open("Undergraduate")
        waitForRequest("/api/catalog/courses", query: ["educationLevelId": "1"])
        XCTAssertTrue(app.buttons["catalog_course_1001"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["catalog_course_1002"].exists)
        capture("CatalogEducation")
    }

    @MainActor
    func testHistoricalCourseSectionKeepsDetailsAndExportWithoutNewSubscription() throws {
        app.launch()
        PrimaryNavigation.select("Campus", index: 2, in: app)
        open("discover_catalog")
        app.segmentedControls["catalog_kind"].buttons["Courses"].tap()
        open("catalog_course_1001")
        waitForRequest("/api/catalog/courses/1001/sections")
        open("catalog_section_44")
        waitForRequest("/api/catalog/sections/44")
        assertText("Historical section")
        assertText("Spring 2026")
        XCTAssertFalse(app.buttons["section_subscribe"].exists)
        XCTAssertFalse(app.buttons["section_sign_in"].exists)
        capture("HistoricalSection")
        let export = app.buttons["section_calendar_export"]
        reveal(export)
        XCTAssertTrue(export.waitForExistence(timeout: 10))
        XCTAssertFalse(fixture.requests.contains { $0.method != "GET" })
    }

    @MainActor
    func testScheduleShowsWeekBuildingCampusAndLinksActualTeacher() throws {
        app.launch()
        PrimaryNavigation.select("Campus", index: 2, in: app)
        open("discover_catalog")
        open("catalog_section_42")
        assertText("Week 1")
        assertText("Teaching Building 2")
        assertText("East Campus")
        capture("Schedule")
        open("section_schedule_901_teacher_3")
        waitForRequest("/api/catalog/teachers/3")
        assertText("Professor")
    }

    @MainActor
    func testSubscriptionsGroupBySemesterAndKeepTeachersAndExportEntry() throws {
        fixture.includeHistoricalSubscription()
        app.launch()
        open("home_subscriptions")
        XCTAssertTrue(app.buttons["subscription_42"].waitForExistence(timeout: 10))
        assertText("2026 Fall · 1")
        assertText("Spring 2026 · 2")
        XCTAssertTrue(app.buttons["subscription_43"].exists)
        assertText("Ada Teacher")
        assertText("Historical section")
        let export = app.buttons["subscriptions_calendar_export"]
        reveal(export)
        XCTAssertTrue(export.waitForExistence(timeout: 10))
        capture("Subscriptions")
        export.tap()
        XCTAssertTrue(app.switches["calendar_export_section_7"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.switches["calendar_export_section_9"].exists)
        open("calendar_export_historical_9")
        waitForRequest("/api/catalog/sections/44")
        open("section_calendar_export")
        XCTAssertTrue(app.navigationBars["Teaching Section Calendar"].waitForExistence(timeout: 10))
        capture("HistoricalCalendarExport")
    }

    @MainActor
    func testAnonymousPublicScheduleEnglishEntryAndTeacherIdentity() throws {
        try publicScheduleEntry(language: "en", locale: "en_US")
        assertText("Room 2201")
        assertText("Teaching Building 2")
        assertText("East Campus")
        XCTAssertTrue(app.buttons["public_schedule_1001_teacher_3"].exists)
        XCTAssertTrue(app.buttons["public_schedule_1001_teacher_4"].exists)
        open("public_schedule_1001_teacher_4")
        waitForRequest("/api/catalog/teachers/4")
        assertText("Professor")
        XCTAssertFalse(fixture.requests.contains { $0.headers["authorization"] != nil })
        XCTAssertTrue(fixture.requests.allSatisfy { $0.method == "GET" })
    }

    @MainActor
    func testAnonymousPublicScheduleChineseEntryAndSectionNavigation() throws {
        try publicScheduleEntry(language: "zh-Hans", locale: "zh_CN")
        assertText("2201 教室")
        assertText("第二教学楼")
        assertText("东校区")
        open("public_schedule_1001_section")
        waitForRequest("/api/catalog/sections/42")
        XCTAssertFalse(fixture.requests.contains { $0.headers["authorization"] != nil })
        XCTAssertTrue(fixture.requests.allSatisfy { $0.method == "GET" })
    }

    @MainActor
    func testPublicScheduleFiltersPaginationEmptyAndRetry() throws {
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
        app.launchEnvironment.removeValue(forKey: "UI_TEST_SERVER_ACCESS_TOKEN")
        app.launch()
        PrimaryNavigation.select("Campus", index: 2, in: app)
        open("discover_catalog")
        openPublicSchedule(titled: "Public schedule")
        XCTAssertTrue(app.buttons["public_schedule_1001_section"].waitForExistence(timeout: 10))
        open("public_schedule_filters")
        type("MATH101.01", into: "public_schedule_section_code")
        type("T003", into: "public_schedule_teacher_code")
        type("2201", into: "public_schedule_room_code")
        // The first touch while editing may dismiss the keyboard. Keep this
        // interaction as crash coverage, then select the intended weekday.
        open("Monday")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        let keyboard = app.keyboards.firstMatch
        let done = app.buttons["public_schedule_keyboard_done"]
        let settledKeyboard = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            if done.exists && done.isHittable { return true }
            return !keyboard.exists || !keyboard.frame.intersects(self.app.frame) || keyboard.frame.height == 0
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settledKeyboard], timeout: 10), .completed)
        if done.exists && done.isHittable { done.tap() }
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !keyboard.exists || !keyboard.frame.intersects(self.app.frame) || keyboard.frame.height == 0
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 10), .completed)
        let monday = app.buttons["Monday"]
        if !monday.isSelected { open("Monday") }
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: monday)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 10), .completed)
        open("public_schedule_apply")
        waitForRequest("/api/catalog/schedules", query: [
            "sectionCode": "MATH101.01", "teacherCode": "T003", "roomJwId": "2201", "weekday": "1",
        ])
        open("public_schedule_filters")
        publicScheduleCapture("Filters", language: "en")
        open("public_schedule_cancel")
        let more = app.buttons["public_schedule_load_more"]
        for _ in 0..<40 {
            if more.exists && more.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(more.isHittable)
        fixture.failNextRequest(method: "GET", path: "/api/catalog/schedules")
        more.tap()
        let retry = app.buttons["public_schedule_retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        reveal(retry)
        // A partially visible row can be hittable at the bottom screen edge.
        // Keep the tap inside the list and above the floating iPhone tab bar.
        let list = app.collectionViews.firstMatch
        func retryViewport() -> CGRect {
            var viewport = list.frame.intersection(app.frame.insetBy(dx: 0, dy: 40))
            if app.tabBars.firstMatch.exists {
                viewport.size.height = max(0, min(viewport.maxY, app.tabBars.firstMatch.frame.minY - 8) - viewport.minY)
            }
            return viewport
        }
        for _ in 0..<8 {
            if retry.exists && retry.isHittable
                && retryViewport().contains(retry.frame) { break }
            list.swipeUp()
        }
        XCTAssertTrue(retry.isHittable)
        XCTAssertTrue(retryViewport().contains(retry.frame))
        let failedRequest = try XCTUnwrap(fixture.requests.last { $0.path == "/api/catalog/schedules" })
        let previousRequests = fixture.requests.filter { $0.path == "/api/catalog/schedules" }.count
        retry.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let retried = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            self.fixture.requests.filter { $0.path == "/api/catalog/schedules" }.count == previousRequests + 1
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [retried], timeout: 10), .completed)
        let retryRequest = try XCTUnwrap(fixture.requests.last { $0.path == "/api/catalog/schedules" })
        XCTAssertEqual(retryRequest.method, "GET")
        XCTAssertEqual(retryRequest.query, failedRequest.query)
        XCTAssertEqual(retryRequest.query["page"], "2")
        XCTAssertEqual(retryRequest.query["sectionCode"], "MATH101.01")
        let recovered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: retry)
        XCTAssertEqual(XCTWaiter.wait(for: [recovered], timeout: 10), .completed)
        let last = app.buttons["public_schedule_1031_section"]
        for _ in 0..<8 {
            if last.exists && last.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(last.waitForExistence(timeout: 10))
        XCTAssertFalse(more.exists)
        open("public_schedule_filters")
        let section = app.textFields["public_schedule_section_code"]
        XCTAssertEqual(section.value as? String, "MATH101.01")
        section.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        section.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "MATH101.01".count))
        let cleared = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let value = section.value as? String else { return false }
            return value.isEmpty || value == section.placeholderValue
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [cleared], timeout: 5), .completed)
        section.typeText("MISSING")
        XCTAssertEqual(section.value as? String, "MISSING")
        open("public_schedule_apply")
        XCTAssertTrue(app.staticTexts["No schedules match these filters."].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["public_schedule_1001_section"].exists)
        open("public_schedule_filters")
        XCTAssertEqual(app.textFields["public_schedule_section_code"].value as? String, "MISSING")
        open("public_schedule_reset")
        open("public_schedule_apply")
        XCTAssertTrue(app.buttons["public_schedule_1001_section"].waitForExistence(timeout: 10))
        XCTAssertFalse(fixture.requests.contains { $0.headers["authorization"] != nil })
    }

    @MainActor
    private func publicScheduleEntry(language: String, locale: String) throws {
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
        app.launchEnvironment.removeValue(forKey: "UI_TEST_SERVER_ACCESS_TOKEN")
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", locale, "UI_TEST_SKIP_ONBOARDING"]
        app.launch()
        PrimaryNavigation.select("Campus", index: 2, in: app)
        open("discover_catalog")
        XCTAssertTrue(app.buttons["catalog_section_42"].waitForExistence(timeout: 10))
        publicScheduleCapture("Catalog", language: language)
        openPublicSchedule(titled: language == "en" ? "Public schedule" : "公开课表")
        XCTAssertTrue(app.buttons["public_schedule_1001_section"].waitForExistence(timeout: 10))
        waitForRequest("/api/catalog/schedules", query: ["page": "1", "pageSize": "30", "locale": language == "en" ? "en-us" : "zh-cn"])
        publicScheduleCapture("Results", language: language)
    }

    @MainActor
    private func openPublicSchedule(titled title: String) {
        let link = app.buttons["catalog_public_schedule"]
        reveal(link)
        guard requireJourneyCondition("Expected one visible \(title) label inside the link", timeout: 10, condition: {
            guard let button = try? link.snapshot(), button.isEnabled, button.label == title else { return false }
            let labels = button.children.filter { $0.elementType == .staticText && $0.label == title }
            guard labels.count == 1, let label = labels.first else { return false }
            return !label.frame.isEmpty && button.frame.contains(label.frame)
        }) else { return }
        let label = link.children(matching: .staticText)[title]
        guard requireJourneyCondition("Expected a tappable \(title) label", timeout: 10, condition: {
            label.isHittable
        }) else { return }
        label.tap()
        XCTAssertTrue(app.buttons["public_schedule_filters"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func publicScheduleCapture(_ page: String, language: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "after-public-schedule-\(page)-\(language)-\(app.frame.width > 700 ? "iPad" : "iPhone")"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    private func type(_ value: String, into id: String) {
        let field = app.textFields[id]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(value)
    }

    @MainActor
    private func capture(_ page: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "after-m6-\(page)" + (app.frame.width > 700 ? "-iPad" : "")
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    private func reveal(_ element: XCUIElement) {
        for _ in 0..<8 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        for _ in 0..<8 {
            if element.exists && element.isHittable { return }
            app.swipeDown()
        }
    }

    @MainActor
    private func open(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons.matching(identifier: id).firstMatch
        app.openJourneyButton(button, named: id, file: file, line: line)
    }

    @MainActor
    private func assertText(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let element = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        reveal(element)
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Missing text: \(text)", file: file, line: line)
    }

    private func waitForRequest(_ path: String, query: [String: String] = [:]) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            self.fixture.requests.contains { request in
                request.method == "GET" && request.path == path && query.allSatisfy { request.query[$0.key] == $0.value }
            }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed)
    }
}
