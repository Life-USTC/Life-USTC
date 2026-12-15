import Foundation
import SwiftData
import XCTest
@testable import Life_USTC

final class USTCExamImportTests: XCTestCase {
    private let suite = "ExamRefresh.\(UUID().uuidString)"
    private var preferences: UserDefaults { UserDefaults(suiteName: suite)! }

    override func tearDown() {
        preferences.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    @MainActor
    func testRefreshUpdatesTheMatchingExamOnceAndKeepsOtherRows() async throws {
        let store = try makeStore()
        let reader = ModelContext(store)
        let original = try reader.fetch(FetchDescriptor<Exam>())
        let final = try XCTUnwrap(original.first { $0.typeName == "Final" })
        let service = fixture()
        defer { MockURLProtocol.reset() }
        var saves = 0
        try await USTCExamRefresh(preferences: preferences).run(
            in: store, isCurrent: { true }, authenticate: { true }, fetch: service.fetchExams,
            save: { writer in
                saves += 1
                XCTAssertFalse(writer.autosaveEnabled)
                try writer.save()
            }
        )
        XCTAssertEqual(saves, 1)
        let fresh = ModelContext(store)
        let rows = try fresh.fetch(FetchDescriptor<Exam>())
        XCTAssertEqual(rows.count, 3)
        let updated = try XCTUnwrap(rows.first { $0.persistentModelID == final.persistentModelID })
        XCTAssertEqual(ProductCalendar.dateTimeLabel(for: updated.startDate), "2027-01-08 23:00")
        XCTAssertEqual(ProductCalendar.dateTimeLabel(for: updated.endDate), "2027-01-09 00:15")
        XCTAssertEqual(updated.classRoomDistrict, "East")
        XCTAssertEqual(updated.classRoomBuildingName, "Building 2")
        XCTAssertEqual(updated.classRoomName, "2201")
        XCTAssertEqual(updated.detailText, "Bring ID")
        XCTAssertEqual(rows.first { $0.typeName == "Midterm" }?.classRoomName, "Original")
        let inserted = try XCTUnwrap(rows.first { $0.lessonCode == "B.01" })
        XCTAssertEqual(inserted.classRoomName, "Room 3")
        XCTAssertEqual(inserted.hasStartTime, true)
        XCTAssertEqual(inserted.hasEndTime, false)
    }

    @MainActor
    func testFailedSaveRollsBackUpdatesAndInsertsBeforeRetry() async throws {
        let store = try makeStore()
        let refresh = USTCExamRefresh(preferences: preferences)
        let service = fixture()
        defer { MockURLProtocol.reset() }
        var failed: ModelContext?
        do {
            try await refresh.run(
                in: store, isCurrent: { true }, authenticate: { true }, fetch: service.fetchExams,
                save: { writer in
                    failed = writer
                    throw URLError(.cannotCreateFile)
                }
            )
            XCTFail("Expected a failed save")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cannotCreateFile)
        }
        XCTAssertFalse(try XCTUnwrap(failed).hasChanges)
        try checkOriginal(in: store)
        try await refresh.run(in: store, isCurrent: { true }, authenticate: { true }, fetch: service.fetchExams)
        let reader = ModelContext(store)
        XCTAssertEqual(try reader.fetch(FetchDescriptor<Exam>()).count, 3)
    }

