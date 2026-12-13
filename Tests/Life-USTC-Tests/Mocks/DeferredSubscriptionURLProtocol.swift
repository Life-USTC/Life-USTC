import Foundation

final class DeferredSubscriptionURLProtocol: URLProtocol {
    @MainActor static var requests: [DeferredSubscriptionURLProtocol] = []
    @MainActor static var onRequest: ((DeferredSubscriptionURLProtocol) -> Void)?

    @MainActor
    static func session() -> URLSession {
        reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Self.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Task { @MainActor in Self.requests.append(self); Self.onRequest?(self) }
    }
    override func stopLoading() {}

    @MainActor
    static func reset() {
        requests = []
        onRequest = nil
    }

    @MainActor
    func complete(_ json: [String: Any], statusCode: Int = 200) throws {
        let response = HTTPURLResponse(url: request.url!, statusCode: statusCode, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try JSONSerialization.data(withJSONObject: json))
        client?.urlProtocolDidFinishLoading(self)
    }
}
