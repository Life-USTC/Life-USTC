import UIKit
import XCTest

/// Native UI integration with a stateful wire peer, independent of production OAuth.
final class WorkspaceJourneyTests: XCTestCase {
    private var fixture: ServerJourneyHTTPFixture!
    private var app: XCUIApplication!
    private let todoID = WorkspaceTodoHTTPState.initialTodoID
    private let homeworkID = WorkspaceLearningHTTPState.pendingHomeworkID
    private let sidebarLabels = ["Show Sidebar", "Hide Sidebar", "Sidebar", "显示边栏", "隐藏边栏", "边栏"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        fixture = ServerJourneyHTTPFixture(workspace: true)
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
    func testSignedOutCalendarKeepsSignInReachableAtLargestType() throws {
        let app = try XCTUnwrap(self.app)
        app.launchEnvironment["UI_TEST_SERVER_ACCESS_TOKEN"] = nil
        app.launchArguments += [
            "-UIPreferredContentSizeCategoryName", UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue
        ]
        app.launch()
        selectTab("Calendar", index: 1)
        let calendar = app.navigationBars["My Calendar"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Sign in to use workspace features"].waitForExistence(timeout: 10))

        let button = app.buttons["Sign In"]
        func reachable() -> Bool {
            guard button.exists, button.isEnabled, button.isHittable else { return false }
            let frame = button.frame
            return !frame.isEmpty && app.frame.contains(frame) && frame.minY >= calendar.frame.maxY
                && app.tabBars.allElementsBoundByIndex.allSatisfy { !$0.frame.intersects(frame) }
        }
        if !reachable() { app.swipeUp() }
        guard requireJourneyCondition("Expected the whole Sign In button", timeout: 10, condition: reachable) else { return }
        let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screen.name = "workspace-calendar-large-sign-in"
        screen.lifetime = .keepAlways
        add(screen)
        XCTAssertFalse(fixture.requests.contains { $0.path.hasPrefix("/api/workspace/") })
    }

    @MainActor
    func testHomeShowsActionableGroupsAndTypedDestinations() throws {
        app.launch()
        waitForRequest("GET", "/api/workspace/overview/actionable", query: ["locale": "en-us"])
        XCTAssertTrue(app.staticTexts["Happening now"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Needs attention"].exists)
        capture("Home")
        open("workspace_event_schedule:901")
        waitForRequest("GET", "/api/catalog/sections/42")
        XCTAssertTrue(app.buttons["section_subscribe"].waitForExistence(timeout: 10))
        back()

        open("home_deadlines_today")
        XCTAssertTrue(app.staticTexts["No pending deadlines"].waitForExistence(timeout: 10))
        back()
        open("home_deadlines_nextThreeDays")
        assertText("Read the notes and complete the assigned exercises.")
        open("workspace_event_homework_due:\(homeworkID)")
        waitForRequest("GET", "/api/community/section-homeworks/\(homeworkID)")
        XCTAssertTrue(app.staticTexts["Calculus problem set"].waitForExistence(timeout: 10))
        PrimaryNavigation.back(through: ["Homework", "Due in the next three days"], in: app, timeout: 10)
        open("home_deadlines_allPending")
        let beforeTodo = fixture.requests.count
        open("workspace_event_todo_due:\(todoID)")
        XCTAssertTrue(app.staticTexts["todo.detail.title"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["todo.detail.title"].label, "Review Calculus notes")
        assertTodoRead(todoID, since: beforeTodo)
    }

    @MainActor
    func testTodoCreateDeleteRefreshesHomeAndCalendar() throws {
        app.launch()
        selectTab("Calendar", index: 1)
        waitForRequest("GET", "/api/workspace/calendar/events")
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        let calendarReference = Date()
        let today = String(formatter.string(from: calendarReference).prefix(10))
        let tomorrow = String(formatter.string(from: calendarReference.addingTimeInterval(86400)).prefix(10))
        let day = app.segmentedControls["workspace_calendar_mode"].buttons["Day"]
        XCTAssertTrue(day.waitForExistence(timeout: 10))
        day.tap()
        open("Next period")
        waitForRequest("GET", "/api/workspace/calendar/events",
                       query: ["dateFrom": tomorrow, "dateTo": tomorrow])
        let originalCalendarReads = requestCount("GET", "/api/workspace/calendar/events")
        selectTab("Workspace", index: 0)
        open("home_todos")
        XCTAssertTrue(app.buttons["todo.edit.\(todoID)"].waitForExistence(timeout: 10))
        capture("Todos")
        open("todo.create")
        let title = "Prepare native journey notes"
        replaceText("todo.title", old: "", new: title)
        let notes = "Created through the app"
        let notesField = app.textFields["todo.notes"]
        XCTAssertTrue(notesField.waitForExistence(timeout: 10))
        notesField.tap()
        // The focused multiline field can report a different accessibility value on iPad.
        // The saved fixture request below verifies the exact text the editor submitted.
        notesField.typeText(notes)
        capture("TodoEditor")
        setDueDate(true)
        open("todo.save")
        waitForRequest("POST", "/api/workspace/todos")
        let created = try XCTUnwrap(fixture.workspaceTodos.first { $0["title"] as? String == title })
        let id = try XCTUnwrap(created["id"] as? String)
        XCTAssertNotNil(created["dueAt"] as? String)
        XCTAssertEqual(created["content"] as? String, notes)
        XCTAssertTrue(app.buttons["todo.edit.\(id)"].waitForExistence(timeout: 10))
        back()
        let event = app.buttons["workspace_event_todo_due:\(id)"]
        let titles = event.staticTexts.matching(NSPredicate(format: "label == %@", title))
        let screen = app.frame
        let navigation = app.navigationBars["Workspace"]
        let tabs = app.tabBars.firstMatch
        func encloses(_ outer: CGRect, _ inner: CGRect) -> Bool {
            !inner.isEmpty && outer.minX <= inner.minX && inner.maxX <= outer.maxX
                && outer.minY <= inner.minY && inner.maxY <= outer.maxY
        }
        func viewport() -> CGRect {
            let top = navigation.exists ? navigation.frame.maxY : screen.minY
            let bottom = tabs.exists ? tabs.frame.minY : screen.maxY
            return screen.intersection(CGRect(x: screen.minX, y: top, width: screen.width, height: max(0, bottom - top)))
        }
        func titleIsVisible() -> Bool {
            guard titles.count == 1, titles.element.isHittable else { return false }
            let row = event.frame
            return encloses(viewport(), row) && encloses(row, titles.element.frame)
        }
        if !event.exists && !app.revealJourneyButton(event) && !event.waitForExistence(timeout: 10) {
            XCTFail("Missing created todo on the workspace")
            return
        }
        // Back can leave this row partly behind either bar. A full swipe
        // can skip the whole visible range, so pan toward the middle.
        for _ in 0..<8 {
            let pane = viewport()
            let row = event.frame
            guard !row.isEmpty, row.minX >= pane.minX, row.maxX <= pane.maxX,
                  row.height <= pane.height, !encloses(pane, row) else { break }
            let limit = pane.height / 2
            let distance = min(limit, max(-limit, pane.midY - row.midY))
            let start = app.coordinate(withNormalizedOffset: CGVector(
                dx: (row.midX - screen.minX) / screen.width,
                dy: (pane.midY - distance / 2 - screen.minY) / screen.height
            ))
            let end = start.withOffset(CGVector(dx: 0, dy: distance))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: 230, thenHoldForDuration: 0.2)
        }
        guard requireJourneyCondition("Expected one actionable title inside the created todo", timeout: 10, condition: {
            event.isEnabled && event.isHittable && titleIsVisible()
        }) else { return }
        let beforeDetail = fixture.requests.count
        titles.element.press(forDuration: 0.2)
        XCTAssertTrue(app.staticTexts["todo.detail.title"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["todo.detail.title"].label, title)
        XCTAssertFalse(app.menus.firstMatch.exists)
        assertTodoRead(id, since: beforeDetail)
        capture("TodoDetail")
        let requestsBeforeCalendarReturn = fixture.requests.count
        selectTab("Calendar", index: 1)
        let returnedDay = app.segmentedControls["workspace_calendar_mode"].buttons["Day"]
        XCTAssertTrue(returnedDay.waitForExistence(timeout: 10))
        if !returnedDay.isSelected { returnedDay.tap() }
        let range = app.staticTexts["calendar_range"]
        let todayRange = "\(today) – \(today)"
        let tomorrowRange = "\(tomorrow) – \(tomorrow)"
        let returnedPeriod = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            returnedDay.isSelected && range.exists && [todayRange, tomorrowRange].contains(range.label)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [returnedPeriod], timeout: 10), .completed)
        if range.label == todayRange { open("Next period") }
        waitUntil {
            self.fixture.requests.dropFirst(requestsBeforeCalendarReturn).contains { request in
                request.method == "GET" && request.path == "/api/workspace/calendar/events"
                    && request.query["dateFrom"] == tomorrow && request.query["dateTo"] == tomorrow
            }
        }
        XCTAssertEqual(range.label, tomorrowRange)
        let beforeCalendarDetail = fixture.requests.count
        open("workspace_event_todo_due:\(id)")
        XCTAssertGreaterThan(requestCount("GET", "/api/workspace/calendar/events"), originalCalendarReads)
        open("todo.detail.delete")
        assertTodoRead(id, since: beforeCalendarDetail)
        let confirmation = app.buttons.matching(NSPredicate(
            format: "label == %@ AND identifier != %@", "Delete", "todo.detail.delete"
        )).firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
        confirmation.tap()
        waitForRequest("DELETE", "/api/workspace/todos/\(id)")
        XCTAssertTrue(app.staticTexts["Todo Unavailable"].waitForExistence(timeout: 10))
        XCTAssertFalse(fixture.workspaceTodos.contains { $0["id"] as? String == id })
        back()
        XCTAssertFalse(app.buttons["workspace_event_todo_due:\(id)"].exists)
    }

    @MainActor
    func testTodoEditClearsOptionalFieldsAndPreservesFailedDraft() throws {
        fixture.failNextRequest(method: "PATCH", path: "/api/workspace/todos/\(todoID)")
        app.launch()
        open("home_todos")
        open("todo.edit.\(todoID)")
        replaceText("todo.title", old: "Review Calculus notes", new: "Review revised notes")
        replaceText("todo.notes", old: "Prepare questions for the next seminar.", new: "")
        setDueDate(false)
        open("todo.save")
        XCTAssertTrue(app.staticTexts["todo.save.error"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["todo.title"].value as? String, "Review revised notes")
        XCTAssertEqual(fixture.workspaceTodos.first { $0["id"] as? String == todoID }?["title"] as? String,
                       "Review Calculus notes")
        let failed = try XCTUnwrap(fixture.requests.first { $0.method == "PATCH" && $0.path.hasSuffix(todoID) })
        XCTAssertTrue(failed.jsonBody["content"] is NSNull)
        XCTAssertTrue(failed.jsonBody["dueAt"] is NSNull)
        open("todo.save.retry")
        XCTAssertTrue(app.textFields["todo.title"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["todo.edit.\(todoID)"].exists)
        let saved = try XCTUnwrap(fixture.workspaceTodos.first { $0["id"] as? String == todoID })
        XCTAssertEqual(saved["title"] as? String, "Review revised notes")
        XCTAssertTrue(saved["content"] is NSNull)
        XCTAssertTrue(saved["dueAt"] is NSNull)
        XCTAssertEqual(requestCount("PATCH", "/api/workspace/todos/\(todoID)"), 2)
    }

    @MainActor
    func testTodoCompletionFailurePreservesPendingUntilRetry() throws {
        fixture.failNextRequest(method: "PATCH", path: "/api/workspace/todos/\(todoID)")
        app.launch()
        open("home_todos")
        open("todo.complete.\(todoID)")
        XCTAssertTrue(app.staticTexts["todo.mutation.error"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["todo.edit.\(todoID)"].exists)
        XCTAssertEqual(fixture.workspaceTodos.first { $0["id"] as? String == todoID }?["completed"] as? Bool, false)
        open("todo.mutation.retry")
        waitUntil { self.fixture.workspaceTodos.first { $0["id"] as? String == self.todoID }?["completed"] as? Bool == true }
        XCTAssertTrue(app.staticTexts["No Todos"].waitForExistence(timeout: 10))
        app.segmentedControls["todo.status"].buttons["Completed"].tap()
        XCTAssertTrue(app.buttons["todo.edit.\(todoID)"].waitForExistence(timeout: 10))
        XCTAssertEqual(requestCount("PATCH", "/api/workspace/todos/\(todoID)"), 2)
    }

    @MainActor
    func testHomeworkCompletionUsesServerTimestampAndTAHasNoManualAction() throws {
        let path = "/api/workspace/homeworks/\(homeworkID)/completion"
        fixture.failNextRequest(method: "PUT", path: path)
        app.launch()
        open("home_homeworks")
        waitForRequest("GET", "/api/workspace/homeworks")
        app.segmentedControls["homework.status"].buttons["All"].tap()
        let taID = WorkspaceLearningHTTPState.taHomeworkID
        XCTAssertFalse(app.buttons["homework.complete.\(taID)"].exists)
        XCTAssertTrue(app.buttons["homework.row.\(homeworkID)"].waitForExistence(timeout: 10))
        assertText("Read the notes and complete the assigned exercises.")
        XCTAssertEqual(requestCount("GET", "/api/community/section-homeworks/\(homeworkID)"), 0)
        capture("Homeworks")
        open("homework.complete.\(homeworkID)")
        XCTAssertTrue(app.staticTexts["Workspace fixture unavailable"].waitForExistence(timeout: 10))
        XCTAssertTrue(fixture.workspaceHomeworks.first { $0["id"] as? String == homeworkID }?["completion"] is NSNull)
        open("homework.mutation.retry")
        waitUntil {
            let homework = self.fixture.workspaceHomeworks.first { $0["id"] as? String == self.homeworkID }
            return (homework?["completion"] as? [String: Any])?["completedAt"] as? String == WorkspaceLearningHTTPState.completedAt
        }
        open("homework.row.\(homeworkID)")
        assertText("10:03")
        capture("HomeworkDetail")
        XCTAssertEqual(requestCount("PUT", path), 2)
        XCTAssertEqual(fixture.requests.first { $0.method == "PUT" && $0.path == path }?.jsonBody["completed"] as? Bool, true)
        back()
        open("homework.row.\(taID)")
        assertText("No completion is required for your teaching-assistant subscription.")
        XCTAssertFalse(app.buttons["homework.detail.complete"].exists)
        let request = try XCTUnwrap(fixture.requests.first { $0.path == "/api/workspace/homeworks" })
        XCTAssertTrue(request.headers["accept-language"]?.lowercased().hasPrefix("en") == true,
                      "The real URLSession homework request should carry the app locale")
    }

    @MainActor
    func testSubscribedExamsRetainUnknownDatesAndLinkUsingSectionJWID() throws {
        app.launch()
        open("home_exams")
        waitForRequest("GET", "/api/workspace/exams", query: ["includeDateUnknown": "true"])
        XCTAssertTrue(app.buttons["workspace.exam.\(WorkspaceLearningHTTPState.datedExamID)"].waitForExistence(timeout: 10))
        capture("Exams")
        open("workspace.exam.\(WorkspaceLearningHTTPState.undatedExamID)")
        assertText("Date unavailable")
        assertText("Time unavailable")
        assertText("Exam Hall 2")
        XCTAssertEqual(fixture.requests.filter { $0.path == "/api/workspace/exams" }.count, 1,
                       "Opening the selected exam should reuse the list's signed-in snapshot")
        capture("ExamDetail")
        open("workspace.exam.detail.section")
        waitForRequest("GET", "/api/catalog/sections/42")
        XCTAssertTrue(app.buttons["section_subscribe"].waitForExistence(timeout: 10))
        XCTAssertFalse(fixture.requests.contains { $0.path == "/api/catalog/sections/7" })
    }

    @MainActor
    func testCalendarFeedCopyAndSignOutClearMountedWorkspace() throws {
        app.launch()
        open("home_todos")
        XCTAssertTrue(app.buttons["todo.edit.\(todoID)"].waitForExistence(timeout: 10))
        selectTab("Calendar", index: 1)
        let mode = app.segmentedControls["workspace_calendar_mode"]
        XCTAssertTrue(mode.buttons["Semester"].waitForExistence(timeout: 10))
        mode.buttons["Semester"].tap()
        open("calendar_semester")
        open("2026 Fall")
        XCTAssertEqual(app.staticTexts["calendar_range"].label, "2026-09-01 – 2027-01-31")
        XCTAssertTrue(app.buttons["workspace_event_schedule:901"].waitForExistence(timeout: 10))
        capture("Calendar")
        open("calendar_feed")
        open("calendar_feed_copy")
        XCTAssertTrue(app.buttons["calendar_feed_copy"].label.contains("Copied"))
        capture("CalendarFeed")
        XCTAssertTrue(fixture.requests.allSatisfy { $0.method == "GET" })
        let request = try XCTUnwrap(fixture.requests.first { $0.path == "/api/workspace/calendar/events" })
        XCTAssertTrue(request.headers["accept-language"]?.lowercased().hasPrefix("en") == true,
                      "The real URLSession calendar request should carry the app locale")
        PrimaryNavigation.openAccount("settings", in: app)
        open("settings_server_account")
        open("Sign Out")
        PrimaryNavigation.openAccount("settings", in: app)
        XCTAssertTrue(app.buttons["Sign In"].waitForExistence(timeout: 10))
        let privateReads = fixture.requests.filter { $0.path.hasPrefix("/api/workspace/") }.count
        selectTab("Workspace", index: 0)
        open("home_todos")
        XCTAssertTrue(app.staticTexts["Sign In Required"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["todo.edit.\(todoID)"].exists)
        selectTab("Calendar", index: 1)
        XCTAssertFalse(app.buttons["workspace_event_schedule:901"].exists)
        XCTAssertFalse(app.buttons["calendar_feed_copy"].exists)
        XCTAssertEqual(fixture.requests.filter { $0.path.hasPrefix("/api/workspace/") }.count, privateReads)
    }

    @MainActor
    private func capture(_ page: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "after-workspace-\(page)" + (app.frame.width > 700 ? "-iPad" : "-iPhone")
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    private func assertTodoRead(_ id: String, since start: Int, file: StaticString = #filePath, line: UInt = #line) {
        let reads = fixture.requests.dropFirst(start).filter {
            $0.method == "GET" && $0.path.hasPrefix("/api/workspace/todos")
        }
        XCTAssertEqual(reads.map(\.path), ["/api/workspace/todos/\(id)"], file: file, line: line)
        XCTAssertTrue(reads.allSatisfy { $0.query.isEmpty }, file: file, line: line)
    }

    @MainActor
    private func open(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id]
        app.openJourneyButton(button, named: id, file: file, line: line)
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
    private func replaceText(_ id: String, old: String, new: String) {
        let field = app.textFields.matching(identifier: id).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        if !old.isEmpty {
            XCTAssertEqual(field.value as? String, old)
            field.press(forDuration: 1)
            let selectAll = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Select All")).firstMatch
            XCTAssertTrue(selectAll.waitForExistence(timeout: 5))
            selectAll.tap()
        }
        field.typeText(new.isEmpty ? XCUIKeyboardKey.delete.rawValue : new)
        requireJourneyCondition("Expected the edited value in \(id)", timeout: 10) {
            guard let value = field.value as? String else { return false }
            return new.isEmpty ? ["", "Notes"].contains(value) : value == new
        }
    }

    @MainActor
    private func setDueDate(_ enabled: Bool) {
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            let title = app.textFields["todo.title"]
            let notes = app.descendants(matching: .any).matching(identifier: "todo.notes").firstMatch
            let savedTitle = title.value as? String
            let savedNotes = notes.value as? String
            let hideKeyboard = keyboard.buttons["Hide keyboard"]
            if hideKeyboard.exists && hideKeyboard.isHittable {
                hideKeyboard.tap()
            } else {
                title.tap()
                title.typeText("\n")
            }
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
            XCTAssertEqual(title.value as? String, savedTitle)
            XCTAssertEqual(notes.value as? String, savedNotes)
        }
        let row = app.switches.matching(identifier: "todo.hasDueDate").element
        guard row.waitForExistence(timeout: 10) else {
            XCTFail("Missing Due Date row")
            return
        }
        let value = enabled ? "1" : "0"
        if row.value as? String != value {
            // Resolve the enabled child and its current value in the same live hit test.
            let switches = row.switches
            guard switches.element.waitForExistence(timeout: 5) else {
                XCTFail("Missing native Due Date switch")
                return
            }
            let target = switches.matching(NSPredicate(
                format: "enabled == true AND value == %@", enabled ? "0" : "1"
            )).element
            guard requireJourneyCondition(
                "The native Due Date switch should be enabled and hittable within five seconds",
                timeout: 5, condition: { target.isHittable }
            ) else { return }
            // Move the thumb once from its current position to the requested state.
            let thumb = target.coordinate(withNormalizedOffset: CGVector(dx: enabled ? 0.2 : 0.8, dy: 0.5))
            let destination = target.coordinate(withNormalizedOffset: CGVector(dx: enabled ? 0.8 : 0.2, dy: 0.5))
            thumb.press(forDuration: 0.05, thenDragTo: destination)
        }
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
    }

    @MainActor
    private func back() {
        let button = app.navigationBars.buttons.matching(NSPredicate(format: "NOT (label IN %@) AND NOT (identifier IN %@)", sidebarLabels, ["account_menu", "account_destination_done"])).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
    }

    @MainActor
    private func selectTab(_ name: String, index: Int) {
        PrimaryNavigation.select(name, index: index, in: app)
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
