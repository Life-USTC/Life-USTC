import Foundation

enum ServerRequestActivity: String, Sendable {
    case interactive
    case background
    case development

    static let header = "X-Life-Activity"

    @TaskLocal static var current: ServerRequestActivity = .interactive

    @MainActor
    static func backgroundRefresh(_ refresh: @MainActor () async -> Void) async {
        await $current.withValue(.background) { await refresh() }
    }
}

final class ServerActivityRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(Self.forwardedRequest(request, from: response.url))
    }

    static func forwardedRequest(_ request: URLRequest, from source: URL?) -> URLRequest {
        guard let source, let target = request.url, sameOrigin(source, target) else {
            var redirection = request
            redirection.setValue(nil, forHTTPHeaderField: ServerRequestActivity.header)
            return redirection
        }
        return request
    }

    private static func sameOrigin(_ source: URL, _ target: URL) -> Bool {
        guard let scheme = source.scheme?.lowercased(), scheme == "http" || scheme == "https",
              scheme == target.scheme?.lowercased(),
              let host = source.host?.lowercased(), host == target.host?.lowercased()
        else { return false }

        let defaultPort = scheme == "https" ? 443 : 80
        return (source.port ?? defaultPort) == (target.port ?? defaultPort)
    }
}
