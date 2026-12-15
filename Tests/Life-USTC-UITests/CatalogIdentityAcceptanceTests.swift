import XCTest
import UIKit

/// The supplemental jobs run this class separately from the regular UI suite.
final class CatalogIdentityAcceptanceTests: XCTestCase {
    private var fixture: ServerJourneyHTTPFixture!
    private var app: XCUIApplication!
    private var language = "en"
    private var chinese: Bool { language == "zh-Hans" }
    private var courseName: String { chinese ? CatalogIdentityAcceptanceFacts.courseCn : CatalogIdentityAcceptanceFacts.courseEn }
    private var teacherName: String { chinese ? CatalogIdentityAcceptanceFacts.teacherCn : CatalogIdentityAcceptanceFacts.teacherEn }
    private var courseCodeLabel: String { (chinese ? "课程代码: " : "Course code: ") + CatalogIdentityAcceptanceFacts.courseCode }
    private var sectionCodeLabel: String { (chinese ? "教学班代码: " : "Section code: ") + CatalogIdentityAcceptanceFacts.sectionCode }
    private var semesterLabel: String { chinese ? "学期: 2026 Fall" : "Semester: 2026 Fall" }

    override func setUpWithError() throws {
        continueAfterFailure = false
        fixture = ServerJourneyHTTPFixture(workspace: true, catalogHistory: true, catalogIdentityAcceptance: true)
        fixture.includeHistoricalSubscription()
        app = XCUIApplication()
        app.launchEnvironment["UI_TEST_SERVER_URL"] = try fixture.start().absoluteString
        app.launchEnvironment["UI_TEST_SKIP_ONBOARDING"] = "1"
    }

    override func tearDownWithError() throws {
        if (testRun?.failureCount ?? 0) > 0 { capture("Failure") }
        let requests = XCTAttachment(string: fixture.requests.map {
            "\($0.method) \($0.path) \($0.query) \(String(data: $0.body, encoding: .utf8) ?? "")"
        }.joined(separator: "\n"))
        requests.name = "catalog-identity-requests"
        requests.lifetime = .keepAlways
        add(requests)
        app.terminate()
        fixture.stop()
    }

    @MainActor
    func testEnglishIdentityAcrossNativeAdoptionPoints() throws {
        try identityJourney(language: "en", locale: "en_US")
    }

    @MainActor
    func testChineseIdentityAcrossNativeAdoptionPoints() throws {
        try identityJourney(language: "zh-Hans", locale: "zh_CN")
    }

