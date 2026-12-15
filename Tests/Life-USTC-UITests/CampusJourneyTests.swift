import UIKit
import XCTest

final class CampusJourneyTests: XCTestCase {
    private var fixture: ServerJourneyHTTPFixture!
    private var app: XCUIApplication!
    private let sidebarLabels = ["Show Sidebar", "Hide Sidebar", "Sidebar", "显示边栏", "隐藏边栏", "边栏"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        fixture = ServerJourneyHTTPFixture(workspace: true, campus: true)
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "UI_TEST_SKIP_ONBOARDING"]
        app.launchEnvironment["UI_TEST_SERVER_URL"] = try fixture.start().absoluteString
        app.launchEnvironment["UI_TEST_SKIP_ONBOARDING"] = "1"
        app.launchEnvironment["UI_TEST_SERVER_ACCESS_TOKEN"] = ServerJourneyHTTPFixture.token
    }

    override func tearDownWithError() throws {
        if (testRun?.failureCount ?? 0) > 0 {
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.lifetime = .keepAlways
            add(screenshot)
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
            let requests = XCTAttachment(string: fixture.requests.map { "\($0.method) \($0.path) \($0.query)" }.joined(separator: "\n"))
            requests.lifetime = .keepAlways
            add(requests)
        }
        app.terminate()
        fixture.stop()
    }

    @MainActor
    func testFeatureLayoutPersistsAndSearchShowsMatchingServicesOrAnEmptyState() {
        launchDiscover()
        open("discover_university")
        let layout = app.buttons.matching(identifier: "feature_layout")
        XCTAssertTrue(layout.element.waitForExistence(timeout: 10))
        let original = layout.element.label
        guard original == "Show as List" || original == "Show as Grid" else {
            XCTFail("Unexpected layout action: \(original)")
            return
        }
        let alternate = original == "Show as List" ? "Show as Grid" : "Show as List"
        let changed = layout.matching(NSPredicate(format: "label == %@", alternate)).element
        let restored = layout.matching(NSPredicate(format: "label == %@", original)).element
        open("feature_layout")
        XCTAssertTrue(changed.waitForExistence(timeout: 5))

        app.terminate()
        launchDiscover()
        open("discover_university")
        XCTAssertTrue(changed.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["feature_curriculum"].exists)
        open("feature_layout")
        XCTAssertTrue(restored.waitForExistence(timeout: 5))

        let field = app.searchFields.element
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let exam = app.buttons["feature_exam"]
        XCTAssertTrue(exam.exists)
        field.tap()
        field.typeText("cUrRiC")
        let curriculum = app.buttons["feature_curriculum"]
        waitUntil { curriculum.exists && !exam.exists }
        field.typeText("zzz")
        let empty = app.descendants(matching: .any).matching(identifier: "feature_search_empty").firstMatch
        XCTAssertTrue(empty.waitForExistence(timeout: 5))
        XCTAssertFalse(curriculum.exists)
    }

    @MainActor
    func testCatalogSearchOpensNativeSectionCourseAndTeacherDetails() throws {
        launchDiscover()
        capture("Discover")
        open("discover_search")
        let field = app.searchFields.firstMatch
        if !field.exists { app.swipeDown() }
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Calculus")
        waitForRequest("GET", "/api/search", query: ["q": "Calculus", "scope": "catalog"])
        openSearchResult("campus_search_section:42")
        waitForRequest("GET", "/api/catalog/sections/42")
        XCTAssertTrue(app.buttons["section_subscribe"].waitForExistence(timeout: 10))
        back()
        openSearchResult("campus_search_course:1001")
        waitForRequest("GET", "/api/catalog/courses/1001")
        assertText("Calculus")
        back()
        openSearchResult("campus_search_teacher:3")
        waitForRequest("GET", "/api/catalog/teachers/3")
        back()
        capture("Search")
        XCTAssertFalse(fixture.requests.contains { $0.path == "/api/catalog/sections/7" })
    }

    @MainActor
    func testLinkPinFailureKeepsConfirmedStateAndRetryPersistsExplicitUnpin() throws {
        fixture.failNextRequest(method: "POST", path: "/api/workspace/link-pins/batch")
        launchDiscover()
        open("discover_links")
        waitForRequest("GET", "/api/workspace/link-pins")
        let pin = app.buttons.matching(identifier: "campus_pin_academic").firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 10))
        XCTAssertEqual(pin.label, "Unpin Link")
        capture("Links")
        open("campus_pin_academic")
        assertText("Workspace fixture unavailable")
        XCTAssertEqual(pin.label, "Unpin Link")
        open("Retry")
        waitUntil { self.requestCount("POST", "/api/workspace/link-pins/batch") == 2 }
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Pin Link"), object: pin)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        let request = try XCTUnwrap(fixture.requests.last { $0.method == "POST" && $0.path == "/api/workspace/link-pins/batch" })
        XCTAssertEqual(request.jsonBody["items"] as? [[String: String]], [["slug": "academic", "action": "unpin"]])
        back()
        open("discover_links")
        XCTAssertTrue(pin.waitForExistence(timeout: 10))
        XCTAssertEqual(pin.label, "Pin Link")
    }

    @MainActor
    func testPinReadFailureLeavesSearchAvailableAndRequiresRetryBeforeWriting() throws {
        fixture.failNextRequest(method: "GET", path: "/api/workspace/link-pins")
        launchDiscover()
        open("discover_links")
        assertText("Workspace fixture unavailable")
        XCTAssertFalse(app.buttons["campus_pin_academic"].exists)
        let field = app.searchFields.firstMatch
        if !field.exists { app.swipeDown() }
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("jiaowu")
        field.typeText("\n")
        waitUntil { !self.app.keyboards.firstMatch.exists }
        XCTAssertEqual(field.value as? String, "jiaowu")
        assertText("Academic Portal")
        XCTAssertFalse(app.staticTexts["University Library"].exists)
        XCTAssertEqual(requestCount("GET", "/api/workspace/link-pins"), 1)
        XCTAssertEqual(requestCount("POST", "/api/workspace/link-pins/batch"), 0)
        open("Retry")
        waitUntil { self.requestCount("GET", "/api/workspace/link-pins") == 2 }
        XCTAssertTrue(app.buttons.matching(identifier: "campus_pin_academic").firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Workspace fixture unavailable"].exists)
        XCTAssertEqual(requestCount("POST", "/api/workspace/link-pins/batch"), 0)
    }

    @MainActor
    func testUniversityTimetableShowsPublishedTimesAndDistinguishesEmptySunday() throws {
        app.launchArguments += ["-showBeforeBus", "YES"]
        launchDiscover()
        open("discover_university")
        open("feature_bus_timetable")
        waitForRequest("GET", "/api/catalog/bus")

        let weekday = app.segmentedControls.buttons["Weekday"]
        guard app.openJourneyButton(weekday, named: "Weekday") else { return }
        let arrival = app.staticTexts["23:55"].firstMatch
        guard requireJourneyCondition("Expected the last published weekday arrival", timeout: 10, condition: {
            weekday.isSelected && arrival.exists && arrival.isHittable
        }) else { return }
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "university-bus-weekday"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        let sunday = app.segmentedControls.buttons["Sunday"]
        guard app.openJourneyButton(sunday, named: "Sunday") else { return }
        let empty = app.staticTexts["No trips for this selection."]
        guard requireJourneyCondition("Expected Sunday without weekday trips", timeout: 10, condition: {
            sunday.isSelected && empty.exists && empty.isHittable && !arrival.exists
        }) else { return }
        open("bus_timetable_settings")
        XCTAssertTrue(app.navigationBars["Bus Settings"].waitForExistence(timeout: 10))
        XCTAssertEqual(requestCount("GET", "/api/catalog/bus"), 1)
        XCTAssertFalse(fixture.requests.contains { $0.path == "/api/workspace/bus-preferences" })
    }

    @MainActor
    func testUniversityTimetableReturnsToTheFirstRouteOnDayChangeAtLargeType() throws {
        fixture.enableBusParityFixture()
        app.launchArguments += [
            "-UIPreferredContentSizeCategoryName", UIContentSizeCategory.accessibilityExtraLarge.rawValue
        ]
        launchDiscover()
        open("discover_university")
        open("feature_bus_timetable")
        waitForRequest("GET", "/api/catalog/bus")

        let outbound = app.staticTexts["East Campus → Gaoxin Campus"]
        let inbound = app.staticTexts["Gaoxin Campus → East Campus"]
        guard requireJourneyCondition("Expected the outbound heading", timeout: 10, condition: {
            outbound.exists && outbound.isHittable
        }) else { return }
        outbound.swipeLeft()
        guard requireJourneyCondition("Expected the return route after one swipe", timeout: 10, condition: {
            inbound.exists && inbound.isHittable && (!outbound.exists || !outbound.isHittable)
        }) else { return }
        let saturday = app.segmentedControls.buttons["Saturday"]
        let other = saturday.isSelected ? app.segmentedControls.buttons["Sunday"] : saturday
        guard app.openJourneyButton(other, named: "Other service day") else { return }
        guard requireJourneyCondition("Expected the new day to start on the first route", timeout: 10, condition: {
            other.isSelected && outbound.exists && outbound.isHittable && (!inbound.exists || !inbound.isHittable)
        }) else { return }
        let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screen.name = "university-bus-large-route"
        screen.lifetime = .keepAlways
        add(screen)
        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = "university-bus-large-route-elements"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        XCTAssertEqual(requestCount("GET", "/api/catalog/bus"), 1)
    }

    @MainActor
    func testBusUsesExplicitRouteAndSavesPreferenceOnlyAfterUserRequest() throws {
        launchDiscover()
        open("discover_bus")
        waitForRequest("GET", "/api/catalog/bus/next", query: ["originCampusId": "1", "destinationCampusId": "2"])
        assertText("23:00")
        assertText("23:30")
        capture("Bus")
        XCTAssertEqual(requestCount("POST", "/api/workspace/bus-preferences"), 0)
        let toggle = app.switches["Show Departed Trips"]
        let list = app.collectionViews.firstMatch
        let tabBar = app.tabBars.firstMatch
        func switchIsClearOfNavigation() -> Bool {
            guard toggle.exists && toggle.isHittable else { return false }
            var viewport = list.frame.intersection(app.frame.insetBy(dx: 0, dy: 40))
            if tabBar.exists && tabBar.frame.midY > app.frame.midY {
                viewport.size.height = max(0, min(viewport.maxY, tabBar.frame.minY - 8) - viewport.minY)
            }
            return viewport.contains(toggle.frame)
        }
        for _ in 0..<6 {
            // XCTest can mark a clipped row as hittable at the floating tab bar.
            if switchIsClearOfNavigation() { break }
            list.swipeUp()
        }
        guard toggle.waitForExistence(timeout: 10) else {
            XCTFail("Missing departed-trips switch")
            return
        }
        let switches = toggle.switches
        guard switches.element.waitForExistence(timeout: 5) else {
            XCTFail("Missing native departed-trips switch")
            return
        }
        guard switches.element.value as? String == "0" else {
            XCTFail("Expected departed trips to start hidden")
            return
        }
        // Resolve the off state and enabled flag in the same live query as the hit test.
        let control = switches.matching(NSPredicate(format: "enabled == true AND value == '0'")).element
        guard requireJourneyCondition(
            "The native departed-trips switch should be enabled and hittable within five seconds",
            timeout: 5, condition: { control.isHittable }
        ) else { return }
        guard switchIsClearOfNavigation() else {
            XCTFail("Departed-trips switch is clipped by navigation")
            return
        }
        // Press the off-position thumb once. A horizontal drag can navigate back.
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).press(forDuration: 0.2)
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: toggle)
        guard XCTWaiter.wait(for: [changed], timeout: 5) == .completed else {
            XCTFail("Departed-trips switch did not turn on")
            return
        }
        XCTAssertEqual(requestCount("POST", "/api/workspace/bus-preferences"), 0)
        fixture.failNextRequest(method: "POST", path: "/api/workspace/bus-preferences")
        open("bus_save_preferences")
        let errorMessage = assertText("Workspace fixture unavailable")
        let path = "/api/workspace/bus-preferences"
        XCTAssertEqual(requestCount("POST", path), 1)
        let failed = try XCTUnwrap(fixture.requests.last { $0.method == "POST" && $0.path == path })
        open("bus_preferences_retry")
        waitUntil { self.requestCount("POST", path) == 2 }
        let saved = try XCTUnwrap(fixture.requests.last { $0.method == "POST" && $0.path == path })
        XCTAssertEqual(saved.jsonBody as NSDictionary, failed.jsonBody as NSDictionary)
        XCTAssertEqual(saved.jsonBody["preferredOriginCampusId"] as? Int, 1)
        XCTAssertEqual(saved.jsonBody["preferredDestinationCampusId"] as? Int, 2)
        XCTAssertEqual(saved.jsonBody["showDepartedTrips"] as? Bool, true)
        let button = app.buttons["bus_save_preferences"]
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == false"), object: button)
        let cleared = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: errorMessage)
        XCTAssertEqual(XCTWaiter.wait(for: [finished, cleared], timeout: 10), .completed)
        app.terminate()
        launchDiscover()
        open("discover_bus")
        waitUntil { self.requestCount("GET", "/api/workspace/bus-preferences") >= 2 }
        for _ in 0..<6 {
            if toggle.exists && toggle.isHittable { break }
            app.swipeUp()
        }
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertEqual(requestCount("POST", path), 2)
    }

    @MainActor
    func testWeatherSwitchesCanonicalLocationsAndShowsForecastProvenance() throws {
        launchDiscover()
        open("discover_weather")
        waitForRequest("GET", "/api/catalog/weather", query: ["locationKey": "ustc-main"])
        assertText("Partly cloudy")
        assertText("Observed at")
        capture("Weather")
        let locations = app.segmentedControls["weather_location"]
        let gaoxin = locations.buttons["Gaoxin Campus"]
        for _ in 0..<6 {
            if gaoxin.exists && gaoxin.isHittable { break }
            app.swipeDown()
        }
        XCTAssertTrue(gaoxin.waitForExistence(timeout: 10))
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "enabled == true AND hittable == true"), object: gaoxin)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed, "Gaoxin Campus should be actionable")
        gaoxin.tap()
        let selected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "selected == true"), object: gaoxin)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 10), .completed, "Gaoxin Campus should be selected")
        waitForRequest("GET", "/api/catalog/weather", query: ["locationKey": "ustc-gaoxin"])
        XCTAssertTrue(app.staticTexts["Sleet"].waitForExistence(timeout: 10))
        assertText("Hourly Forecast")
        assertText("Daily Forecast")
        assertText("No active weather alerts.")
        assertText("Weather providers: AMap, Open-Meteo")
    }

    @MainActor
    func testRoomLookupNormalizesCodeAndDisplaysUnavailableResultWithoutGuessingMap() throws {
        launchDiscover()
        open("discover_rooms")
        let field = app.textFields["room_code"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("gt-999")
        open("room_lookup")
        waitForRequest("GET", "/api/catalog/rooms/GT-999/map")
        assertText("Map unavailable")
        assertText("No map is available for this room code.")
        XCTAssertFalse(app.buttons["Expand Map"].exists)
        capture("RoomMap")
    }

    @MainActor
    func testAnonymousBusRoutePersistsAfterLeavingThePlannerWithoutPrivateRequests() throws {
        fixture.enableBusParityFixture()
        app.launchEnvironment["UI_TEST_SERVER_ACCESS_TOKEN"] = nil
        launchDiscover()
        open("discover_bus")
        selectBusCampus("bus_origin", field: "From", campus: "East Campus")
        selectBusCampus("bus_destination", field: "To", campus: "Gaoxin Campus")
        assertText("23:00")
        open("bus_reverse")
        waitForRequest("GET", "/api/catalog/bus/next", query: ["originCampusId": "2", "destinationCampusId": "1"])
        back()
        open("discover_bus")
        waitUntil {
            self.fixture.requests.filter {
                $0.path == "/api/catalog/bus/next" && $0.query["originCampusId"] == "2" && $0.query["destinationCampusId"] == "1"
            }.count >= 2
        }
        XCTAssertFalse(fixture.requests.contains { $0.path.hasPrefix("/api/workspace/") })
        XCTAssertFalse(app.buttons["bus_save_preferences"].exists)
        captureM6("BusRecentRoute")
    }

    @MainActor
    func testBusMapShowsEstimatedVehicleAndExplainsTimetableProvenance() throws {
        fixture.enableBusParityFixture()
        launchDiscover()
        open("discover_bus")
        open("Shuttle Map")
        assertText("Bus positions are timetable estimates, not GPS locations.")
        let estimate = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Estimated bus location")).firstMatch
        XCTAssertTrue(estimate.waitForExistence(timeout: 10))
        captureM6("BusMap")
    }

    @MainActor
    private func captureM6(_ page: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "after-m6-\(page)" + (app.frame.width > 700 ? "-iPad" : "")
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    private func launchDiscover() {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        PrimaryNavigation.select("Campus", index: 2, in: app)
        XCTAssertTrue(app.buttons["discover_catalog"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func capture(_ page: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "after-m4-\(page)" + (app.frame.width > 700 ? "-iPad" : "")
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    private func openSearchResult(_ id: String) {
        let result = app.buttons.containing(.staticText, identifier: id).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        for _ in 0..<6 {
            if result.isHittable { break }
            app.swipeUp()
        }
        result.tap()
    }

    @MainActor
    private func selectBusCampus(
        _ id: String, field: String, campus: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let picker = app.buttons.matching(identifier: id).firstMatch
        guard app.openJourneyButton(picker, named: id, file: file, line: line) else { return }

        // The selected value can contain the same campus name as the menu option.
        let options = app.buttons.matching(NSPredicate(format: "label == %@", campus))
        let option = options.firstMatch
        guard option.waitForExistence(timeout: 10), options.count == 1 else {
            XCTFail("Expected one campus option: \(campus)", file: file, line: line)
            return
        }
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "enabled == true AND hittable == true"), object: option)
        guard XCTWaiter.wait(for: [ready], timeout: 10) == .completed else {
            XCTFail("Unavailable campus option: \(campus)", file: file, line: line)
            return
        }
        option.tap()

        let selected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "\(field), \(campus)"), object: picker)
        let dismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: option)
        XCTAssertEqual(XCTWaiter.wait(for: [selected, dismissed], timeout: 10), .completed,
                       "Picker did not settle on \(campus)", file: file, line: line)
    }

    @MainActor
    private func open(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons.matching(identifier: id).firstMatch
        app.openJourneyButton(button, named: id, file: file, line: line)
    }

    @MainActor
    @discardableResult
    private func assertText(_ text: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        for _ in 0..<6 {
            if element.exists && element.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Missing text: \(text)", file: file, line: line)
        return element
    }

    @MainActor
    private func back() {
        let button = app.navigationBars.buttons.matching(NSPredicate(format: "NOT (label IN %@) AND NOT (identifier IN %@)", sidebarLabels, ["account_menu", "account_destination_done"])).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
    }

    private func requestCount(_ method: String, _ path: String) -> Int {
        fixture.requests.filter { $0.method == method && $0.path == path }.count
    }

    private func waitForRequest(_ method: String, _ path: String, query: [String: String] = [:]) {
        waitUntil {
            self.fixture.requests.contains { request in
                request.method == method && request.path == path && query.allSatisfy { request.query[$0.key] == $0.value }
            }
        }
    }

    private func waitUntil(_ condition: @escaping () -> Bool) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed)
    }
}
