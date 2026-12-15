import Foundation
import SwiftData
import XCTest
@testable import Life_USTC

final class USTCHomeworkImportTests: XCTestCase {
    @MainActor
    func testSharedCalendarImportReplacesOldHomeworkAndPersistsOriginalThreeFields() async throws {
        MockURLProtocol.reset()
        defer { MockURLProtocol.reset() }
        let (container, context) = try makeStore()
        context.insert(Homework(title: "Old homework", courseName: "Old course", dueDate: .distantPast))
        try context.save()
        MockURLProtocol.stubData(Data(#"[{"id":"ignored","title":" 作业 1 ","endDate":"2026-03-15T23:59:59.123Z","calendarNameLocalizable":{"rawValue":" 线性代数 "},"calendarName":"not selected","end":"not selected","eventType":"graded"}]"#.utf8))

        let events = try await USTCBlackboardService(session: MockURLProtocol.mockSession()).fetchCalendarEvents()
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Homework>()), 1)
        try USTCSchool.replaceHomework(with: events, in: context)

        let reader = ModelContext(container)
        let saved = try reader.fetch(FetchDescriptor<Homework>())
        XCTAssertEqual(saved.count, 1)
        let homework = try XCTUnwrap(saved.first)
        XCTAssertEqual(homework.title, " 作业 1 ")
        XCTAssertEqual(homework.courseName, " 线性代数 ")
        XCTAssertEqual(homework.dueDate.timeIntervalSince1970, 1773619199.123, accuracy: 0.0001)
        XCTAssertFalse(context.hasChanges)
    }

    @MainActor
    func testSharedCalendarImportSkipsInvalidDatesAndKeepsLastDueDatePerTitleAndCourse() async throws {
        MockURLProtocol.reset()
        defer { MockURLProtocol.reset() }
        let (container, context) = try makeStore()
        MockURLProtocol.stubData(Data(#"[{"title":"Repeated","endDate":"2026-03-01T00:00:00.000Z","calendarNameLocalizable":{"rawValue":"Math"}},{"title":"Invalid date","endDate":"not a date","calendarNameLocalizable":{"rawValue":"Math"}},{"title":"Repeated","endDate":"2026-03-02T00:00:00.500Z","calendarNameLocalizable":{"rawValue":"Math"}},{"title":"Repeated","endDate":"2026-03-03T00:00:00.000Z","calendarNameLocalizable":{"rawValue":"Physics"}},{"title":"Repeated","endDate":"invalid last date","calendarNameLocalizable":{"rawValue":"Math"}},{"title":"CLI fallback","end":"2026-03-04T00:00:00Z","calendarName":"Math"}]"#.utf8))

        let events = try await USTCBlackboardService(session: MockURLProtocol.mockSession()).fetchCalendarEvents()
        XCTAssertEqual(events.count, 6)
        try USTCSchool.replaceHomework(with: events, in: context)

        let reader = ModelContext(container)
        let saved = try reader.fetch(FetchDescriptor<Homework>())
        XCTAssertEqual(saved.count, 2)
        let math = try XCTUnwrap(saved.first { $0.courseName == "Math" })
        XCTAssertEqual(math.title, "Repeated")
        XCTAssertEqual(math.dueDate.timeIntervalSince1970, 1772409600.5, accuracy: 0.0001)
        let physics = try XCTUnwrap(saved.first { $0.courseName == "Physics" })
        XCTAssertEqual(physics.title, "Repeated")
        XCTAssertEqual(physics.dueDate.timeIntervalSince1970, 1772496000, accuracy: 0.0001)
        XCTAssertFalse(context.hasChanges)
    }

    @MainActor
    func testReplacementUpdatesAddsAndRemovesTogetherAndSkipsUnchangedWrites() throws {
        let (container, context) = try makeStore()
        let retained = Homework(title: "Quiz", courseName: "Math", dueDate: .distantPast)
        context.insert(retained)
        context.insert(Homework(title: "Old", courseName: "Math", dueDate: .distantPast))
        try context.save()
        let previousID = retained.persistentModelID
        var writes = 0
        for _ in 0..<2 {
            try USTCSchool.replaceHomework(with: [
                .init(title: "Quiz", courseName: "Math", endDate: "2026-03-02T00:00:00.500Z"),
                .init(title: "Report", courseName: "Physics", endDate: "2026-03-03T00:00:00.000Z"),
            ], in: context, save: { writer in
                writes += 1
                try writer.save()
            })
        }
        XCTAssertEqual(writes, 1)
        let reader = ModelContext(container)
        let rows = try reader.fetch(FetchDescriptor<Homework>(sortBy: [SortDescriptor(\Homework.title)]))
        XCTAssertEqual(rows.map(\.title), ["Quiz", "Report"])
        XCTAssertEqual(rows.first?.persistentModelID, previousID)
        XCTAssertEqual(rows.map { $0.dueDate.timeIntervalSince1970 }, [1772409600.5, 1772496000])

        try USTCSchool.replaceHomework(with: [], in: context)
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Homework>()), 0)
    }

