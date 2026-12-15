import Foundation
import LifeCore

public struct ClientCoreHTTPResponse: Sendable {
    public let statusCode: Int
    public let body: Data
    public let headerValue: String?
}

public enum ClientCoreAttachmentError: Error {
    case invalidTarget
    case invalidReservation
}

public enum ClientCoreServer {
    public static func request(
        baseURL: URL, operationID: String, path: [String: String], queryItems: [URLQueryItem]
    ) throws -> URLRequest {
        let query = queryItems.reduce(into: [String: [String]]()) {
            $0[$1.name, default: []].append($1.value ?? "")
        }
        let pathData = try JSONEncoder().encode(path)
        let queryData = try JSONEncoder().encode(query)
        let target = try bindingResult {
            LifeCoreMobileBuildServerOperation(baseURL.absoluteString, operationID, pathData, queryData, $0)
        }
        guard let url = URL(string: target.target()) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpMethod = target.method()
        return request
    }

    public static func send(
        _ request: URLRequest, session: URLSession, followsRedirects: Bool = true, responseHeader: String? = nil
    ) async throws -> ClientCoreHTTPResponse {
        guard let url = request.url else { throw URLError(.badURL) }
        let headers = (request.allHTTPHeaderFields ?? [:]).mapValues { [$0] }
        let data = try JSONEncoder().encode(headers)
        return try await NativeConnection.run(
            session: session, followsRedirects: followsRedirects,
            acceptsCookies: request.httpShouldHandleCookies, cachePolicy: request.cachePolicy
        ) { call in
            let response = try bindingResult {
                LifeCoreMobileNativeCallServerRequest(
                    call, request.httpMethod ?? "GET", url.absoluteString, data, request.httpBody, $0
                )
            }
            let headerValue: String? = responseHeader.flatMap { name in
                guard let data = response.headers(),
                      let fields = try? JSONDecoder().decode([String: [String]].self, from: data) else { return nil }
                let matching = fields.filter { $0.key.caseInsensitiveCompare(name) == .orderedSame }.flatMap(\.value)
                return matching.count == 1 ? matching[0] : nil
            }
            return ClientCoreHTTPResponse(statusCode: response.status(), body: response.body() ?? Data(), headerValue: headerValue)
        }
    }

    public static func exchangeAuthorizationCode(
        baseURL: URL, session: URLSession, clientID: String, redirectURI: String, code: String, verifier: String
    ) async throws -> ClientCoreHTTPResponse {
        try await sendOAuth(session: session) { call, error in
            LifeCoreMobileNativeCallServerOAuthCode(
                call, baseURL.absoluteString, clientID, redirectURI, code, verifier, error
            )
        }
    }

    public static func refreshOAuthToken(
        baseURL: URL, session: URLSession, clientID: String, refreshToken: String
    ) async throws -> ClientCoreHTTPResponse {
        try await sendOAuth(session: session) { call, error in
            LifeCoreMobileNativeCallServerOAuthRefresh(call, baseURL.absoluteString, clientID, refreshToken, error)
        }
    }

    private static func sendOAuth(
        session: URLSession,
        _ operation: @escaping @Sendable
            (LifeCoreMobileNativeCall, AutoreleasingUnsafeMutablePointer<NSError?>) -> LifeCoreMobileNativeResponse?
    ) async throws -> ClientCoreHTTPResponse {
        try await NativeConnection.run(session: session) { call in
            let response = try bindingResult { operation(call, $0) }
            return ClientCoreHTTPResponse(statusCode: response.status(), body: response.body() ?? Data(), headerValue: nil)
        }
    }

    public static func bearerAuthorization(_ accessToken: String) -> String {
        LifeCoreMobileServerBearerAuthorization(accessToken)
    }

    public static func authorizationRetry(
        statusCode: Int, canRetry: Bool, hasRefreshToken: Bool, tokenUnchanged: Bool
    ) -> (retry: Bool, refresh: Bool) {
        let plan = LifeCoreMobileServerAuthorizationRetry(statusCode, canRetry, hasRefreshToken, tokenUnchanged)
        return (plan?.retry() ?? false, plan?.refresh() ?? false)
    }

