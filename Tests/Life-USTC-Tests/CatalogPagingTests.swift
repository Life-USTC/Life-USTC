import XCTest
@testable import Life_USTC

final class CatalogPagingTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    @MainActor
    func testEditBeforeDebounceCannotAppendToThePreviousSearch() async {
        let model = makeModel()
        MockURLProtocol.stubJSON(page(1, id: 8))
        await model.load()
        model.search = "  Art  "
        XCTAssertTrue(model.isEmpty)
        XCTAssertFalse(model.hasLoadedPage)
        await model.load(append: true)
        XCTAssertEqual(pages, ["1"])
        MockURLProtocol.stubJSON(page(1, id: 17))
        await model.loadIfNeeded()
        XCTAssertEqual(query("search"), ["Art"])
        XCTAssertEqual(model.sections.map(\.id), [17])

        let original = model.requestID
        model.search = "Art\n"
        model.educationLevelID = 3
        XCTAssertEqual(model.requestID, original)
        await model.loadIfNeeded()
        XCTAssertEqual(pages, ["1", "1"])
        XCTAssertEqual(model.sections.map(\.id), [17])

        model.kind = .courses
        XCTAssertTrue(model.sections.isEmpty)
        await model.loadIfNeeded()
        XCTAssertEqual(model.courses.map(\.id), [17])
        XCTAssertEqual(query("educationLevelId"), ["3"])
        model.educationLevelID = 4
        XCTAssertTrue(model.courses.isEmpty)
        XCTAssertFalse(model.hasMore)
    }

    @MainActor
    func testRetryAppendsOnlyTheFailedPageAndBackKeepsTheResult() async {
        let model = makeModel()
        model.semesterID = 71
        MockURLProtocol.stubJSON(page(1, id: 1))
        await model.load()
        MockURLProtocol.stubJSON(page(2, id: 2))
        await model.load(append: true)
        MockURLProtocol.stubJSON(["error": "Try later"], statusCode: 503)
        await model.load(append: true)
        XCTAssertTrue(model.failedAppend)
        XCTAssertNotNil(model.error)
        XCTAssertEqual(model.sections.map(\.id), [1, 2])
        await model.loadIfNeeded()
        MockURLProtocol.stubJSON(page(3, id: 3))
        await model.retry()
        await model.loadIfNeeded()
        XCTAssertEqual(pages, ["1", "2", "3", "3"])
        XCTAssertEqual(query("semesterId"), Array(repeating: "71", count: 4))
        XCTAssertEqual(model.sections.map(\.id), [1, 2, 3])
        XCTAssertNil(model.error)
        XCTAssertFalse(model.hasMore)
    }

    @MainActor
    func testFailedRefreshKeepsTheRowsAndRetriesPageOne() async {
        let model = makeModel()
        model.kind = .teachers
        MockURLProtocol.stubJSON(page(1, id: 1))
        await model.load()
        MockURLProtocol.stubJSON(page(2, id: 2))
        await model.load(append: true)
        MockURLProtocol.stubJSON(["error": "Try later"], statusCode: 503)
        await model.load()
        XCTAssertNotNil(model.error)
        XCTAssertFalse(model.failedAppend)
        XCTAssertTrue(model.hasMore)
        XCTAssertEqual(model.teachers.map(\.id), [1, 2])
        MockURLProtocol.stubJSON(page(1, id: nil, total: 0))
        await model.retry()
        await model.loadIfNeeded()
        XCTAssertTrue(model.hasLoadedPage)
        XCTAssertTrue(model.isEmpty)
        XCTAssertFalse(model.hasMore)
        XCTAssertNil(model.error)
        XCTAssertEqual(pages, ["1", "2", "1", "1"])
    }

    @MainActor
    func testUnexpectedPageIsRecoverableAndAnEmptyFinalPageEndsPaging() async {
        let model = makeModel()
        MockURLProtocol.stubJSON(page(1, id: 1))
        await model.load()
        await model.load(append: true)
        XCTAssertNotNil(model.error)
        XCTAssertEqual(model.sections.map(\.id), [1])
        MockURLProtocol.stubJSON(page(2, id: nil, total: 1))
        await model.retry()
        XCTAssertNil(model.error)
        XCTAssertFalse(model.hasMore)
        XCTAssertEqual(model.sections.map(\.id), [1])
        XCTAssertEqual(pages, ["1", "2", "2"])
    }

    @MainActor
    func testDelayedAppendCannotReturnAfterAFilterChangesAndChangesBack() async throws {
        for status in [200, 503] {
            let model = makeModel(session: DeferredSubscriptionURLProtocol.session())
            defer { DeferredSubscriptionURLProtocol.reset() }
            respondWithFirstPage(id: 1)
            await model.load()
            let sent = expectation(description: "Page two requested")
            DeferredSubscriptionURLProtocol.onRequest = { _ in sent.fulfill() }
            let earlier = Task { await model.load(append: true) }
            defer { earlier.cancel() }
            await fulfillment(of: [sent], timeout: 2)
            let pending = try XCTUnwrap(DeferredSubscriptionURLProtocol.requests.dropFirst().first)
            let previous = model.requestID
            model.semesterID = 4
            model.semesterID = nil
            XCTAssertNotEqual(model.requestID, previous)
            try pending.complete(page(2, id: 2), statusCode: status)
            await earlier.value

            XCTAssertTrue(model.isEmpty)
            XCTAssertFalse(model.isLoading)
            XCTAssertNil(model.error)
            await model.retry()
            XCTAssertEqual(DeferredSubscriptionURLProtocol.requests.count, 2)
        }
    }

    @MainActor
    func testReappearingCanReplaceACancelledInitialRead() async {
        let model = makeModel(session: DeferredSubscriptionURLProtocol.session())
        defer { DeferredSubscriptionURLProtocol.reset() }
        let sent = expectation(description: "Initial request in flight")
        DeferredSubscriptionURLProtocol.onRequest = { _ in sent.fulfill() }
        let first = Task { await model.loadIfNeeded() }
        await fulfillment(of: [sent], timeout: 2)
        first.cancel()
        respondWithFirstPage(id: 42)
        await model.loadIfNeeded()
        await first.value
        XCTAssertEqual(DeferredSubscriptionURLProtocol.requests.count, 2)
        XCTAssertEqual(model.sections.map(\.id), [42])
        XCTAssertFalse(model.isLoading)
        XCTAssertNil(model.error)
    }

    @MainActor
    private func respondWithFirstPage(id: Int) {
        let response = page(1, id: id)
        DeferredSubscriptionURLProtocol.onRequest = { request in
            do {
                try request.complete(response)
            } catch {
                XCTFail("Catalog fixture failed: \(error)")
                request.client?.urlProtocol(request, didFailWithError: error)
            }
        }
    }

    @MainActor
    private func makeModel(session: URLSession = MockURLProtocol.mockSession()) -> ServerCatalogModel {
        ServerCatalogModel(client: ServerClient(configuration: .init(
            baseURL: URL(string: "https://catalog.example")!,
            session: session, tokenStore: MockTokenStore()
        )))
    }

    private func page(_ number: Int, id: Int?, total: Int = 3) -> [String: Any] {
        let rows: [[String: Any]] = id.map { [["id": $0, "jwId": $0, "code": "MATH.\($0)", "nameCn": "数学"]] } ?? []
        return ["data": rows, "pagination": ["page": number, "pageSize": 1, "total": total, "totalPages": max(total, 1)]]
    }

    private var pages: [String] { query("page") }

    private func query(_ name: String) -> [String] {
        MockURLProtocol.capturedRequests.compactMap {
            URLComponents(url: $0.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
        }
    }
}
