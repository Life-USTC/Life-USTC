import Foundation
import LifeClientCore
import XCTest

final class NativeConnectionTests: XCTestCase {
    func testNativeTransportRetainsResponseBytes() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let request = URLRequest(url: URL(string: "https://example.test/response")!)
        let response = try await ClientCoreServer.send(request, session: session)
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(response.body, FixtureURLProtocol.body)
        XCTAssertNil(response.headerValue)
        let withHeader = try await ClientCoreServer.send(
            request, session: session, responseHeader: "x-life-ustc-school-organizer-favorites"
        )
        XCTAssertEqual(withHeader.headerValue, "1")
        XCTAssertEqual(withHeader.body, FixtureURLProtocol.body)
    }
}

private final class FixtureURLProtocol: URLProtocol {
    static let body = Data([0, 1, 2, 3, 255, 128, 16, 32])

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/octet-stream", "X-Life-USTC-School-Organizer-Favorites": "1"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