    @MainActor
    func testRejectedSaveKeepsThePriorAssignmentsAndPendingEdits() throws {
        enum Rejected: Error { case save }
        let (container, context) = try makeStore()
        let stored = Homework(title: "Due", courseName: "Math", dueDate: .distantPast)
        context.insert(stored)
        try context.save()
        let pending = Homework(title: "Pending", courseName: "Physics", dueDate: .distantFuture)
        context.insert(pending)

        XCTAssertThrowsError(try USTCSchool.replaceHomework(with: [
            .init(title: "New", courseName: "New course", endDate: "2026-03-02T00:00:00.500Z")
        ], in: context, save: { writer in
            XCTAssertFalse(writer === context)
            XCTAssertTrue(writer.hasChanges)
            throw Rejected.save
        })) { XCTAssertTrue($0 is Rejected) }

        let reader = ModelContext(container)
        let rows = try reader.fetch(FetchDescriptor<Homework>())
        XCTAssertEqual(rows.map(\.persistentModelID), [stored.persistentModelID])
        XCTAssertTrue(context.hasChanges)
        XCTAssertTrue(pending.modelContext === context)
    }

    @MainActor
    func testRefreshUsesOnlyThePrivateSelectedCalendarAndKeepsStoredItemsOnReadFailure() async throws {
        MockURLProtocol.reset()
        defer { MockURLProtocol.reset() }
        let (container, context) = try makeStore()
        let service = USTCBlackboardService(session: MockURLProtocol.mockSession())
        let refresh = BlackboardHomeworkRefresh()
        MockURLProtocol.stubData(Data(#"[{"title":"Lab","endDate":"2026-03-02T00:00:00.000Z"}]"#.utf8))
        try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: service.fetchCalendarEvents)
        MockURLProtocol.requestHandler = { _ in throw URLError(.networkConnectionLost) }
        do {
            try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: service.fetchCalendarEvents)
            XCTFail("A failed retrieval must not be treated as an empty calendar")
        } catch {
            XCTAssertFalse(error is CancellationError)
        }
        let requests = MockURLProtocol.capturedRequests
        XCTAssertEqual(requests.count, 2)
        for request in requests {
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.host, "www.bb.ustc.edu.cn")
            XCTAssertEqual(request.url?.path, "/webapps/calendar/calendarData/selectedCalendarEvents")
            XCTAssertNil(request.httpBody)
        }
        let reader = ModelContext(container)
        XCTAssertEqual(try reader.fetch(FetchDescriptor<Homework>()).map(\.title), ["Lab"])
    }

    @MainActor
    func testHTTPFailureWithEmptyCalendarBodyCannotEraseStoredAssignments() async throws {
        MockURLProtocol.reset()
        defer { MockURLProtocol.reset() }
        let (container, context) = try makeStore()
        context.insert(Homework(title: "Stored", courseName: "Math", dueDate: .distantFuture))
        try context.save()
        let refresh = BlackboardHomeworkRefresh()
        let service = USTCBlackboardService(session: MockURLProtocol.mockSession())
        MockURLProtocol.stubData(Data("[]".utf8), statusCode: 503)

        do {
            try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: service.fetchCalendarEvents)
            XCTFail("A failed HTTP request must not be interpreted as a valid empty calendar")
        } catch {
            XCTAssertFalse(error is CancellationError)
        }

        let reader = ModelContext(container)
        XCTAssertEqual(try reader.fetch(FetchDescriptor<Homework>()).map(\.title), ["Stored"])
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 1)
    }

    @MainActor
    func testRejectsAnErrorObjectButAnEmptyArrayClearsTheCache() async throws {
        MockURLProtocol.reset()
        defer { MockURLProtocol.reset() }
        let (container, context) = try makeStore()
        context.insert(Homework(title: "Stored", courseName: "Math", dueDate: .distantFuture))
        try context.save()
        let refresh = BlackboardHomeworkRefresh()
        let service = USTCBlackboardService(session: MockURLProtocol.mockSession())

        MockURLProtocol.stubData(Data(#"{"error":"unavailable"}"#.utf8))
        do {
            try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: service.fetchCalendarEvents)
            XCTFail("A response object must not erase the previous calendar")
        } catch {
            XCTAssertFalse(error is CancellationError)
        }
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Homework>()), 1)

        MockURLProtocol.stubData(Data(" [ ]\n".utf8))
        try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: service.fetchCalendarEvents)
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Homework>()), 0)
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 2)
    }

    @MainActor
    func testInvalidCalendarRowsPreserveTheLastAssignmentUntilRetrySucceeds() async throws {
        MockURLProtocol.reset()
        defer { MockURLProtocol.reset() }
        let (container, context) = try makeStore()
        let previous = Date(timeIntervalSince1970: 1_700_000_000)
        let stored = Homework(title: "Stored", courseName: "Math", dueDate: previous)
        context.insert(stored)
        try context.save()
        let identifier = stored.persistentModelID
        let refresh = BlackboardHomeworkRefresh()
        let service = USTCBlackboardService(session: MockURLProtocol.mockSession())

        func load(_ body: String) async throws {
            MockURLProtocol.stubData(Data(body.utf8))
            try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: service.fetchCalendarEvents)
        }
        func checkStored(due date: Date) throws {
            let reader = ModelContext(container)
            let rows = try reader.fetch(FetchDescriptor<Homework>())
            XCTAssertEqual(rows.map(\.persistentModelID), [identifier])
            XCTAssertEqual(rows.map(\.title), ["Stored"])
            XCTAssertEqual(rows.map(\.courseName), ["Math"])
            XCTAssertEqual(rows.map(\.dueDate), [date])
        }

        for body in [
            #"[{"error":"unavailable"}]"#,
            #"[{"title":"Stored","endDate":"invalid","calendarNameLocalizable":{"rawValue":"Math"}}]"#,
        ] {
            do {
                try await load(body)
                XCTFail("A nonempty calendar without a readable deadline must report a refresh error")
            } catch {
                XCTAssertFalse(error is CancellationError)
            }
            try checkStored(due: previous)
        }

        try await load(#"[{"title":"Stored","endDate":"2026-03-02T00:00:00.000Z","calendarNameLocalizable":{"rawValue":"Math"}}]"#)
        try checkStored(due: Date(timeIntervalSince1970: 1_772_409_600))
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 3)
    }

    @MainActor
    func testAccountChangeDuringSignInOrFetchCannotClearExistingAssignments() async throws {
        let (container, context) = try makeStore()
        context.insert(Homework(title: "Stored", courseName: "Math", dueDate: .distantFuture))
        try context.save()
        let refresh = BlackboardHomeworkRefresh()
        do {
            try await refresh.run(in: context, isCurrent: { true }, authenticate: {
                refresh.invalidate()
                return true
            }, fetch: {
                XCTFail("University selection changed before the read")
                return []
            })
            XCTFail("An obsolete sign-in cannot refresh assignments")
        } catch is CancellationError {}

        var current = true
        do {
            try await refresh.run(in: context, isCurrent: { current }, authenticate: { true }, fetch: {
                current = false
                return []
            })
            XCTFail("A response for a different session or demo store must be discarded")
        } catch is CancellationError {}
        let reader = ModelContext(container)
        XCTAssertEqual(try reader.fetch(FetchDescriptor<Homework>()).map(\.title), ["Stored"])
    }

    @MainActor
    func testNewerRefreshWinsAndCanceledReadsCannotClearIt() async throws {
        let (container, context) = try makeStore()
        let refresh = BlackboardHomeworkRefresh()
        do {
            try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: {
                try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: {
                    [.init(title: "New", courseName: "Math", endDate: "2026-03-02T00:00:00.000Z")]
                })
                return []
            })
            XCTFail("An older response cannot overwrite a completed refresh")
        } catch is CancellationError {}

        let canceled = Task {
            try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: {
                withUnsafeCurrentTask { $0?.cancel() }
                return []
            })
        }
        do {
            try await canceled.value
            XCTFail("Cancellation should discard the response")
        } catch is CancellationError {}
        let reader = ModelContext(container)
        XCTAssertEqual(try reader.fetch(FetchDescriptor<Homework>()).map(\.title), ["New"])
    }

    @MainActor
    func testAnotherSignInHidesCachedRowsAcrossFailuresAndRelaunchUntilCommit() async throws {
        let suite = "Blackboard-\(UUID())"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let (container, context) = try makeStore()
        let cached = [Homework(title: "Prior", courseName: "Math", dueDate: .distantFuture)]
        context.insert(cached[0])
        try context.save()

        let original = BlackboardHomeworkRefresh(preferences: preferences)
        XCTAssertEqual(original.visibleAssignments(in: container, cached: cached).map(\.title), ["Prior"])
        original.invalidate()
        XCTAssertTrue(original.visibleAssignments(in: container, cached: cached).isEmpty)
        let refresh = BlackboardHomeworkRefresh(preferences: preferences)
        do {
            try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: {
                throw URLError(.notConnectedToInternet)
            })
            XCTFail("A failed read cannot authorize cached rows")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .notConnectedToInternet)
        }
        do {
            try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: { [] }, save: { _ in
                throw CocoaError(.fileWriteNoPermission)
            })
            XCTFail("A failed commit cannot authorize cached rows")
        } catch let error as CocoaError {
            XCTAssertEqual(error.code, .fileWriteNoPermission)
        }
        XCTAssertTrue(BlackboardHomeworkRefresh(preferences: preferences).awaitingRefresh)
        XCTAssertTrue(refresh.visibleAssignments(in: container, cached: cached).isEmpty)
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<Homework>()).map(\.title), ["Prior"])

        try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: {
            [.init(title: "Later", courseName: "History", endDate: "2026-03-03T00:00:00.000Z"),
             .init(title: "First", courseName: "Physics", endDate: "2026-03-02T00:00:00.000Z")]
        })
        XCTAssertEqual(refresh.visibleAssignments(in: container, cached: cached).map(\.title), ["First", "Later"])
        XCTAssertFalse(BlackboardHomeworkRefresh(preferences: preferences).awaitingRefresh)
        let reader = ModelContext(container)
        let loaded = try reader.fetch(FetchDescriptor<Homework>(sortBy: [SortDescriptor(\.dueDate)]))
        XCTAssertEqual(loaded.map(\.title), ["First", "Later"])
        refresh.invalidate()
        try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: { [] })
        XCTAssertFalse(refresh.awaitingRefresh)
        XCTAssertTrue(refresh.visibleAssignments(in: container, cached: loaded).isEmpty)
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<Homework>()), 0)
    }

    @MainActor
    func testSameSignInOfflineKeepsCommittedHomeworkWithoutLeakingAcrossContainers() async throws {
        let (container, context) = try makeStore()
        let (other, _) = try makeStore()
        let refresh = BlackboardHomeworkRefresh()
        try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: {
            [.init(title: "Mine", courseName: "Math", endDate: "2026-03-02T00:00:00.000Z")]
        })
        do {
            try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: {
                throw URLError(.timedOut)
            })
            XCTFail("Missing read error")
        } catch let error as URLError { XCTAssertEqual(error.code, .timedOut) }
        let cached = refresh.visibleAssignments(in: container, cached: [])
        XCTAssertEqual(cached.map(\.title), ["Mine"])
        XCTAssertEqual(BlackboardHomeworkRefresh().visibleAssignments(in: container, cached: cached).map(\.title), ["Mine"])
        XCTAssertTrue(refresh.visibleAssignments(in: other, cached: cached).isEmpty)
    }

    @MainActor
    func testBrowserKeepsItsOwnSignInButInvalidatesAnOlderReadAndLateError() async throws {
        let (container, context) = try makeStore()
        let refresh = BlackboardHomeworkRefresh()
        for fail in [false, true] {
            do {
                try await refresh.run(in: context, isCurrent: { true }, authenticate: { true }, fetch: {
                    refresh.invalidate(preservingCASWait: true)
                    XCTAssertTrue(refresh.visibleAssignments(in: container, cached: []).isEmpty)
                    try await refresh.run(in: context, isCurrent: { true }, authenticate: {
                        refresh.invalidate(preservingCASWait: true)
                        return true
                    }, fetch: {
                        [.init(title: "Current", courseName: "Math", endDate: "2026-03-02T00:00:00.000Z")]
                    })
                    if fail { throw URLError(.timedOut) }
                    return []
                })
                XCTFail("A response for the previous user cannot replace or hide this user's list")
            } catch is CancellationError {}
            XCTAssertFalse(refresh.awaitingRefresh)
            XCTAssertEqual(refresh.visibleAssignments(in: container, cached: []).map(\.title), ["Current"])
        }
    }

    @MainActor
    private func makeStore() throws -> (ModelContainer, ModelContext) {
        let schema = Schema([Homework.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = ModelContext(container)
        context.autosaveEnabled = false
        return (container, context)
    }
}
