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

    @MainActor
    func testRepeatExportsOnlyReceiveTheirOwnLastCommittedItems() async throws {
        let curriculum = CalendarExport.Receipt(calendarID: "classes", itemIDs: ["lecture"])
        let updated = CalendarExport.Receipt(calendarID: "exams", itemIDs: ["event-3"])
        try await CalendarExport.exams.replace(itemCount: 2, in: defaults, authorize: { true }) { earlier in
            XCTAssertNil(earlier, "A matching title from an older app cannot grant ownership")
            return self.original
        }
        try await CalendarExport.curriculum.replace(itemCount: 1, in: defaults, authorize: { true }) { earlier in
            XCTAssertNil(earlier)
            return curriculum
        }
        try await CalendarExport.exams.replace(itemCount: 1, in: defaults, authorize: { true }) { earlier in
            XCTAssertEqual(earlier, self.original)
            return updated
        }
        XCTAssertEqual(CalendarExport.exams.receipt(in: defaults), updated)
        XCTAssertEqual(CalendarExport.curriculum.receipt(in: defaults), curriculum)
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
        let export = CalendarExport.exams
        try await export.replace(itemCount: 2, in: defaults, authorize: { true }) { _ in self.original }
        var authorizationCount = 0
        var commitCount = 0
        for (count, allowed) in [(0, true), (1, false), (1, true)] {
            do {
                try await export.replace(itemCount: count, in: defaults, authorize: {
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
            XCTAssertEqual(export.receipt(in: defaults), original)
        }
        XCTAssertEqual(authorizationCount, 2)
        XCTAssertEqual(commitCount, 1)
    }
}
