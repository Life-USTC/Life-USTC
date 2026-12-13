import Observation
import XCTest
@testable import Life_USTC

final class WorkspaceExamsModelTests: XCTestCase {
    private var client: ServerClient!

    override func setUp() {
        MockURLProtocol.reset()
        let tokens = MockTokenStore()
        tokens.accessToken = "exam-owner"
        client = ServerClient(configuration: .init(
            baseURL: URL(string: "https://exams.example")!,
            session: MockURLProtocol.mockSession(), tokenStore: tokens
        ))
    }

    override func tearDown() {
        MockURLProtocol.reset()
        client = nil
    }

    @MainActor
    func testSemesterFilterKeepsUnknownDatesAndHistoryWithStableDetailIDs() async {
        let model = ServerWorkspaceExamsModel(client: client)
        MockURLProtocol.stubJSON(page([
            exam(1, semesterID: 7, startDate: "2034-09-01", examDate: "2035-01-10"),
            exam(2, semesterID: 8, startDate: "2035-09-01"),
            exam(3, semesterID: 8, startDate: "2035-09-01", examDate: "2036-01-10")
        ]))
        await model.load()
        XCTAssertEqual(model.exams.map(\.id), [1, 2, 3])
        XCTAssertEqual(model.semesters.map(\.id), [8, 7])

        model.semesterID = 8
        XCTAssertEqual(model.exams.map(\.id), [2, 3])
        XCTAssertNil(model.exams.first?.examDate)
        XCTAssertEqual(model.exam(id: 1)?.section.semesterId, 7)
        XCTAssertEqual(model.exam(id: 1)?.section.jwId, 42)
        XCTAssertNil(model.exam(id: 1001), "Exam JWIDs must not resolve as internal detail IDs")
        model.semesterID = 7
        XCTAssertEqual(model.exams.map(\.id), [1])
        model.semesterID = nil
        XCTAssertEqual(model.exams.map(\.id), [1, 2, 3])
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 1)
    }

    @MainActor
    func testFailedRefreshPreservesSelectedSemesterAndCanonicalSnapshot() async {
        let model = ServerWorkspaceExamsModel(client: client)
        MockURLProtocol.stubJSON(page([exam(1, semesterID: 7, startDate: "2034-09-01")]))
        await model.load()
        model.semesterID = 7
        MockURLProtocol.stubJSON(["error": "Unavailable"], statusCode: 503)
        await model.load()
        XCTAssertEqual(model.semesterID, 7)
        XCTAssertEqual(model.exams.map(\.id), [1])
        XCTAssertEqual(model.semesters.map(\.id), [7])
        XCTAssertNotNil(model.exam(id: 1))
        XCTAssertNotNil(model.error)
        XCTAssertFalse(model.isLoading)

        MockURLProtocol.stubJSON(page([exam(2, semesterID: 7, startDate: "2034-09-01")]))
        await model.load()
        XCTAssertEqual(model.exams.map(\.id), [2])
        XCTAssertNil(model.exam(id: 1))
        XCTAssertNil(model.error)
    }

    @MainActor
    func testDetailLoadsDirectLinksAndOnlyReusesTheCurrentAccountsSnapshot() async {
        let model = ServerWorkspaceExamsModel(client: client)
        MockURLProtocol.stubJSON(page([exam(1, semesterID: 7, startDate: "2034-09-01")]))
        await model.loadIfNeeded()
        XCTAssertEqual(model.exam(id: 1)?.section.semesterId, 7)
        await model.loadIfNeeded()
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 1)

        client.clearTokens()
        await model.loadIfNeeded()
        XCTAssertNil(model.exam(id: 1))
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 1)

        client.accessToken = "another-exam-owner"
        MockURLProtocol.stubJSON(page([exam(1, semesterID: 8, startDate: "2035-09-01")]))
        await model.loadIfNeeded()
        XCTAssertEqual(model.exam(id: 1)?.section.semesterId, 8)
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 2)
    }

    @MainActor
    func testAccountChangeSharesOneReadEvenWhenTheNewSemesterIsEmpty() async {
        let model = ServerWorkspaceExamsModel(client: client)
        MockURLProtocol.stubJSON(page([exam(1, semesterID: 7, startDate: "2034-09-01")]))
        await model.load()
        model.semesterID = 7

        client.clearTokens()
        client.accessToken = "new-owner"
        MockURLProtocol.stubJSON(page([]))
        async let list: Void = model.loadIfNeeded()
        async let detail: Void = model.loadIfNeeded()
        _ = await (list, detail)
        await model.loadIfNeeded()
        XCTAssertNil(model.semesterID)
        XCTAssertTrue(model.exams.isEmpty)
        XCTAssertNil(model.exam(id: 1))
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 2)

        MockURLProtocol.stubJSON(page([exam(2, semesterID: 8, startDate: "2035-09-01")]))
        await model.load()
        XCTAssertEqual(model.exams.map(\.id), [2])
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 3)
    }

    @MainActor
    func testPriorityPreservesOrderWithinEachExamGroup() async {
        let model = ServerWorkspaceExamsModel(client: client)
        MockURLProtocol.stubJSON(page([
            exam(1, semesterID: 7, startDate: "2034-09-01", courseName: "数学 A"),
            exam(2, semesterID: 7, startDate: "2034-09-01", courseName: "数学 B"),
            exam(3, semesterID: 7, startDate: "2034-09-01", courseName: "物理"),
            exam(4, semesterID: 7, startDate: "2034-09-01", examDate: "2035-01-10", courseName: "数学 B"),
            exam(5, semesterID: 7, startDate: "2034-09-01", examDate: "2035-01-12", courseName: "物理")
        ]))
        await model.load()
        let groups = model.groups(at: .distantPast, showLast: [" B ", " ", "数学"])
        XCTAssertEqual(groups.undated.map(\.id), [3, 1, 2])
        XCTAssertEqual(groups.upcoming.map(\.id), [5, 4])
        XCTAssertEqual(model.exams.map(\.id), [1, 2, 3, 4, 5])
    }

    @MainActor
    func testSubscriptionChangeRefreshesSharedListAndDetailOnce() async {
        let notifications = NotificationCenter()
        let model = ServerWorkspaceExamsModel(client: client, notifications: notifications)
        MockURLProtocol.stubJSON(page([exam(1, semesterID: 7, startDate: "2034-09-01")]))
        await model.load()
        await model.loadIfNeeded()

        let refreshed = expectation(description: "Exam snapshot replaced")
        withObservationTracking {
            _ = model.exams
        } onChange: {
            refreshed.fulfill()
        }
        MockURLProtocol.stubJSON(page([exam(2, semesterID: 8, startDate: "2035-09-01")]))
        notifications.post(name: .serverSubscriptionsDidChange, object: nil)
        await fulfillment(of: [refreshed], timeout: 2)
        XCTAssertEqual(model.exams.map(\.id), [2])
        XCTAssertNil(model.exam(id: 1))
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 2)
    }

    @MainActor
    func testMissingLabelsRetainASelectedSemesterOnlyWithinTheSameAccount() async throws {
        let model = ServerWorkspaceExamsModel(client: client)
        MockURLProtocol.stubJSON(page([exam(1, semesterID: 7, startDate: "2034-09-01")]))
        await model.load()
        model.semesterID = 7

        var current = exam(2, semesterID: 7, startDate: "2034-09-01")
        var section = try XCTUnwrap(current["section"] as? [String: Any])
        section["semester"] = NSNull()
        current["section"] = section
        MockURLProtocol.stubJSON(page([current, exam(3, semesterID: 8, startDate: "2035-09-01")]))
        await model.load()
        XCTAssertEqual(model.semesterID, 7)
        XCTAssertEqual(model.semesters.map(\.nameCn), ["Semester 8", "Semester 7"])
        XCTAssertEqual(model.exams.map(\.id), [2])

        client.clearTokens()
        client.accessToken = "another-exam-owner"
        await model.load()
        XCTAssertNil(model.semesterID)
        XCTAssertEqual(model.semesters.map(\.id), [8])
        XCTAssertEqual(model.exams.map(\.id), [2, 3])
    }

    @MainActor
    func testRefreshClearsADeletedSemesterSelection() async {
        let model = ServerWorkspaceExamsModel(client: client)
        MockURLProtocol.stubJSON(page([exam(1, semesterID: 7, startDate: "2034-09-01")]))
        await model.load()
        model.semesterID = 7
        MockURLProtocol.stubJSON(page([exam(2, semesterID: 8, startDate: "2035-03-01")]))
        await model.load()
        XCTAssertNil(model.semesterID)
        XCTAssertEqual(model.exams.map(\.id), [2])
    }

    func testExamRoomSummaryIgnoresMissingAndBlankLabels() {
        let rooms = ["  A101", nil, "", "  ", "B201\n"].enumerated().map {
            ServerExamRoom(id: $0.offset, room: $0.element, count: nil)
        }
        XCTAssertEqual(rooms.roomSummary, "A101, B201")
    }

    @MainActor
    func testLogoutImmediatelyHidesExamDetailsAndSemesterHistory() async {
        let model = ServerWorkspaceExamsModel(client: client)
        MockURLProtocol.stubJSON(page([exam(1, semesterID: 7, startDate: "2034-09-01")]))
        await model.load()
        XCTAssertEqual(model.exams.map(\.id), [1])
        model.semesterID = 7
        client.clearTokens()
        XCTAssertTrue(model.exams.isEmpty)
        XCTAssertTrue(model.semesters.isEmpty)
        XCTAssertNil(model.exam(id: 1))
        let before = MockURLProtocol.capturedRequests.count
        await model.load()
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, before)
        XCTAssertNil(model.semesterID)
        XCTAssertNil(model.error)
        XCTAssertFalse(model.isLoading)
    }

    @MainActor
    func testLogoutDuringReadClearsPreviousSnapshotWithoutPublishingError() async throws {
        let model = ServerWorkspaceExamsModel(client: client)
        MockURLProtocol.stubJSON(page([exam(1, semesterID: 7, startDate: "2034-09-01")]))
        await model.load()
        XCTAssertEqual(model.exams.map(\.id), [1])
        model.semesterID = 7
        let client = client!
        let data = try JSONSerialization.data(withJSONObject: page([
            exam(2, semesterID: 8, startDate: "2035-09-01")
        ]))
        MockURLProtocol.requestHandler = { request in
            client.clearTokens()
            return (HTTPURLResponse(url: request.url!, statusCode: 200,
                                    httpVersion: nil, headerFields: nil)!, data)
        }
        await model.load()
        XCTAssertTrue(model.exams.isEmpty)
        XCTAssertTrue(model.semesters.isEmpty)
        XCTAssertNil(model.semesterID)
        XCTAssertNil(model.exam(id: 1))
        XCTAssertNil(model.exam(id: 2))
        XCTAssertNil(model.error)
        XCTAssertFalse(model.isLoading)
    }

    func testUnknownEndTimeKeepsTodaysExamUpcomingUntilNextShanghaiDay() throws {
        let unknown = try decode(exam(1, semesterID: 8, startDate: "2035-09-01"))
        let dayOnly = try decode(exam(2, semesterID: 8, startDate: "2035-09-01", examDate: "2035-09-15"))
        let timed = try decode(exam(3, semesterID: 8, startDate: "2035-09-01", examDate: "2035-09-15", endTime: 1100))
        let beforeEnd = try XCTUnwrap(ISO8601DateFormatter().date(from: "2035-09-15T10:59:59+08:00"))
        let atEnd = beforeEnd.addingTimeInterval(1)
        let lateToday = try XCTUnwrap(ISO8601DateFormatter().date(from: "2035-09-15T23:59:59+08:00"))
        XCTAssertFalse(unknown.isPast(at: lateToday))
        XCTAssertFalse(dayOnly.isPast(at: lateToday))
        XCTAssertFalse(dayOnly.isPast(at: lateToday.addingTimeInterval(0.998)))
        XCTAssertTrue(dayOnly.isPast(at: lateToday.addingTimeInterval(0.999)))
        XCTAssertFalse(timed.isPast(at: beforeEnd))
        XCTAssertTrue(timed.isPast(at: atEnd))
    }

    @MainActor
    func testOvernightAndIncompleteExamsMoveGroupsAtTheirExactShanghaiBoundaries() async throws {
        let model = ServerWorkspaceExamsModel(client: client)
        MockURLProtocol.stubJSON(page([
            exam(801, semesterID: 7, startDate: "2026-09-01", examDate: "2027-01-08", startTime: 1400, endTime: 1600),
            exam(802, semesterID: 7, startDate: "2026-09-01", examDate: "2027-01-08", startTime: 2300, endTime: 100),
            exam(803, semesterID: 7, startDate: "2026-09-01", examDate: "2027-01-08", startTime: 1400),
            exam(804, semesterID: 7, startDate: "2026-09-01", startTime: 1400, endTime: 1600)
        ]))
        await model.load()
        let midnight = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-01-09T00:00:00+08:00"))
        let ordinaryEnd = midnight.addingTimeInterval(-8 * 3600)
        XCTAssertEqual(model.groups(at: ordinaryEnd.addingTimeInterval(-1)).upcoming.map(\.id), [801, 802, 803])
        XCTAssertEqual(model.groups(at: ordinaryEnd).past.map(\.id), [801])
        XCTAssertEqual(model.groups(at: midnight.addingTimeInterval(-0.001)).upcoming.map(\.id), [802])
        XCTAssertEqual(model.groups(at: midnight.addingTimeInterval(1800)).upcoming.map(\.id), [802])
        let ended = model.groups(at: midnight.addingTimeInterval(3600))
        XCTAssertEqual(ended.past.map(\.id), [801, 802, 803])
        XCTAssertEqual(ended.undated.map(\.id), [804])
        XCTAssertTrue(ended.upcoming.isEmpty)
    }

    private func exam(_ id: Int, semesterID: Int, startDate: String,
                      examDate: String? = nil, startTime: Int? = nil, endTime: Int? = nil,
                      courseName: String = "数学") -> [String: Any] {
        ["id": id, "jwId": id + 1000, "sectionId": 7,
         "examDate": examDate.map { "\($0)T00:00:00+08:00" } as Any? ?? NSNull(),
         "startTime": startTime as Any? ?? NSNull(),
         "endTime": endTime as Any? ?? NSNull(),
         "examRooms": [],
         "section": ["id": 7, "jwId": 42, "code": "MATH101.01", "courseId": 3,
                     "semesterId": semesterID,
                     "course": ["id": 3, "jwId": 99, "code": "MATH101", "nameCn": courseName],
                     "semester": ["id": semesterID, "code": "semester-\(semesterID)",
                                  "nameCn": "Semester \(semesterID)", "startDate": "\(startDate)T00:00:00+08:00"]]]
    }

    private func page(_ exams: [[String: Any]]) -> [String: Any] {
        ["data": exams, "pagination": ["page": 1, "pageSize": 100,
                                      "total": exams.count, "totalPages": 1]]
    }

    private func decode(_ json: [String: Any]) throws -> ServerWorkspaceExam {
        try client.decoder.decode(ServerWorkspaceExam.self, from: JSONSerialization.data(withJSONObject: json))
    }
}
