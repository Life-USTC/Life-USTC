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
        let stream = InterruptedStream(data: Data())
        request.httpBodyStream = stream
        XCTAssertThrowsError(try RequestBody.data(request)) { error in
            XCTAssertEqual((error as? URLError)?.code, .networkConnectionLost)
        }
        XCTAssertEqual(stream.bytesRead, 1)
        XCTAssertEqual(stream.streamStatus, .closed)
    }
}

private final class InterruptedStream: InputStream {
    // Darwin's InputStream is abstract when subclassed, including open and close.
    private var status = Stream.Status.notOpen
    private(set) var bytesRead = 0

    override func open() { status = .open }
    override func close() { status = .closed }
    override var streamStatus: Stream.Status { status }
    override var hasBytesAvailable: Bool { status == .open }
    override var streamError: Error? { status == .error ? URLError(.networkConnectionLost) : nil }

    override func read(_ buffer: UnsafeMutablePointer<UInt8>, maxLength len: Int) -> Int {
        guard status == .open, len > 0, bytesRead == 0 else {
            status = .error
            return -1
        }
        buffer[0] = 1
        bytesRead += 1
        return 1
    }
}
