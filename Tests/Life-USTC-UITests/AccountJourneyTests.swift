import XCTest

final class AccountJourneyTests: XCTestCase {
    private var fixture: ServerJourneyHTTPFixture!
    private var app: XCUIApplication!
    private let sidebarLabels = ["Show Sidebar", "Hide Sidebar", "Sidebar", "显示边栏", "隐藏边栏", "边栏"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        fixture = ServerJourneyHTTPFixture(workspace: true, accountJourney: true)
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
    func testAccountManagementOpensSupportedWebsitePagesAndRefreshesProfileOnReturn() throws {
        launchAccount()
        capture("Settings")
        try open("settings_server_account")
        // During the push the rows can appear before the Back button is ready.
        let backButton = app.navigationBars["Server Account"].buttons
            .matching(NSPredicate(format: "identifier == %@ AND enabled == true", "BackButton")).element
        guard requireJourneyCondition("Expected Back on Server Account", timeout: 5, condition: {
            backButton.exists && backButton.isHittable
        }) else { return }
        capture("ServerAccount")
        try open("server_account_management")
        assertText("These settings open the Life@USTC website.")
        capture("AccountManagement")
        let pages = [("profile", "/account/settings/profile"), ("preferences", "/account/settings/preferences"),
                     ("accounts", "/account/settings/accounts"), ("security", "/account/settings/security"),
                     ("authorizations", "/account/settings/authorizations"), ("administration", "/admin"),
                     ("danger", "/account/settings/danger")]
        let applicationFrame = app.frame
        XCTAssertFalse(applicationFrame.isEmpty)
        for (id, path) in pages {
            let previousReads = requestCount("GET", "/api/account/profile")
            try open("account_web_\(id)")
            waitForRequest("GET", path, timeout: 45)
            let request = try XCTUnwrap(fixture.requests.last { $0.path == path })
            XCTAssertNil(request.headers["authorization"], "Website must authenticate its own session")
            closeWebsite(returningTo: "account_web_\(id)", applicationFrame: applicationFrame)
            waitUntil { self.requestCount("GET", "/api/account/profile") > previousReads }
        }
        back()
        assertText("Updated Fixture Student")
    }

    @MainActor
    func testActivityPaginationFailureRetainsHistoryAndRetriesTheSameCursor() throws {
        launchAccount()
        try open("settings_account_management")
        try open("account_app_activity")
        waitForRequest("GET", "/api/account/client-activity", query: ["limit": "30"])
        XCTAssertTrue(app.navigationBars["This App's Activity"].waitForExistence(timeout: 10))
        assertText("Comment posted")
        assertText("Succeeded")
        fixture.failNextRequest(method: "GET", path: "/api/account/client-activity")
        try open("account_activity_load_more")
        assertText("Workspace fixture unavailable")
        assertText("Comment posted")
        try open("Retry")
        assertText("File deleted")
        assertText("Denied")
        assertText("Comment posted")
        XCTAssertFalse(app.buttons["account_activity_load_more"].exists)
        let pages = fixture.requests.filter { $0.path == "/api/account/client-activity" }
        XCTAssertEqual(pages.count, 3)
        XCTAssertNil(pages[0].query["cursor"])
        XCTAssertEqual(pages[1].query["cursor"], AccountJourneyHTTPState.cursor)
        XCTAssertEqual(pages[2].query["cursor"], AccountJourneyHTTPState.cursor)
        XCTAssertTrue(pages.allSatisfy { $0.headers["authorization"] == "Bearer \(ServerJourneyHTTPFixture.token)" })
        capture("AccountActivity")
    }

    @MainActor
    func testSignedOutAccountDoesNotReadPrivateAppActivity() throws {
        app.launchEnvironment.removeValue(forKey: "UI_TEST_SERVER_ACCESS_TOKEN")
        launchAccount()
        assertText("Not signed in")
        XCTAssertFalse(app.buttons["settings_account_management"].exists)
        XCTAssertFalse(fixture.requests.contains { $0.path == "/api/account/client-activity" })
    }

    @MainActor
    private func launchAccount() {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        PrimaryNavigation.openAccount("settings", in: app)
        XCTAssertTrue(app.buttons["settings_account_management"].waitForExistence(timeout: 3)
                      || app.otherElements["settings_server_account"].exists
                      || app.staticTexts["Not signed in"].exists)
    }

    @MainActor
    private func closeWebsite(returningTo pageID: String, applicationFrame: CGRect) {
        // Safari's Close button is in the top bar. Avoid searching the web page for it.
        let browser = app.otherElements.matching(NSPredicate(format: "identifier BEGINSWITH %@", "BrowserView")).element
        let bar = browser.children(matching: .other).matching(identifier: "TopBrowserBar").element
        let done = bar.children(matching: .button).matching(NSPredicate(
            format: "identifier == %@ AND label IN %@ AND enabled == true", "Close", ["Done", "Close", "完成", "关闭"]
        )).element
        guard done.waitForExistence(timeout: 10) else {
            XCTFail("Missing website Close button")
            return
        }
        guard browser.waitForExistence(timeout: 10) else {
            XCTFail("Missing website browser")
            return
        }
        guard requireJourneyCondition(
            "The website Close control should be hittable within ten seconds",
            timeout: 10, condition: { done.isHittable }
        ) else { return }
        let readsBeforeClose = requestCount("GET", "/api/account/profile")
        done.tap()
        let management = app.navigationBars["Account Management"]
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        let returnedToPage: () -> Bool = {
            // The sheet's onDismiss starts this read. Avoid querying Safari's retiring remote view.
            guard ProcessInfo.processInfo.systemUptime < deadline,
                  self.requestCount("GET", "/api/account/profile") > readsBeforeClose,
                  ProcessInfo.processInfo.systemUptime < deadline,
                  let snapshot = try? self.app.snapshot(),
                  ProcessInfo.processInfo.systemUptime <= deadline else { return false }
            var pending = snapshot.children
            var hasManagement = false
            var hasPage = false
            while let element = pending.popLast() {
                // Inspect one captured hierarchy; absence is not a live query.
                if element.elementType == .other && element.identifier.hasPrefix("BrowserView") {
                    return false
                }
                if element.elementType == .navigationBar
                    && (element.identifier == "Account Management" || element.label == "Account Management") {
                    hasManagement = true
                }
                if element.elementType == .button && element.identifier == pageID {
                    hasPage = element.isEnabled && !element.frame.isEmpty
                        && element.frame.intersects(applicationFrame)
                }
                pending.append(contentsOf: element.children)
            }
            return hasManagement && hasPage && ProcessInfo.processInfo.systemUptime <= deadline
        }
        // Check the return immediately. The waiter delays its first poll.
        if !returnedToPage() {
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else {
                XCTFail("Could not verify dismissal to \(pageID) within ten seconds")
                return
            }
            waitUntil(timeout: remaining, returnedToPage)
        }
        // The composite wait above already includes this exact presence check.
        XCTAssertTrue(management.exists)
    }

    @MainActor
    private func capture(_ page: String) {
        let suffix = app.frame.width > 700 ? "-iPad" : ""
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "after-m5-\(page)" + suffix
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    private enum InteractionFailure: Error {
        case unavailableControl
    }

    @MainActor
    private func open(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let button = app.buttons.matching(identifier: id).firstMatch
        guard app.openJourneyButton(button, named: id, file: file, line: line) else {
            throw InteractionFailure.unavailableControl
        }
    }

    @MainActor
    private func assertText(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let element = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        for _ in 0..<6 {
            if element.exists && element.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Missing text: \(text)", file: file, line: line)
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

    private func waitForRequest(_ method: String, _ path: String, query: [String: String] = [:], timeout: TimeInterval = 10) {
        waitUntil(timeout: timeout) {
            self.fixture.requests.contains { request in
                request.method == method && request.path == path && query.allSatisfy { request.query[$0.key] == $0.value }
            }
        }
    }

    private func waitUntil(timeout: TimeInterval = 10, _ condition: @escaping () -> Bool) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed)
    }
}
