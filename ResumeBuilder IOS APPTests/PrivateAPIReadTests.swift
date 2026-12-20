import Foundation
import XCTest
@testable import ResumeBuilder_IOS_APP

@MainActor
final class PrivateAPIReadTests: XCTestCase {
    func testAuthenticatedReadsBypassPreviouslyCachedResponses() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PrivateReadURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let client = APIClient(baseURL: URL(string: "https://test.invalid")!, session: session)

        let _: [String: String] = try await client.get(endpoint: .optimizations, token: "test-token")
        let _: [String: String] = try await client.getWithQuery(endpoint: .applications, token: "test-token")
        let _ = try await client.getData(endpoint: .optimizations, token: "test-token")
    }
}

private final class PrivateReadURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard request.cachePolicy == .reloadIgnoringLocalCacheData,
              request.value(forHTTPHeaderField: "Cache-Control") == "no-cache, no-store",
              request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token",
              let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
