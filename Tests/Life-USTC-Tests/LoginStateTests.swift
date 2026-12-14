import XCTest
@testable import Life_USTC

final class LoginStateTests: XCTestCase {
    @MainActor
    func testFreshLoginIsReusedAndExpiredEntriesRequireAnotherAttempt() async throws {
        let client = Client()
        let first = try await client.login { true }
        let cached = try await client.login { false }
        XCTAssertTrue(first)
        XCTAssertTrue(cached)
        XCTAssertEqual(client.attempts, 1)

        client.timestamp = Date().addingTimeInterval(-300)
        let rejected = try await client.login { false }
        XCTAssertFalse(rejected)
        let retried = try await client.login { true }
        XCTAssertTrue(retried)
        XCTAssertEqual(client.attempts, 3)
        XCTAssertEqual(client.writes, 2)
    }

    @MainActor
    func testOldSuccessCannotSatisfyWaitersOrDisplaceTheNextLogin() async throws {
        let client = Client()
        let old = try await startLogin(client)
        let oldWaiter = await joinLogin(client)
        client.clear()
        let current = try await startLogin(client)
        old.response.resume(returning: true)
        for task in [old.task, oldWaiter] {
            do {
                _ = try await task.value
                XCTFail("An earlier account satisfied a request")
            } catch is CancellationError {}
        }
        XCTAssertNil(client.timestamp)
        let currentWaiter = await joinLogin(client)
        current.response.resume(returning: false)
        let results = try await [current.task.value, currentWaiter.value]
        XCTAssertEqual(results, [false, false])
        XCTAssertEqual(client.attempts, 2)
        XCTAssertEqual(client.writes, 0)
    }

    @MainActor
    func testOldErrorGoesOnlyToItsOwnCallersAndKeepsTheNewLoginCached() async throws {
        let client = Client()
        let old = try await startLogin(client)
        let waiter = await joinLogin(client)
        client.clear()
        let current = try await client.login { true }
        XCTAssertTrue(current)
        let timestamp = try XCTUnwrap(client.timestamp)

        old.response.resume(throwing: URLError(.timedOut))
        for task in [old.task, waiter] {
            do {
                _ = try await task.value
                XCTFail("Missing the original service failure")
            } catch let error as URLError {
                XCTAssertEqual(error.code, .timedOut)
            }
        }
        let cached = try await client.login { false }
        XCTAssertTrue(cached)
        XCTAssertEqual(client.timestamp, timestamp)
        XCTAssertEqual(client.writes, 1)
        XCTAssertEqual(client.attempts, 2)
    }

    @MainActor
    func testCancellingOneCallerDoesNotCancelTheSharedLogin() async throws {
        let client = Client()
        let pending = try await startLogin(client)
        let waiter = await joinLogin(client)
        waiter.cancel()
        pending.response.resume(returning: true)
        let results = try await [pending.task.value, waiter.value]
        XCTAssertEqual(results, [true, true])
        XCTAssertEqual(client.attempts, 1)
        XCTAssertEqual(client.writes, 1)
    }

    @MainActor
    func testServiceCancellationIsSharedAndCanBeRetried() async throws {
        let client = Client()
        let pending = try await startLogin(client)
        let waiter = await joinLogin(client)
        pending.response.resume(throwing: CancellationError())
        for task in [pending.task, waiter] {
            do {
                _ = try await task.value
                XCTFail("Missing service cancellation")
            } catch is CancellationError {}
        }
        XCTAssertNil(client.timestamp)
        let retry = try await client.login { true }
        XCTAssertTrue(retry)
        XCTAssertEqual(client.attempts, 2)
        XCTAssertEqual(client.writes, 1)
    }

    @MainActor
    func testAccountChooserContinuesOnlyServicesStillWaitingForCAS() async throws {
        let waiting = Client()
        let established = Client()
        let pending = try await startLogin(established)
        let result = try await waiting.login {
            try await waiting.state.waitForCAS {
                XCTAssertTrue(waiting.state.invalidate(preservingCASWait: true))
                XCTAssertFalse(established.state.invalidate(preservingCASWait: true))
                return true
            }
        }
        pending.response.resume(returning: true)
        do {
            _ = try await pending.task.value
            XCTFail("An earlier service login cannot repopulate the cache")
        } catch is CancellationError {}
        XCTAssertTrue(result)
        XCTAssertEqual(waiting.writes, 1)
        XCTAssertEqual(established.writes, 0)
        XCTAssertFalse(waiting.state.invalidate(preservingCASWait: true))
    }

    @MainActor
    func testExplicitSignInAlwaysInvalidatesTheActiveCASWait() async throws {
        let client = Client()
        do {
            _ = try await client.login {
                let ok = try await client.state.waitForCAS {
                    client.clear()
                    return true
                }
                XCTFail("An invalidated CAS result must not start service login")
                return ok
            }
            XCTFail("An earlier account satisfied a request")
        } catch is CancellationError {}
        XCTAssertEqual(client.writes, 0)
        let result = try await client.login { true }
        XCTAssertTrue(result)
        XCTAssertEqual(client.writes, 1)
    }

    @MainActor
    private final class Client {
        let state = LoginState()
        var timestamp: Date?
        var writes = 0
        var attempts = 0

        func clear() {
            state.invalidate()
            timestamp = nil
        }

        func login(
            checked: (() -> Void)? = nil,
            perform: @escaping @MainActor () async throws -> Bool
        ) async throws -> Bool {
            try await state.requireLogin(
                lastLogined: {
                    checked?()
                    return self.timestamp
                },
                setLastLogined: {
                    self.timestamp = $0
                    self.writes += 1
                },
                performLogin: {
                    self.attempts += 1
                    return try await perform()
                }
            )
        }
    }

    @MainActor
    private func startLogin(_ client: Client) async throws
        -> (task: Task<Bool, Error>, response: CheckedContinuation<Bool, Error>) {
        let started = expectation(description: "Login started")
        var response: CheckedContinuation<Bool, Error>?
        let task = Task {
            try await client.login {
                try await withCheckedThrowingContinuation {
                    response = $0
                    started.fulfill()
                }
            }
        }
        await fulfillment(of: [started], timeout: 2)
        return (task, try XCTUnwrap(response))
    }

    @MainActor
    private func joinLogin(_ client: Client) async -> Task<Bool, Error> {
        let checked = expectation(description: "Another caller checked the cache")
        let task = Task {
            try await client.login(checked: { checked.fulfill() }) {
                XCTFail("Unexpected extra service login")
                return true
            }
        }
        await fulfillment(of: [checked], timeout: 2)
        return task
    }
}
