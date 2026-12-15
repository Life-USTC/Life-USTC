import XCTest
@testable import Life_USTC

final class USTCCASLoginAttemptTests: XCTestCase {
    @MainActor
    func testSuccessDoesNotSuppressManualEntryOnTheNextAttempt() async throws {
        let browser = Browser()
        let first = try await start(browser)
        browser.attempt.finish(first.id, with: .success(true))
        let signedIn = try await first.result.value
        XCTAssertTrue(signedIn)

        let second = try await start(browser)
        first.timer.resume()
        second.timer.resume()
        await fulfillment(of: [second.visible], timeout: 2)
        XCTAssertEqual(browser.presentations, [second.id])
        browser.attempt.finish(second.id, with: .failure(CancellationError()))
        do {
            _ = try await second.result.value
            XCTFail("Dismissed login succeeded")
        } catch is CancellationError {}
        XCTAssertEqual(browser.closed, [first.id, second.id])
        XCTAssertNil(browser.attempt.id)
    }

    @MainActor
    func testOverlapDoesNotReplaceTheActiveCompletionOrPresentTwice() async throws {
        let browser = Browser()
        let original = try await start(browser)
        do {
            _ = try await browser.attempt.start(
                background: { _ in XCTFail("Started another browser") },
                present: { _ in XCTFail("Presented another browser"); return false },
                close: { XCTFail("Released the active attempt") }
            )
            XCTFail("Concurrent start replaced the pending login")
        } catch is CancellationError {}

        original.timer.resume()
        await fulfillment(of: [original.visible], timeout: 2)
        browser.attempt.finish(original.id, with: .success(true))
        browser.attempt.finish(original.id, with: .success(false))
        let success = try await original.result.value
        XCTAssertTrue(success)
        XCTAssertEqual(browser.presentations, [original.id])
        XCTAssertEqual(browser.closed, [original.id])
    }

    @MainActor
    func testExplicitReplacementIgnoresOldDismissalSuccessAndTimer() async throws {
        let browser = Browser()
        let old = try await start(browser)
        browser.attempt.cancel()
        let replacement = try await start(browser)
        old.timer.resume()
        browser.attempt.finish(old.id, with: .success(false))
        browser.attempt.finish(old.id, with: .success(true))
        do {
            _ = try await old.result.value
            XCTFail("The previous account stayed signed in")
        } catch is CancellationError {}
        XCTAssertEqual(browser.attempt.id, replacement.id)
        replacement.timer.resume()
        await fulfillment(of: [replacement.visible], timeout: 2)
        browser.attempt.finish(replacement.id, with: .success(true))
        let success = try await replacement.result.value
        XCTAssertTrue(success)
        XCTAssertEqual(browser.presentations, [replacement.id])
        XCTAssertEqual(browser.closed, [old.id, replacement.id])
    }

    @MainActor
    func testMissingPresenterAndCallerCancellationAllowAnotherAttempt() async throws {
        let browser = Browser()
        let missing = try await start(browser, canPresent: false)
        missing.timer.resume()
        do {
            _ = try await missing.result.value
            XCTFail("Sign-in completed without a presenter")
        } catch is USTCCASLoginAttempt.PresentationUnavailable {}

        let visible = try await start(browser)
        visible.timer.resume()
        await fulfillment(of: [visible.visible], timeout: 2)
        visible.result.cancel()
        do {
            _ = try await visible.result.value
            XCTFail("Sign-in completed after caller cancellation")
        } catch is CancellationError {}
        let retry = try await start(browser)
        browser.attempt.finish(retry.id, with: .success(true))
        retry.timer.resume()
        let success = try await retry.result.value
        XCTAssertTrue(success)
        XCTAssertEqual(browser.closed, [missing.id, visible.id, retry.id])
        XCTAssertNil(browser.attempt.id)
    }

    @MainActor
    private final class Browser {
        let attempt = USTCCASLoginAttempt()
        var presentations: [UUID] = []
        var closed: [UUID] = []
    }

    private struct Login {
        let id: UUID
        let result: Task<Bool, Error>
        let timer: CheckedContinuation<Void, Error>
        let visible: XCTestExpectation
    }

    @MainActor
    private func start(_ browser: Browser, canPresent: Bool = true) async throws -> Login {
        let ready = expectation(description: "Hidden browser started")
        let visible = XCTestExpectation(description: "Shown after fallback delay")
        var id: UUID?
        var timer: CheckedContinuation<Void, Error>?
        let task = Task {
            try await browser.attempt.start(
                background: { id = $0 },
                present: {
                    browser.presentations.append($0)
                    visible.fulfill()
                    return canPresent
                },
                close: {
                    guard let id else { return XCTFail("Closed before startup") }
                    browser.closed.append(id)
                },
                wait: {
                    try await withCheckedThrowingContinuation {
                        timer = $0
                        ready.fulfill()
                    }
                }
            )
        }
        await fulfillment(of: [ready], timeout: 2)
        return Login(id: try XCTUnwrap(id), result: task, timer: try XCTUnwrap(timer), visible: visible)
    }
}