    @MainActor
    private func identityJourney(language: String, locale: String) throws {
        self.language = language
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", locale, "UI_TEST_SKIP_ONBOARDING"]

        // Anonymous browsing still offers authentication for this exact current section.
        launch(signedIn: false)
        try openCatalog()
        try sectionRow("catalog_section_42", page: "CatalogSection", open: true)
        try detailIdentity(page: "AnonymousSection")
        let signIn = app.buttons["section_sign_in"]
        try reveal(signIn)
        XCTAssertTrue(signIn.isEnabled && signIn.isHittable)
        capture("AnonymousSignIn")
        XCTAssertFalse(fixture.requests.contains { $0.headers["authorization"] != nil })

        launch(signedIn: true)
        try openCatalog()
        try chooseCatalog(chinese ? "课程" : "Courses")
        let courseID = "catalog_course_1001"
        let course = app.buttons[courseID]
        try identity(course, fields: [CatalogIdentityAcceptanceFacts.courseCode, courseName])
        try captureIdentity(course, labels: [courseCodeLabel, courseName], page: "CourseCatalog", buttonID: courseID)
        try open(courseID)
        try detailHeader(
            title: chinese ? "课程详情" : "Course details", code: courseCodeLabel,
            labels: [courseCodeLabel, courseName], page: "CourseDetail"
        )
        try sectionRow("catalog_section_42", page: "CourseHistory", open: true)
        try detailIdentity(page: "SectionDetail")
        let role = app.buttons["section_kind"]
        try reveal(role)
        XCTAssertTrue(role.label.contains(chinese ? "修读" : "Enrolled"))
        capture("SectionRole")
        try back(to: app.buttons["catalog_section_42"])
        let catalog = app.navigationBars[chinese ? "课程目录" : "Catalog"]
        try back(to: catalog)
        let teachers = app.segmentedControls["catalog_kind"].buttons[chinese ? "教师" : "Teachers"]
        let teachersFrame = teachers.exists ? teachers.frame : .null
        // Back preserves the scroll position. Large text can leave the picker behind the navigation bar.
        if teachersFrame.isEmpty || !teachersFrame.midY.isFinite || teachersFrame.minY < catalog.frame.maxY {
            app.swipeDown()
        }
        try activate(teachers)
        try open("catalog_teacher_3")
        try sectionRow("catalog_section_42", page: "TeacherHistory")
        try open("catalog_section_44")
        let fallback = app.collectionViews.staticTexts.matching(NSPredicate(format: "label == %@", CatalogIdentityAcceptanceFacts.historicalCode)).firstMatch
        try reveal(fallback)
        XCTAssertEqual(fallback.label, CatalogIdentityAcceptanceFacts.historicalCode)
        XCTAssertEqual(app.collectionViews.staticTexts.matching(NSPredicate(format: "label == %@", CatalogIdentityAcceptanceFacts.historicalCode)).count, 1, "The fallback appears once inside section content, excluding its navigation title")
        XCTAssertTrue(app.otherElements["section_historical"].exists || app.staticTexts["section_historical"].exists)
        XCTAssertFalse(app.buttons["section_subscribe"].exists)
        XCTAssertFalse(app.buttons["section_sign_in"].exists)
        // The native identity cell contains only its fallback; independent schedule teachers remain valid.
        let identityCells = app.collectionViews.cells.containing(NSPredicate(format: "label == %@", CatalogIdentityAcceptanceFacts.historicalCode))
        XCTAssertEqual(identityCells.count, 1)
        XCTAssertEqual(identityCells.element.staticTexts.count, 1, "No course, teachers, or semester may be invented inside the identity")
        XCTAssertEqual(identityCells.element.staticTexts.element.label, CatalogIdentityAcceptanceFacts.historicalCode)
        try captureIdentity(identityCells.element, labels: [CatalogIdentityAcceptanceFacts.historicalCode], page: "MissingContextHistoricalSection")
        let scheduleTeacherID = "section_schedule_901_teacher_3"
        let scheduleTeacher = app.buttons[scheduleTeacherID]
        try reveal(scheduleTeacher)
        XCTAssertTrue(scheduleTeacher.isHittable)
        XCTAssertTrue(scheduleTeacher.label.contains(teacherName), "The independent schedule teacher is retained")
        try captureIdentity(scheduleTeacher, labels: [teacherName], page: "HistoricalScheduleTeacher", buttonID: scheduleTeacherID)

        launch(signedIn: true)
        try open("home_subscriptions")
        try sectionRow("subscription_42", page: "Subscriptions", open: true)
        try detailIdentity(page: "SubscribedSection")
        try back(to: app.buttons["subscription_42"])
        try open("subscriptions_import_codes")
        try open("subscription_import_semester")
        try open("2026 Fall")
        let input = app.textViews["subscription_import_input"]
        try reveal(input)
        input.tap()
        input.typeText(CatalogIdentityAcceptanceFacts.courseCode)
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", CatalogIdentityAcceptanceFacts.courseCode), object: input)
        XCTAssertEqual(XCTWaiter.wait(for: [typed], timeout: 10), .completed)
        try open("subscription_import_preview")
        let preview = app.switches["subscription_import_section_7"]
        try identity(preview, fields: [courseName, teacherName, CatalogIdentityAcceptanceFacts.sectionCode, "2026 Fall"])
        XCTAssertFalse(preview.isEnabled, "The same already-subscribed section is not appended again")
        XCTAssertEqual(preview.value as? String, "0")
        try captureIdentity(preview, labels: [courseName, teacherName, sectionCodeLabel, semesterLabel], page: "ImportPreview")
        let query = try XCTUnwrap(fixture.requests.last { $0.method == "POST" && $0.path == "/api/workspace/subscriptions/query" })
        XCTAssertEqual(query.jsonBody["codes"] as? [String], [CatalogIdentityAcceptanceFacts.courseCode])
        XCTAssertEqual(query.jsonBody["semesterId"] as? Int, 1)
        XCTAssertEqual(query.query["locale"], chinese ? "zh-cn" : "en-us")
        XCTAssertEqual(fixture.subscriptionKinds, [42: "regular", 43: "teaching_assistant", 44: "regular"])
        XCTAssertFalse(fixture.requests.contains { $0.method != "GET" && $0.path != "/api/workspace/subscriptions/query" })

        let firstPublicRequest = launch(signedIn: false)
        try openCatalog()
        let publicLink = app.buttons["catalog_public_schedule"].staticTexts.firstMatch
        try activate(publicLink)
        try sectionRow("public_schedule_1001_section", page: "PublicSchedule", teachers: teacherName + ", Ada Teacher", open: true)
        try detailIdentity(page: "PublicScheduleSection")
        let publicRequests = Array(fixture.requests.dropFirst(firstPublicRequest))
        XCTAssertTrue(publicRequests.contains { $0.path == "/api/catalog/schedules" && $0.query["locale"] == (chinese ? "zh-cn" : "en-us") })
        XCTAssertTrue(publicRequests.contains { $0.path == "/api/catalog/sections/42" })
        XCTAssertTrue(publicRequests.allSatisfy { $0.method == "GET" && $0.headers["authorization"] == nil })
    }

