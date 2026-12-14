import XCTest
@testable import Life_USTC

final class LoginConfirmationTests: XCTestCase {
    func testTapAndTimerCanAcknowledgeTheSameLoginOnlyOnce() throws {
        var confirmation = LoginConfirmation()
        let id = try XCTUnwrap(confirmation.begin())
        XCTAssertTrue(confirmation.finish(id))
        XCTAssertFalse(confirmation.finish(id))
        XCTAssertNil(confirmation.id)
    }

    func testAnOlderAlertCannotFinishTheReplacementLogin() throws {
        var confirmation = LoginConfirmation()
        let previous = try XCTUnwrap(confirmation.begin())
        confirmation.leave(presentingLoginBrowser: false)
        let current = try XCTUnwrap(confirmation.begin())
        XCTAssertFalse(confirmation.finish(previous))
        XCTAssertEqual(confirmation.id, current)
        XCTAssertTrue(confirmation.finish(current))
    }

    func testLeavingTheAccountScreenDiscardsDelayedResultsAndAcknowledgements() throws {
        var confirmation = LoginConfirmation()
        let id = try XCTUnwrap(confirmation.begin())
        confirmation.leave(presentingLoginBrowser: false)
        XCTAssertNil(confirmation.id)
        XCTAssertFalse(confirmation.finish(id))
    }

    func testPresentingTheUniversityBrowserKeepsTheOriginalAttempt() throws {
        var confirmation = LoginConfirmation()
        let id = try XCTUnwrap(confirmation.begin())
        confirmation.leave(presentingLoginBrowser: true)
        XCTAssertEqual(confirmation.id, id)
        XCTAssertNil(confirmation.begin())
        XCTAssertTrue(confirmation.finish(id))
        XCTAssertFalse(confirmation.finish(id))
    }

    func testRepeatedSubmissionCannotReplaceTheRequestAndFailureAllowsRetry() throws {
        var confirmation = LoginConfirmation()
        let failed = try XCTUnwrap(confirmation.begin())
        XCTAssertNil(confirmation.begin())
        XCTAssertEqual(confirmation.id, failed)
        XCTAssertTrue(confirmation.finish(failed))

        let retry = try XCTUnwrap(confirmation.begin())
        XCTAssertFalse(confirmation.finish(failed))
        XCTAssertTrue(confirmation.finish(retry))
    }
}
