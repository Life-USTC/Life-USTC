import Foundation
import XCTest

final class RequestBodyTests: XCTestCase {
    func testReadsBufferedJSONAndMultiChunkBinaryStreams() throws {
        var request = URLRequest(url: try XCTUnwrap(URL(string: "https://fixture.example/test")))
        request.httpBody = Data(#"{"title":"课程"}"#.utf8)
        XCTAssertEqual(try RequestBody.json(request)["title"] as? String, "课程")

        let bytes = Data(repeating: 0xFF, count: 8193)
        request.httpBodyStream = InputStream(data: bytes)
        XCTAssertEqual(try RequestBody.data(request), bytes)
    }

    func testStreamFailureDoesNotReturnPartialData() throws {
        var request = URLRequest(url: try XCTUnwrap(URL(string: "https://fixture.example/test")))
        let stream = InterruptedStream(data: Data([1, 2]))
        request.httpBodyStream = stream
        XCTAssertThrowsError(try RequestBody.data(request)) { error in
            XCTAssertEqual((error as? URLError)?.code, .networkConnectionLost)
        }
        XCTAssertEqual(stream.streamStatus, .closed)
    }
}

private final class InterruptedStream: InputStream {
    private var interrupted = false

    override func read(_ buffer: UnsafeMutablePointer<UInt8>, maxLength len: Int) -> Int {
        guard !interrupted else { return -1 }
        interrupted = true
        return super.read(buffer, maxLength: min(len, 1))
    }

    override var streamError: Error? { URLError(.networkConnectionLost) }
}
