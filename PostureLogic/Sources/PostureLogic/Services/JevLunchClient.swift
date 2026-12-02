import Foundation

/// Asks the Jev proxy whether Dave is eating, from one small JPEG (2026-12-02). Posts
/// `{"image_base64": …}` to `<endpoint>/lunch` and reads `{"eating": 0…1}`.
///
/// One attempt, no backoff: the lunch check comes round again in 10 minutes, and a retry would
/// only send the same photo of a moment already passed. The status codes mean what they mean for
/// `JevClient`, so the errors are its errors.
public struct JevLunchClient {
    private let url: URL
    private let transport: JevTransport

    /// `endpoint` is the proxy's base URL.
    public init(endpoint: URL, transport: JevTransport) {
        self.url = endpoint.appendingPathComponent("lunch")
        self.transport = transport
    }

    private struct Answer: Decodable { let eating: Double }

    /// The probability, 0…1, that Dave is eating.
    public func isEating(jpeg: Data) async throws -> Double {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes   // base64 has many; "\/" only adds bytes
        let body = try encoder.encode(["image_base64": jpeg.base64EncodedString()])
        let data: Data
        let status: Int
        do {
            (data, status) = try await transport.post(body, to: url)
        } catch {
            throw JevClientError.unreachable
        }
        switch status {
        case 200:
            guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
                  (0...1).contains(answer.eating) else { throw JevClientError.malformedResponse }
            return answer.eating
        case 429, 529: throw JevClientError.busy(afterAttempts: 1)
        case 400, 413: throw JevClientError.rejected(status: status)
        case 503: throw JevClientError.proxyUnconfigured
        default: throw JevClientError.upstream(status: status)
        }
    }
}