    @discardableResult
    @MainActor
    private func launch(signedIn: Bool) -> Int {
        app.terminate()
        let requestStart = fixture.requests.count
        if signedIn { app.launchEnvironment["UI_TEST_SERVER_ACCESS_TOKEN"] = ServerJourneyHTTPFixture.token }
        else { app.launchEnvironment.removeValue(forKey: "UI_TEST_SERVER_ACCESS_TOKEN") }
        app.launch()
        return requestStart
    }

    @MainActor
    private func openCatalog() throws {
        PrimaryNavigation.select("Campus", index: 2, in: app)
        try open("discover_catalog")
    }

    @MainActor
    private func chooseCatalog(_ title: String) throws {
        try activate(app.segmentedControls["catalog_kind"].buttons[title])
    }

    @MainActor
    private func sectionRow(_ id: String, page: String, teachers: String? = nil, open: Bool = false) throws {
        let teacherText = teachers ?? teacherName
        let row = app.buttons[id]
        try identity(row, fields: [courseName, teacherText, CatalogIdentityAcceptanceFacts.sectionCode, "2026 Fall"])
        let viewport = try captureIdentity(
            row, labels: [courseName, teacherText, sectionCodeLabel, semesterLabel], page: page, buttonID: id
        )
        guard open else { return }
        // At maximum text size the row's center can be above the navigation bar.
        // The final capture brings its exact semester label into the readable pane.
        try reveal(row)
        let semester = row.staticTexts.matching(NSPredicate(format: "label == %@", semesterLabel))
        guard requireJourneyCondition("Missing tappable semester in \(id)", timeout: 10, condition: {
            guard row.isEnabled && row.isHittable, semester.count == 1, semester.element.isHittable else { return false }
            let frame = semester.element.frame
            return !frame.isEmpty && viewport.contains(frame)
        }) else { return }
        semester.element.tap()
    }

    @MainActor
    private func detailIdentity(page: String) throws {
        try detailHeader(
            title: CatalogIdentityAcceptanceFacts.sectionCode, code: sectionCodeLabel,
            labels: [courseName, teacherName, sectionCodeLabel, semesterLabel], page: page
        )
    }

