import XCTest
@testable import PostureLogic

/// The lunch check's call to the proxy (2026-12-02): one photo out, one probability back. No
/// retries: a missed check is tried again at the next slot.
final class JevLunchClientTests: XCTestCase {

    private let base = URL(string: "https://jev-proxy.example")!
    private let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x01, 0x02])

    private final class StubTransport: JevTransport, @unchecked Sendable {
        let status: Int
        let body: Data
        let fails: Bool
        private(set) var calls: [(url: URL, body: Data)] = []
        init(status: Int = 200, body: String = #"{"eating":0.83}"#, fails: Bool = false) {
            self.status = status
            self.body = Data(body.utf8)
            self.fails = fails
        }
        func post(_ body: Data, to url: URL) async throws -> (Data, Int) {
            calls.append((url, body))
            if fails { throw URLError(.notConnectedToInternet) }
            return (self.body, status)
        }
    }

    func test_postsTheImageToLunch_andReadsEating() async throws {
        let transport = StubTransport()
        let eating = try await JevLunchClient(endpoint: base, transport: transport).isEating(jpeg: jpeg)

        XCTAssertEqual(eating, 0.83, accuracy: 1e-9)
        XCTAssertEqual(transport.calls.count, 1)
        XCTAssertEqual(transport.calls[0].url, URL(string: "https://jev-proxy.example/lunch")!)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: transport.calls[0].body) as? [String: Any])
        XCTAssertEqual(json.keys.sorted(), ["image_base64"])
        XCTAssertEqual(json["image_base64"] as? String, jpeg.base64EncodedString())
        XCTAssertFalse((json["image_base64"] as? String ?? "").hasPrefix("data:"))
    }

    func test_busy_isAnError_withoutARetry() async {
        let transport = StubTransport(status: 429, body: #"{"error":"upstream busy"}"#)
        await assertThrows(JevClientError.busy(afterAttempts: 1), transport)
        XCTAssertEqual(transport.calls.count, 1)
    }

    func test_noKey_isProxyUnconfigured() async {
        await assertThrows(.proxyUnconfigured, StubTransport(status: 503, body: "{}"))
    }

    func test_otherFailures() async {
        await assertThrows(.rejected(status: 400), StubTransport(status: 400, body: "{}"))
        await assertThrows(.rejected(status: 413), StubTransport(status: 413, body: "{}"))
        await assertThrows(.upstream(status: 502), StubTransport(status: 502, body: "{}"))
        await assertThrows(.malformedResponse, StubTransport(body: #"{"posture":"good"}"#))
        await assertThrows(.malformedResponse, StubTransport(body: #"{"eating":1.5}"#))
        await assertThrows(.unreachable, StubTransport(fails: true))
    }

    private func assertThrows(_ expected: JevClientError, _ transport: StubTransport,
                              file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await JevLunchClient(endpoint: base, transport: transport).isEating(jpeg: jpeg)
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? JevClientError, expected, file: file, line: line)
        }
    }
}
