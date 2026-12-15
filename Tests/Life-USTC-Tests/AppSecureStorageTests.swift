import XCTest
@testable import Life_USTC

final class AppSecureStorageTests: XCTestCase {
    private enum ReadFailure: Error { case unavailable }

    func testTemporaryFailureLeavesStoredValueIntactAndNextReadCanRecover() {
        var unavailable = true
        let field = AppSecureStorage(read: {
            if unavailable { throw ReadFailure.unavailable }
            return "original"
        }, write: { _ in XCTFail("Reading cannot change a saved value") })

        XCTAssertEqual(field.wrappedValue, "")
        unavailable = false
        XCTAssertEqual(field.wrappedValue, "original")
    }

    func testMissingValueDoesNotCreateAnEmptyEntry() {
        let field = AppSecureStorage(read: { nil }, write: { _ in XCTFail("Unexpected write") })
        XCTAssertEqual(field.wrappedValue, "")
    }

    func testExplicitInputIsSavedOnceAfterAnUnavailableRead() {
        var writes: [String] = []
        let field = AppSecureStorage(read: {
            guard let value = writes.last else { throw ReadFailure.unavailable }
            return value
        }, write: { writes.append($0) })

        XCTAssertEqual(field.wrappedValue, "")
        field.wrappedValue = "entered"
        XCTAssertEqual(field.wrappedValue, "entered")
        XCTAssertEqual(writes, ["entered"])
    }
}
