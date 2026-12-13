import Foundation
import XCTest

/// URLSession may expose a captured request body as a single-use stream.
enum RequestBody {
    static func data(_ request: URLRequest, file: StaticString = #filePath, line: UInt = #line) throws -> Data {
        if let body = request.httpBody { return body }
        let stream = try XCTUnwrap(request.httpBodyStream, "Expected a request body", file: file, line: line)
        stream.open()
        defer { stream.close() }

        var body = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count >= 0 else { throw stream.streamError ?? CocoaError(.fileReadUnknown) }
            guard count > 0 else { return body }
            body.append(buffer, count: count)
        }
    }

    static func json(_ request: URLRequest, file: StaticString = #filePath, line: UInt = #line) throws -> [String: Any] {
        let body = try data(request, file: file, line: line)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any], file: file, line: line)
    }
}