    public static func isRejectedOAuthGrant(_ response: ClientCoreHTTPResponse) -> Bool {
        LifeCoreMobileServerOAuthGrantRejected(response.statusCode, response.body)
    }

    public static func attachmentAllowed(baseURL: URL, targetURL: URL, method: String) -> Bool {
        LifeCoreMobileServerAttachmentAllowed(baseURL.absoluteString, targetURL.absoluteString, method)
    }

    public static func uploadReservationTarget(
        baseURL: URL, raw: String, key: String, size: Int, maxSize: Int, quota: Int, used: Int
    ) throws -> URL {
        let target: LifeCoreMobileNativeUploadTarget
        do {
            target = try bindingResult {
                LifeCoreMobileServerUploadTarget(
                    baseURL.absoluteString, raw, key, Int64(size), Int64(maxSize), Int64(quota), Int64(used), $0
                )
            }
        } catch {
            throw ClientCoreAttachmentError.invalidReservation
        }
        guard !target.invalidAttachmentTarget() else { throw ClientCoreAttachmentError.invalidTarget }
        guard let url = URL(string: target.value()) else { throw ClientCoreAttachmentError.invalidReservation }
        return url
    }

    public static func oauthVerifier() throws -> String {
        try bindingResult { LifeCoreMobileServerOAuthVerifier($0) }
    }

    public static func oauthChallenge(for verifier: String) -> String {
        LifeCoreMobileServerOAuthChallenge(verifier)
    }

    public static func oauthAuthorizationURL(
        baseURL: URL, clientID: String, redirectURI: String, state: String, challenge: String, scope: String
    ) throws -> URL {
        let target = try bindingResult {
            LifeCoreMobileServerOAuthAuthorize(baseURL.absoluteString, clientID, redirectURI, state, challenge, scope, $0)
        }
        guard let url = URL(string: target) else { throw URLError(.badURL) }
        return url
    }

    public static func oauthCode(from callback: URL, redirectURI: String, expectedState: String) throws -> String {
        try bindingResult {
            LifeCoreMobileServerOAuthCallback(callback.absoluteString, redirectURI, expectedState, $0)
        }
    }
}

public struct ClientCoreSchool: Sendable {
    private let session: URLSession

    public init(session: URLSession) {
        self.session = session
    }

    public func establishAASSession() async throws -> Bool {
        try await run { school in
            try bindingResult { LifeCoreMobileNativeSchoolEstablishAASSession(school, $0) }.established()
        }
    }

    public func fetchStudentID() async throws -> String {
        try await run { school in
            var error: NSError?
            let value = LifeCoreMobileNativeSchoolFetchStudentID(school, &error)
            if let error { throw error }
            return value
        }
    }

    public func fetchCourseTable(semesterID: Int, studentID: String) async throws -> Data {
        try await run { school in
            try bindingResult { LifeCoreMobileNativeSchoolFetchCourseTable(school, Int64(semesterID), studentID, $0) }
        }
    }

    public func fetchExamTable() async throws -> Data {
        try await run { school in try bindingResult { LifeCoreMobileNativeSchoolFetchExamTable(school, $0) } }
    }

    public func fetchScoreList(trainTypeID: Int) async throws -> Data {
        try await run { school in
            try bindingResult { LifeCoreMobileNativeSchoolFetchScoreList(school, Int64(trainTypeID), $0) }
        }
    }

    public func fetchScheduleTable(semesterID: String, studentID: String) async throws -> Data {
        try await run { school in
            try bindingResult { LifeCoreMobileNativeSchoolFetchScheduleTable(school, semesterID, studentID, $0) }
        }
    }

    public func establishBlackboardSession() async throws -> Bool {
        try await run { school in
            try bindingResult { LifeCoreMobileNativeSchoolEstablishBlackboardSession(school, $0) }.established()
        }
    }

    public func fetchBlackboardEvents() async throws -> Data {
        try await run { school in try bindingResult { LifeCoreMobileNativeSchoolFetchBlackboardEvents(school, $0) } }
    }