    @MainActor
    private func detailHeader(title: String, code: String, labels: [String], page: String) throws {
        // The source row and the destination both contain the course name during a push.
        let header = app.collectionViews.cells.containing(NSPredicate(format: "label == %@", code))
        let titleBar = app.navigationBars[title]
        guard requireJourneyCondition(
            "Missing unique header on \(page)", timeout: 10,
            condition: { titleBar.exists && header.count == 1 }
        ) else { return }
        try captureIdentity(header.element, labels: labels, page: page, checkTextHit: true)
    }

    @discardableResult
    @MainActor
    private func captureIdentity(
        _ container: XCUIElement, labels: [String], page: String, checkTextHit: Bool = false, buttonID: String? = nil
    ) throws -> CGRect {
        var lastViewport = CGRect.null
        for (index, label) in labels.enumerated() {
            lastViewport = try captureIdentityField(
                container, label: label, page: "\(page)-Field\(index + 1)", checkTextHit: checkTextHit, buttonID: buttonID
            )
        }
        return lastViewport
    }

    @MainActor
    private func captureSnapshots(
        _ container: XCUIElement, buttonID: String?
    ) throws -> (content: XCUIElementSnapshot, application: XCUIElementSnapshot) {
        guard let buttonID else { return try (container.snapshot(), app.snapshot()) }

        // Measure a row and the surrounding bars in the same frame. Resolving
        // the button remotely first can stall even when its text is already visible.
        let application = try app.snapshot()
        var pending = application.children
        var matches: [XCUIElementSnapshot] = []
        while let node = pending.popLast() {
            if node.elementType == .button && node.identifier == buttonID { matches.append(node) }
            pending.append(contentsOf: node.children)
        }
        guard matches.count == 1 else { throw failure("Expected one identity button: \(buttonID)") }
        return (matches[0], application)
    }