    @MainActor
    func testAccountChangeStopsTheNextReadAndDiscardsDelayedRows() async throws {
        let store = try makeStore()
        let service = fixture()
        defer { MockURLProtocol.reset() }
        for changeDuringLogin in [true, false] {
            let login = LoginState()
            let session = login.session
            try await expectCancellation {
                try await USTCExamRefresh(preferences: self.preferences).run(
                    in: store, isCurrent: { login.session == session },
                    authenticate: {
                        if changeDuringLogin { login.invalidate() }
                        return true
                    },
                    fetch: {
                        XCTAssertFalse(changeDuringLogin)
                        let rows = try await service.fetchExams()
                        login.invalidate()
                        return rows
                    }
                )
            }
            try checkOriginal(in: store)
        }
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 1)
    }

    @MainActor
    func testCancelledReadNeverSavesItsRows() async throws {
        let store = try makeStore()
        let service = fixture()
        defer { MockURLProtocol.reset() }
        let operation = Task { @MainActor in
            try await USTCExamRefresh(preferences: self.preferences).run(
                in: store, isCurrent: { true }, authenticate: { true },
                fetch: {
                    let rows = try await service.fetchExams()
                    withUnsafeCurrentTask { $0?.cancel() }
                    return rows
                }
            )
        }
        try await expectCancellation { try await operation.value }
        try checkOriginal(in: store)
    }

    @MainActor
    func testACompletedNewerRefreshWinsOverAnOlderRead() async throws {
        let store = try makeStore()
        let refresh = USTCExamRefresh(preferences: preferences)
        let service = fixture(room: "Earlier")
        defer { MockURLProtocol.reset() }
        try await expectCancellation {
            try await refresh.run(
                in: store, isCurrent: { true }, authenticate: { true },
                fetch: {
                    let rows = try await service.fetchExams()
                    let next = self.fixture(room: "Latest")
                    try await refresh.run(
                        in: store, isCurrent: { true }, authenticate: { true }, fetch: next.fetchExams
                    )
                    return rows
                }
            )
        }
        let reader = ModelContext(store)
        let rows = try reader.fetch(FetchDescriptor<Exam>())
        XCTAssertEqual(rows.first { $0.lessonCode == "B.01" }?.classRoomName, "Latest")
    }

    @MainActor
    func testExamReceiptAndFirstImportCommitOrFailTogether() async throws {
        let store = try makeStore(empty: true)
        let refresh = USTCExamRefresh(preferences: preferences)
        let service = fixture()
        defer { MockURLProtocol.reset() }
        let rows = try await service.fetchExams()
        try await refresh.run(in: store, isCurrent: { true }, authenticate: { true },
                              fetch: { rows.filter { $0.dateTime == "待定" } })
        XCTAssertEqual(try ModelContext(store).fetchCount(FetchDescriptor<LocalLearningReceipt>()), 0)
        do {
            try await refresh.run(
                in: store, isCurrent: { true }, authenticate: { true }, fetch: { rows },
                save: { _ in throw URLError(.cannotCreateFile) }
            )
            XCTFail("Rejected save unexpectedly succeeded")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cannotCreateFile)
        }
        let failed = ModelContext(store)
        XCTAssertEqual(try failed.fetchCount(FetchDescriptor<Exam>()), 0)
        XCTAssertEqual(try failed.fetchCount(FetchDescriptor<LocalLearningReceipt>()), 0)

        try await refresh.run(in: store, isCurrent: { true }, authenticate: { true }, fetch: { rows })
        let reader = ModelContext(store)
        let session = try XCTUnwrap(USTCLearningSession.current(in: preferences))
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<Exam>()), 2)
        XCTAssertTrue(try ServerDataProvider.canReuseOnLaunch(signedIn: false, localSession: session, context: reader))
    }

    @MainActor
    func testExamReadCannotReestablishALostUniversitySession() async throws {
        let store = try makeStore(empty: true)
        let refresh = USTCExamRefresh(preferences: preferences)
        let service = fixture()
        defer { MockURLProtocol.reset() }
        try await expectCancellation {
            try await refresh.run(in: store, isCurrent: { true }, authenticate: { true }, fetch: {
                let rows = try await service.fetchExams()
                USTCLearningSession.invalidate(in: self.preferences)
                return rows
            })
        }
        XCTAssertNil(USTCLearningSession.current(in: preferences))
        let reader = ModelContext(store)
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<Exam>()), 0)
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<LocalLearningReceipt>()), 0)
    }

    @MainActor
    private func fixture(room: String = "Room 3") -> USTCAASService {
        MockURLProtocol.reset()
        MockURLProtocol.stubData(Data("""
        <table id="exams"><tbody>
        <tr><td>A.01</td><td>Final</td><td>Calculus</td><td>2027-01-08 23:00-00:15</td>
            <td>2201</td><td>Building 2</td><td>East</td><td>Bring ID</td></tr>
        <tr><td>B.01</td><td>Final</td><td>Physics</td><td>2027-01-09 09:00</td>
            <td>Room 2</td><td>Lab</td><td>West</td><td></td></tr>
        <tr><td>B.01</td><td>Final</td><td>Physics</td><td>2027-01-09 10:00</td>
            <td>\(room)</td><td>Lab</td><td>West</td><td></td></tr>
        <tr><td>A.01</td><td>Midterm</td><td>Calculus</td><td>待定</td>
            <td>TBD</td><td></td><td></td><td></td></tr>
        </tbody></table>
        """.utf8), contentType: "text/html")
        return USTCAASService(session: MockURLProtocol.mockSession())
    }

    @MainActor
    private func makeStore(empty: Bool = false) throws -> ModelContainer {
        let schema = SwiftDataStack.schema
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        if empty { return container }
        let context = ModelContext(container)
        for type in ["Final", "Midterm"] {
            context.insert(Exam(
                lessonCode: "A.01", courseName: "Calculus", typeName: type,
                startDate: .distantPast, endDate: .distantPast, classRoomName: "Original",
                classRoomBuildingName: "", classRoomDistrict: "", description: ""
            ))
        }
        try context.save()
        return container
    }

    @MainActor
    private func checkOriginal(in store: ModelContainer) throws {
        let reader = ModelContext(store)
        let rows = try reader.fetch(FetchDescriptor<Exam>())
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows.allSatisfy { $0.classRoomName == "Original" })
    }

    @MainActor
    private func expectCancellation(
        _ operation: () async throws -> Void, file: StaticString = #filePath, line: UInt = #line
    ) async throws {
        do {
            try await operation()
            XCTFail("Expected the exam refresh to be cancelled", file: file, line: line)
        } catch is CancellationError {}
    }
}