    public func establishGraduateAppSession() async throws {
        try await run { school in
            var error: NSError?
            guard LifeCoreMobileNativeSchoolEstablishGraduateAppSession(school, &error) else {
                throw error ?? URLError(.badServerResponse) as NSError
            }
        }
    }

    public func fetchGraduateAppCourses() async throws -> Data {
        try await run { school in
            try bindingResult { LifeCoreMobileNativeSchoolFetchGraduateAppCourses(school, $0) }
        }
    }

    public func fetchStaticSemesters(baseURL: URL) async throws -> Data {
        try await run { school in
            try bindingResult { LifeCoreMobileNativeSchoolFetchStaticSemesters(school, baseURL.absoluteString, $0) }
        }
    }

    public func fetchStaticBus(baseURL: URL) async throws -> Data {
        try await run { school in
            try bindingResult { LifeCoreMobileNativeSchoolFetchStaticBus(school, baseURL.absoluteString, $0) }
        }
    }

    public func fetchStaticCourseList(baseURL: URL, semesterID: String) async throws -> Data {
        try await run { school in
            try bindingResult {
                LifeCoreMobileNativeSchoolFetchStaticCourseList(school, baseURL.absoluteString, semesterID, $0)
            }
        }
    }

    public func fetchStaticCourse(baseURL: URL, semesterID: String, courseID: Int) async throws -> Data {
        try await run { school in
            try bindingResult {
                LifeCoreMobileNativeSchoolFetchStaticCourse(
                    school, baseURL.absoluteString, semesterID, Int64(courseID), $0
                )
            }
        }
    }

    public func fetchGraduateCourseIDs(baseURL: URL, semesterID: String) async throws -> [Int] {
        try await run { school in
            let ids = try bindingResult {
                LifeCoreMobileNativeSchoolFetchGraduateCourseIDs(school, baseURL.absoluteString, semesterID, $0)
            }
            return (0..<ids.count()).map { Int(ids.at($0)) }
        }
    }

    public func fetchCatalogSemesters(baseURL: URL) async throws -> Data {
        try await run { school in
            try bindingResult { LifeCoreMobileNativeSchoolFetchCatalogSemesters(school, baseURL.absoluteString, $0) }
        }
    }

    public func fetchCatalogLessons(baseURL: URL, semesterID: Int) async throws -> Data {
        try await run { school in
            try bindingResult {
                LifeCoreMobileNativeSchoolFetchCatalogLessons(school, baseURL.absoluteString, Int64(semesterID), $0)
            }
        }
    }

    public func fetchCatalogExams(baseURL: URL, semesterID: Int) async throws -> Data {
        try await run { school in
            try bindingResult {
                LifeCoreMobileNativeSchoolFetchCatalogExams(school, baseURL.absoluteString, Int64(semesterID), $0)
            }
        }
    }

    private func run<T: Sendable>(_ operation: @escaping @Sendable (LifeCoreMobileNativeSchool) throws -> T) async throws -> T {
        try await NativeConnection.run(session: session) { call in
            guard let school = call.school() else { throw URLError(.unknown) }
            return try operation(school)
        }
    }
}

private func bindingResult<T>(_ operation: (AutoreleasingUnsafeMutablePointer<NSError?>) -> T?) throws -> T {
    var error: NSError?
    let result = operation(&error)
    if let error { throw error }
    guard let result else { throw URLError(.badServerResponse) }
    return result
}

private final class NativeConnection: @unchecked Sendable {
    let call: LifeCoreMobileNativeCall
    let transport: SessionTransport

    init?(session: URLSession, followsRedirects: Bool, acceptsCookies: Bool, cachePolicy: URLRequest.CachePolicy) {
        transport = SessionTransport(session: session, followsRedirects: followsRedirects,
                                     acceptsCookies: acceptsCookies, cachePolicy: cachePolicy)
        guard let call = LifeCoreMobileNewNativeCall(transport) else { return nil }
        self.call = call
    }