    @MainActor
    private func captureIdentityField(
        _ container: XCUIElement, label: String, page: String, checkTextHit: Bool, buttonID: String?
    ) throws -> CGRect {
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        var covered: CGFloat = 0
        var firstFrame: CGRect?
        var previousPan: IdentityPan?
        var part = 0
        for action in 0...8 {
            let (content, application) = try captureSnapshots(container, buttonID: buttonID)
            var pending = [content]
            var fields: [CGRect] = []
            while let node = pending.popLast() {
                if node.elementType == .staticText && node.label == label { fields.append(node.frame) }
                pending.append(contentsOf: node.children)
            }
            guard fields.count == 1 else { throw failure("Identity field must have one exact native StaticText: \(label)") }
            let target = fields[0]
            guard !target.isEmpty, [target.minX, target.minY, target.width, target.height].allSatisfy(\.isFinite) else { throw failure("Invalid identity field geometry") }
            guard !application.frame.isEmpty,
                  [application.frame.minX, application.frame.minY, application.frame.width, application.frame.height].allSatisfy(\.isFinite) else { throw failure("Invalid application geometry") }
            guard !content.frame.isEmpty,
                  [content.frame.minX, content.frame.minY, content.frame.width, content.frame.height].allSatisfy(\.isFinite) else { throw failure("Invalid native identity container geometry") }
            var left = max(content.frame.minX, application.frame.minX)
            var right = min(content.frame.maxX, application.frame.maxX)
            var chrome: [XCUIElementSnapshot] = []
            pending = application.children
            while let node = pending.popLast() {
                if [.navigationBar, .tabBar, .keyboard].contains(node.elementType), !node.frame.isEmpty {
                    let frame = node.frame
                    guard [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite) else { throw failure("Invalid native chrome geometry") }
                    if frame.intersects(application.frame) { chrome.append(node) }
                }
                pending.append(contentsOf: node.children)
            }
            for node in chrome where node.elementType == .tabBar && node.frame.height > node.frame.width {
                let frame = node.frame
                if frame.maxX > left && frame.minX < right {
                    if frame.midX < (left + right) / 2 { left = max(left, frame.maxX) }
                    else { right = min(right, frame.minX) }
                }
            }
            var top = application.frame.minY
            var bottom = application.frame.maxY
            for node in chrome {
                let frame = node.frame
                guard frame.maxX > left && frame.minX < right else { continue }
                if node.elementType == .tabBar && frame.height > frame.width { continue }
                if node.elementType == .navigationBar || (node.elementType == .tabBar && frame.midY < application.frame.midY) {
                    top = max(top, frame.maxY)
                } else { bottom = min(bottom, frame.minY) }
            }
            guard right > left, bottom > top + 32 else { throw failure("Native chrome or keyboard leaves no readable content pane") }
            let viewport = CGRect(x: left, y: top + 8, width: right - left, height: bottom - top - 16)
            guard ProcessInfo.processInfo.systemUptime <= deadline else {
                throw failure("Identity capture exceeded its 10-second budget measuring \(page)")
            }
            guard viewport.width > 0, viewport.height > 32,
                  target.minX >= viewport.minX, target.maxX <= viewport.maxX else { throw failure("Identity has no safe readable viewport") }
            if let firstFrame, !hasSameSize(firstFrame, target) {
                throw failure("Identity geometry changed during capture for \(label): \(firstFrame) -> \(target)")
            }
            if let previousPan, let issue = previousPan.issue(after: target, in: viewport) {
                throw failure("\(page): \(issue)")
            }
            let from = max(0, viewport.minY - target.minY)
            // Equality at the lower edge is complete. Subtraction can lose a few ULPs.
            let to = target.maxY <= viewport.maxY ? target.height : viewport.maxY - target.minY
            let fits = viewport.contains(target)
            // A near-fitting field may use overlapping originals instead of chasing a narrow alignment window.
            let readablePrefix = from == 0 && to >= min(target.height, viewport.height / 3)
            if fits || covered > 0 || readablePrefix {
                guard from <= covered, to > covered, part == 0 || covered - from >= 16 else {
                    throw failure("Readable identity segments must overlap and extend coverage")
                }
                if checkTextHit && part == 0 {
                    let field = container.staticTexts.matching(NSPredicate(format: "label == %@", label)).element
                    guard field.isHittable else { throw failure("Detail text is not hittable: \(label)") }
                }
                if firstFrame == nil { firstFrame = target }
                part += 1
                let geometry = XCTAttachment(string: "label=\(label)\nfield=\(target)\nviewport=\(viewport)\ncovered=\(from)...\(to)/\(target.height)")
                geometry.name = "\(page)-Part\(part)-geometry"
                geometry.lifetime = .keepAlways
                add(geometry)
                capture("\(page)-Part\(part)")
                covered = to
                guard ProcessInfo.processInfo.systemUptime <= deadline else {
                    throw failure("Identity capture exceeded its 10-second budget recording \(page)-Part\(part)")
                }
                if covered >= target.height { return viewport }
            }
            guard action < 8 else { break }
            guard let pan = IdentityPan(field: target, viewport: viewport, covered: covered) else {
                throw failure("No safe native pan for \(page) in \(viewport)")
            }
            previousPan = pan
            let endpoints = pan.offsets(in: application.frame)
            let start = app.coordinate(withNormalizedOffset: endpoints.start)
            let end = app.coordinate(withNormalizedOffset: endpoints.end)
            // Short drags can coast past a label. Longer ones must leave time for both captures.
            start.press(
                forDuration: 0.05, thenDragTo: end,
                withVelocity: abs(pan.shift) >= 180 ? 250 : 150, thenHoldForDuration: 0.2
            )
            guard ProcessInfo.processInfo.systemUptime <= deadline else {
                throw failure("Identity capture exceeded its 10-second budget scrolling to \(page)-Part\(part + 1)")
            }
        }
        throw failure("Identity was not fully captured within eight native drags")
    }

