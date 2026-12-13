import XCTest
@testable import Life_USTC

final class LoginConfirmationTests: XCTestCase {
    func testTapAndTimerCanAcknowledgeTheSameLoginOnlyOnce() {
        var confirmation = LoginConfirmation()
        let id = confirmation.begin()
        XCTAssertTrue(confirmation.finish(id))
        XCTAssertFalse(confirmation.finish(id))
        XCTAssertNil(confirmation.id)
    }

    func testAnOlderAlertCannotFinishTheReplacementLogin() {
        var confirmation = LoginConfirmation()
        let previous = confirmation.begin()
        let current = confirmation.begin()
        XCTAssertFalse(confirmation.finish(previous))
        XCTAssertEqual(confirmation.id, current)
        XCTAssertTrue(confirmation.finish(current))
    }

    func testLeavingTheAccountScreenDiscardsDelayedResultsAndAcknowledgements() {
        var confirmation = LoginConfirmation()
        let id = confirmation.begin()
        confirmation.cancel()
        XCTAssertNil(confirmation.id)
        XCTAssertFalse(confirmation.finish(id))
    }
}