    static func run<T: Sendable>(
        session: URLSession, followsRedirects: Bool = true,
        acceptsCookies: Bool = true, cachePolicy: URLRequest.CachePolicy = .useProtocolCachePolicy,
        _ operation: @escaping @Sendable (LifeCoreMobileNativeCall) throws -> T
    ) async throws -> T {
        guard let connection = NativeConnection(session: session, followsRedirects: followsRedirects,
                                                acceptsCookies: acceptsCookies, cachePolicy: cachePolicy)
        else { throw URLError(.unknown) }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let result: Result<T, Error> = await withCheckedContinuation { continuation in
                // The synchronous Go call waits on native URLSession callbacks.
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        continuation.resume(returning: .success(try operation(connection.call)))
                    } catch {
                        // Go receives a readable transport error. Native callers
                        // retain the URLSession error's domain and code.
                        continuation.resume(returning: .failure(connection.transport.error ?? error))
                    }
                }
            }
            try Task.checkCancellation()
            return try result.get()
        } onCancel: {
            connection.call.cancel()
            connection.transport.cancel()
        }
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private final class SessionTransport: NSObject, LifeCoreMobileNativeTransportProtocol, @unchecked Sendable {
    private let session: URLSession
    private let delegate: URLSessionTaskDelegate?
    private let acceptsCookies: Bool
    private let cachePolicy: URLRequest.CachePolicy
    private let lock = NSLock()
    private var cancelled = false
    private var activeTask: URLSessionDataTask?
    private var lastError: Error?

    init(session: URLSession, followsRedirects: Bool, acceptsCookies: Bool, cachePolicy: URLRequest.CachePolicy) {
        self.session = session
        delegate = followsRedirects ? nil : NoRedirects()
        self.acceptsCookies = acceptsCookies
        self.cachePolicy = cachePolicy
    }

    func cancel() {
        lock.withLock {
            cancelled = true
            activeTask?.cancel()
        }
    }

    var error: Error? { lock.withLock { lastError } }

    func send(_ value: LifeCoreMobileNativeRequest?) -> LifeCoreMobileNativeResponse? {
        lock.withLock { lastError = nil }
        guard let value, let url = URL(string: value.target()) else {
            return LifeCoreMobileNewNativeFailure(URLError(.badURL).localizedDescription)
        }
        var request = URLRequest(url: url, cachePolicy: cachePolicy)
        request.httpMethod = value.method()
        request.httpBody = value.body()
        request.httpShouldHandleCookies = acceptsCookies
        do {
            if let data = value.headers() {
                let headers = try JSONDecoder().decode([String: [String]]?.self, from: data) ?? [:]
                for (name, values) in headers {
                    for headerValue in values {
                        request.addValue(headerValue, forHTTPHeaderField: name)
                    }
                }
            }
        } catch {
            return LifeCoreMobileNewNativeFailure(error.localizedDescription)
        }

        let result = TransferResult()
        let task = session.dataTask(with: request) { data, response, error in
            defer { result.ready.signal() }
            if let error {
                result.error = error
                result.response = LifeCoreMobileNewNativeFailure(error.localizedDescription)
            } else if let response = response as? HTTPURLResponse, let finalURL = response.url {
                var headers: [String: [String]] = [:]
                for (key, value) in response.allHeaderFields {
                    if let name = key as? String {
                        headers[name] = [String(describing: value)]
                    }
                }
                result.response = LifeCoreMobileNewNativeResponse(
                    response.statusCode, finalURL.absoluteString, try? JSONEncoder().encode(headers), data
                )
            } else {
                let error = URLError(.badServerResponse)
                result.error = error
                result.response = LifeCoreMobileNewNativeFailure(error.localizedDescription)
            }
        }
        if let delegate { task.delegate = delegate }
        let started = lock.withLock {
            guard !cancelled else { return false }
            activeTask = task
            task.resume()
            return true
        }
        guard started else {
            task.cancel()
            return LifeCoreMobileNewNativeFailure(URLError(.cancelled).localizedDescription)
        }
        result.ready.wait()
        lock.withLock {
            activeTask = nil
            lastError = result.error
        }
        return result.response
    }
}

private final class TransferResult: @unchecked Sendable {
    // The URLSession callback writes once and signals before the Go caller reads.
    let ready = DispatchSemaphore(value: 0)
    var response: LifeCoreMobileNativeResponse?
    var error: Error?
}