    // XCTest derives sizes by subtracting screen coordinates. A translation can cost
    // several ULPs of the smaller size, so bound rounding by the original edges.
    private func hasSameSize(_ first: CGRect, _ next: CGRect) -> Bool {
        let xError = first.minX.ulp + first.maxX.ulp + next.minX.ulp + next.maxX.ulp
        let yError = first.minY.ulp + first.maxY.ulp + next.minY.ulp + next.maxY.ulp
        guard abs(first.width - next.width) <= xError + first.width.ulp + next.width.ulp else { return false }
        if abs(first.height - next.height) <= yError + first.height.ulp + next.height.ulp { return true }

        // Some AX heights are single-precision values widened to CGFloat. Require an
        // exact conversion in both directions before accepting adjacent Float values.
        guard let a = Float(exactly: first.height), let b = Float(exactly: next.height) else { return false }
        return a.nextUp == b || b.nextUp == a
    }

    @MainActor
    private func identity(_ element: XCUIElement, fields: [String]) throws {
        try reveal(element)
        let label = element.label
        var remainder = label.startIndex..<label.endIndex
        for field in fields {
            guard let range = label.range(of: field, range: remainder) else {
                throw failure("Identity field absent or out of order: \(field) in \(label)")
            }
            remainder = range.upperBound..<label.endIndex
        }
    }

    @MainActor
    private func open(_ id: String) throws { try activate(app.buttons[id]) }

    @MainActor
    private func back(to destination: XCUIElement) throws {
        let buttons = app.navigationBars.buttons.matching(NSPredicate(
            format: "NOT (label IN %@) AND NOT (identifier IN %@)",
            ["Show Sidebar", "Toggle Sidebar", "Hide Sidebar", "Sidebar", "显示边栏", "隐藏边栏", "边栏"],
            ["account_menu", "account_destination_done"]
        ))
        try activate(buttons.firstMatch)
        guard destination.waitForExistence(timeout: 10) else { throw failure("Back did not reach its parent") }
    }

    @MainActor
    private func activate(_ element: XCUIElement) throws {
        try reveal(element)
        guard requireJourneyCondition(
            "Control not actionable", timeout: 10, condition: { element.isEnabled && element.isHittable }
        ) else { return }
        element.tap()
    }

    @MainActor
    private func reveal(_ element: XCUIElement) throws {
        guard app.revealJourneyButton(element) || element.waitForExistence(timeout: 10) else {
            throw failure("Missing native control")
        }
    }

