import XCTest
@testable import Life_USTC

final class CalendarExportOwnershipTests: XCTestCase {
    private let suite = "CalendarExportOwnershipTests.\(UUID().uuidString)"
    private var defaults: UserDefaults!
    private let original = CalendarExport.Receipt(calendarID: "exams", itemIDs: ["event-1", "event-2"])

    override func setUpWithError() throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() {
        defaults?.removePersistentDomain(forName: suite)
        defaults = nil
    }

    private func session(
        demo: Bool = false, server: String? = "https://campus.example", userID: String? = "student-a"
    ) throws -> CalendarExport.Session {
        let url = try server.map { try XCTUnwrap(URL(string: $0)) }
        return try XCTUnwrap(CalendarExport.Session(revision: UUID(), demo: demo, server: url, userID: userID))
    }

    @MainActor
    func testRepeatExportsOnlyReceiveTheirOwnLastCommittedItems() async throws {
        let owner = try session()
        let curriculum = CalendarExport.Receipt(calendarID: "classes", itemIDs: ["lecture"])
        let updated = CalendarExport.Receipt(calendarID: "exams", itemIDs: ["event-3"])
        try await CalendarExport.exams.replace(
            itemCount: 2, in: defaults, session: { owner }, authorize: { true }
        ) { earlier in
            XCTAssertNil(earlier, "A matching title from an older app cannot grant ownership")
            return self.original
        }
        try await CalendarExport.curriculum.replace(
            itemCount: 1, in: defaults, session: { owner }, authorize: { true }
        ) { earlier in
            XCTAssertNil(earlier)
            return curriculum
        }
        try await CalendarExport.exams.replace(
            itemCount: 1, in: defaults, session: { owner }, authorize: { true }
        ) { earlier in
            XCTAssertEqual(earlier, self.original)
            return updated
        }
        XCTAssertEqual(CalendarExport.exams.receipt(for: owner, in: defaults), updated)
        XCTAssertEqual(CalendarExport.curriculum.receipt(for: owner, in: defaults), curriculum)
    }

    func testMissingMovedAndPersonalEventsAreNeverSelected() {
        let previous = CalendarExport.Receipt(calendarID: "exams", itemIDs: ["old", "missing", "moved"])
        let entries = ["old": "exams", "moved": "personal", "personal": "exams"]
        let selected = previous.existingItems(fetch: { id in
            entries[id].map { (id: id, calendarID: $0) }
        }, calendarIDOf: { $0.calendarID })
        XCTAssertEqual(selected.map(\.id), ["old"])
    }

    @MainActor
    func testEmptyDeniedAndFailedExportsKeepThePreviousReceipt() async throws {
        let owner = try session()
        let export = CalendarExport.exams
        try await export.replace(
            itemCount: 2, in: defaults, session: { owner }, authorize: { true }
        ) { _ in self.original }
        var authorizationCount = 0
        var commitCount = 0
        for (count, allowed) in [(0, true), (1, false), (1, true)] {
            do {
                try await export.replace(itemCount: count, in: defaults, session: { owner }, authorize: {
                    authorizationCount += 1
                    return allowed
                }) { _ in
                    commitCount += 1
                    throw CocoaError(.fileWriteNoPermission)
                }
                XCTFail("An unsuccessful export cannot be reported as saved")
            } catch CalendarExportError.empty {
                XCTAssertEqual(count, 0)
            } catch CalendarExportError.accessDenied {
                XCTAssertFalse(allowed)
            } catch {
                XCTAssertEqual((error as? CocoaError)?.code, .fileWriteNoPermission)
            }
            XCTAssertEqual(export.receipt(for: owner, in: defaults), original)
        }
        XCTAssertEqual(authorizationCount, 2)
        XCTAssertEqual(commitCount, 1)
    }

    @MainActor
    func testReceiptsFollowTheSameAccountAcrossSessionsButNeverCrossOwners() async throws {
        let export = CalendarExport.exams
        let legacy = ["calendar": "unverified", "items": ["legacy"]] as [String: Any]
        defaults.set(legacy, forKey: "calendarExport.v1.exams")

        let owners = try [
            session(), session(userID: "student-b"), session(server: "https://other.example"),
            session(demo: true), session(server: nil, userID: nil),
        ]
        for (index, owner) in owners.enumerated() {
            try await export.replace(
                itemCount: 1, in: defaults, session: { owner }, authorize: { true }
            ) { earlier in
                XCTAssertNil(earlier)
                return .init(calendarID: "calendar-\(index)", itemIDs: ["event-\(index)"])
            }
        }
        XCTAssertEqual(export.receipt(for: try session(), in: defaults)?.calendarID, "calendar-0")
        XCTAssertEqual(export.receipt(for: try session(demo: true, userID: nil), in: defaults)?.calendarID, "calendar-3")
        XCTAssertEqual(defaults.dictionary(forKey: "calendarExport.v1.exams")?["calendar"] as? String, "unverified")
        let keys = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("calendarExport.") }
        XCTAssertFalse(keys.contains { $0.contains("student-a") || $0.contains("campus.example") })
    }

    @MainActor
    func testMissingIdentityAndSessionChangesStopBeforeAnyCalendarWrites() async throws {
        let export = CalendarExport.exams
        let owner = try session()
        let replacement = try session()
        let demo = try session(demo: true)
        try await export.replace(
            itemCount: 2, in: defaults, session: { owner }, authorize: { true }
        ) { _ in self.original }
        for id in [nil, "", "  "] as [String?] {
            let url = try XCTUnwrap(URL(string: "https://campus.example"))
            XCTAssertNil(CalendarExport.Session(revision: UUID(), demo: false, server: url, userID: id))
        }
        // Before permission, during the prompt, and while looking up room coordinates.
        for step in 0...2 {
            var active = step == 0 ? nil : owner
            do {
                try await export.replace(itemCount: 1, in: defaults, session: { active }, authorize: {
                    XCTAssertGreaterThan(step, 0)
                    if step == 1 { active = replacement }
                    return true
                }, prepare: {
                    XCTAssertEqual(step, 2)
                    active = demo
                }) { _ in
                    XCTFail("A stale schedule must never reach EventKit")
                    return self.original
                }
                XCTFail("Expected an unavailable or changed account")
            } catch CalendarExportError.accountUnavailable {}
            XCTAssertEqual(export.receipt(for: owner, in: defaults), original)
            XCTAssertNil(export.receipt(for: demo, in: defaults))
        }
    }

    @MainActor
    func testSecondExportCannotStartDuringTheFirstPermissionPrompt() async throws {
        let owner = try session()
        try await CalendarExport.exams.replace(itemCount: 1, in: defaults, session: { owner }, authorize: {
            do {
                try await CalendarExport.curriculum.replace(itemCount: 1, in: self.defaults, session: { owner }, authorize: {
                    XCTFail("Another prompt must not open")
                    return true
                }) { _ in
                    XCTFail("Another export must not commit")
                    return self.original
                }
                XCTFail("Expected an export in progress")
            } catch CalendarExportError.inProgress {}
            return true
        }) { _ in self.original }
        XCTAssertEqual(CalendarExport.exams.receipt(for: owner, in: defaults), original)
        XCTAssertNil(CalendarExport.curriculum.receipt(for: owner, in: defaults))
    }
}
