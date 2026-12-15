import XCTest
@testable import Life_USTC

@MainActor
final class SubscriptionListTests: XCTestCase {
    private typealias Deferred = DeferredSubscriptionURLProtocol

    private func subscriptions(kind: String = "regular") -> [String: Any] {
        ["subscription": ["sections": [
            ["id": 7, "jwId": 42, "code": "MATH101.01", "kind": kind,
             "semester": ["id": 2, "code": "2026-FALL", "nameCn": "2026 秋"]],
        ]]]
    }

    private func loadedList() async -> (ServerSubscriptionsModel, ServerClient, MockTokenStore) {
        let tokens = MockTokenStore()
        tokens.accessToken = "reader"
        let client = ServerClient(configuration: .init(
            baseURL: URL(string: "https://subscriptions.example")!,
            session: Deferred.session(), tokenStore: tokens
        ))
        let model = ServerSubscriptionsModel(client: client)
        let first = subscriptions()
        Deferred.onRequest = { $0.respond(first) }
        await model.load()
        XCTAssertTrue(model.canEdit)
        model.semesterID = 2
        return (model, client, tokens)
    }

    private func holdNext(_ action: @escaping @MainActor () async -> Void) async throws -> (Task<Void, Never>, Deferred) {
        let started = expectation(description: "Subscription request started")
        let index = Deferred.requests.count
        Deferred.onRequest = { _ in started.fulfill() }
        let task = Task { await action() }
        await fulfillment(of: [started], timeout: 2)
        Deferred.onRequest = { request in
            XCTFail("Unexpected request \(request.request.httpMethod ?? "")")
            request.respond(["error": "Unexpected request"], statusCode: 503)
        }
        let request = try XCTUnwrap(Deferred.requests.dropFirst(index).first)
        return (task, request)
    }

    func testBackRefreshKeepsTheSelectedOfferingReadOnlyUntilRetryConfirmsMembership() async throws {
        defer { Deferred.reset() }
        let (model, _, _) = await loadedList()
        let previous = try XCTUnwrap(model.sections.first)
        let (refresh, read) = try await holdNext { await model.load() }
        XCTAssertEqual(read.request.httpMethod, "GET")
        XCTAssertTrue(model.isLoading)
        XCTAssertEqual(model.groups.map(\.id), [2])
        XCTAssertEqual(model.filteredSections.map(\.jwId), [42])
        XCTAssertFalse(model.canEdit)
        await model.remove(previous)
        try read.complete(["error": "Cannot refresh subscriptions"], statusCode: 503)
        await refresh.value
        XCTAssertEqual(model.error, "Cannot refresh subscriptions")
        XCTAssertEqual(model.sections.map(\.id), [7])
        XCTAssertEqual(model.semesterID, 2)
        XCTAssertFalse(model.isLoading)
        await model.setKind(.auditor, for: previous)
        XCTAssertEqual(Deferred.requests.count, 2)

        let (retry, next) = try await holdNext { await model.load() }
        try next.complete(["subscription": NSNull()])
        await retry.value
        XCTAssertTrue(model.sections.isEmpty)
        XCTAssertNil(model.semesterID)
        XCTAssertNil(model.error)
        await model.remove(previous)
        XCTAssertEqual(Deferred.requests.map(\.request.httpMethod), ["GET", "GET", "GET"])
    }

    func testReplacedAccountCannotReadPreviousRowsOrPublishALateResponse() async throws {
        defer { Deferred.reset() }
        let (model, client, tokens) = await loadedList()
        let (first, oldRead) = try await holdNext { await model.load() }
        client.clearTokens()
        tokens.accessToken = "another-reader"
        XCTAssertTrue(model.sections.isEmpty)
        let (second, newRead) = try await holdNext { await model.load() }
        XCTAssertNil(model.semesterID)
        XCTAssertTrue(model.groups.isEmpty)
        XCTAssertEqual(newRead.request.value(forHTTPHeaderField: "Authorization"), "Bearer another-reader")
        try oldRead.complete(subscriptions())
        await first.value
        XCTAssertTrue(model.isLoading)
        XCTAssertTrue(model.sections.isEmpty)
        try newRead.complete(subscriptions(kind: "auditor"))
        await second.value
        XCTAssertEqual(model.sections.map(\.kind), [.auditor])
        XCTAssertNil(model.error)
        XCTAssertFalse(model.isLoading)
    }

    func testRoleChangeOwnsOneConfirmationReadAndRejectsActionsFromTheOldRow() async throws {
        defer { Deferred.reset() }
        let (model, _, _) = await loadedList()
        let original = try XCTUnwrap(model.sections.first)
        let (save, write) = try await holdNext { await model.setKind(.auditor, for: original) }
        XCTAssertEqual(write.request.httpMethod, "PATCH")
        XCTAssertTrue(model.isSaving)
        await model.load()
        await model.remove(original)
        XCTAssertEqual(Deferred.requests.count, 2)
        let updated = subscriptions(kind: "auditor")
        Deferred.onRequest = { $0.respond(updated) }
        try write.complete(["sectionJwId": 42, "kind": "auditor"])
        await save.value
        XCTAssertFalse(model.isSaving)
        XCTAssertTrue(model.canEdit)
        XCTAssertEqual(model.sections.map(\.kind), [.auditor])
        await model.remove(original)
        XCTAssertEqual(Deferred.requests.map(\.request.httpMethod), ["GET", "PATCH", "GET"])
    }

    func testLateRoleChangeCannotReloadOrUnlockAnotherAccountsList() async throws {
        defer { Deferred.reset() }
        let (model, client, tokens) = await loadedList()
        let original = try XCTUnwrap(model.sections.first)
        let (save, write) = try await holdNext { await model.setKind(.auditor, for: original) }
        client.clearTokens()
        tokens.accessToken = "another-reader"
        let (load, read) = try await holdNext { await model.load() }
        XCTAssertFalse(model.isSaving)
        XCTAssertTrue(model.sections.isEmpty)
        try write.complete(["sectionJwId": 42, "kind": "auditor"])
        await save.value
        XCTAssertTrue(model.isLoading)
        XCTAssertFalse(model.canEdit)
        try read.complete(subscriptions(kind: "teaching_assistant"))
        await load.value
        XCTAssertEqual(model.sections.map(\.kind), [.teachingAssistant])
        XCTAssertTrue(model.canEdit)
        XCTAssertNil(model.error)
        XCTAssertEqual(Deferred.requests.map(\.request.httpMethod), ["GET", "PATCH", "GET"])
    }
}

private extension DeferredSubscriptionURLProtocol {
    @MainActor
    func respond(_ body: [String: Any], statusCode: Int = 200) {
        XCTAssertNoThrow(try complete(body, statusCode: statusCode))
    }
}