    private func failure(_ message: String) -> NSError {
        XCTFail(message)
        return NSError(domain: "CatalogIdentityAcceptance", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private func capture(_ page: String) {
        let prefix = "catalog-identity-\(language)-\(page)"
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = prefix
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = prefix + "-AX"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
    }
}

/// Keep both ends in the content pane and leave an overlap after a partial capture.
private struct IdentityPan {
    let field: CGRect
    let viewport: CGRect
    let shift: CGFloat

    init?(field: CGRect, viewport: CGRect, covered: CGFloat) {
        self.field = field
        self.viewport = viewport
        let distance: CGFloat
        var limit = min(300, viewport.height - 64)
        if covered > 0 {
            // The last covered line can move all the way to the top of the pane.
            // Leave space for scroll momentum and a shared strip in the two originals.
            let lastCoveredLine = field.minY + covered
            limit = min(limit, lastCoveredLine - viewport.minY - 96)
            distance = covered - field.height
        } else if field.height <= viewport.height / 2 {
            // A short drag can spring back as the large navigation title expands.
            distance = viewport.midY - field.midY
        } else if field.minY < viewport.minY {
            distance = viewport.minY - field.minY
        } else {
            // Bring the bottom into view or align a tall label just inside the top edge.
            distance = viewport.maxY - field.minY - min(field.height, viewport.height - 48)
        }
        guard limit >= 48, distance != 0 else { return nil }
        // A 12pt drag left the native list stationary. Allow for the drag threshold
        // even when only a few points of the label extend below the visible pane.
        var travel = min(limit, max(48, abs(distance) + 20))
        let slack = viewport.height - field.height
        if covered == 0 && slack >= 80 {
            // Aim inside both edges of a fitting label on its first drag.
            // Center near fits and leave at most 48 points for the drag threshold.
            let clipped = max(field.maxY - viewport.maxY, viewport.minY - field.minY)
            let inset = min(48, slack / 2)
            travel = max(travel, min(viewport.height - 64, clipped + inset))
        }
        shift = distance < 0 ? -travel : travel
    }

    func offsets(in application: CGRect) -> (start: CGVector, end: CGVector) {
        let x = (viewport.midX - application.minX) / application.width
        let y = viewport.midY - application.minY
        return (
            CGVector(dx: x, dy: (y - shift / 2) / application.height),
            CGVector(dx: x, dy: (y + shift / 2) / application.height)
        )
    }

    func issue(after next: CGRect, in pane: CGRect) -> String? {
        // Search chrome can collapse while the list scrolls. Measure the missing
        // edge relative to the new content pane, not just its screen coordinate.
        let progress = shift < 0
            ? (field.maxY - viewport.maxY) - (next.maxY - pane.maxY)
            : (next.minY - pane.minY) - (field.minY - viewport.minY)
        guard progress <= 0 else { return nil }
        let reason = progress == 0 ? "stalled" : "reversed"
        return "Pan \(reason) by \(shift)pt. Field \(field) → \(next), viewport \(viewport) → \(pane)"
    }
}

/// Same existing wire entities and IDs; only display text and supported nullable context vary.
/// This opt-in response transform never changes the default fixture or authorization/mutation handling.
enum CatalogIdentityAcceptanceFacts {
    static let courseCode = "MATH101-INTERDISCIPLINARY-MATHEMATICAL-MODELLING"
    static let sectionCode = "MATH101-INTERDISCIPLINARY-MATHEMATICAL-MODELLING.01"
    static let historicalCode = "MATH101-INTERDISCIPLINARY-MATHEMATICAL-MODELLING.OLD"
    static let courseEn = "Calculus and Interdisciplinary Mathematical Modelling"
    static let courseCn = "高等微积分与跨学科数学建模的理论方法和综合实践"
    static let teacherEn = "Ada Teacher — Mathematical Modelling and Scientific Computing"
    static let teacherCn = "艾达老师——数学建模与科学计算综合教学"

    static func displayedCode(_ code: String) -> String {
        switch code {
        case "MATH101": courseCode
        case "MATH101.01": sectionCode
        case "MATH101.OLD": historicalCode
        default: code
        }
    }

    static func matches(sectionCode: String?, courseCode: String?, query: String) -> Bool {
        [sectionCode, courseCode].compactMap { $0 }.contains {
            displayedCode($0).uppercased() == query.uppercased()
        }
    }

    static func response(_ value: Any) -> Any {
        if let rows = value as? [Any] { return rows.map(response) }
        guard var object = value as? [String: Any] else { return value }
        for (key, value) in object { object[key] = response(value) }
        if object["code"] as? String == "MATH101", object["jwId"] as? Int == 1001 {
            object["code"] = displayedCode("MATH101")
            object["nameEn"] = courseEn
            object["nameCn"] = courseCn
        }
        if object["jwId"] as? Int == 42, object["code"] as? String == "MATH101.01" {
            object["code"] = displayedCode("MATH101.01")
        }
        if object["id"] as? Int == 3, object["nameEn"] as? String == "Ada Teacher" {
            object["nameEn"] = teacherEn
            object["nameCn"] = teacherCn
        }
        if object["jwId"] as? Int == 44, object["code"] as? String == "MATH101.OLD" {
            object["code"] = displayedCode("MATH101.OLD")
            object["course"] = NSNull()
            object["teachers"] = [] as [Any]
            object["semester"] = NSNull()
        }
        return object
    }
}
