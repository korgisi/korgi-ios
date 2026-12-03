import Foundation
import os

final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let sessionHeaderKey = "X-Korgi-Mock-Session-ID"
    private static let handlersLock = OSAllocatedUnfairLock<[String: Handler]>(initialState: [:])

    static func makeSession(handler: @escaping Handler) -> URLSession {
        let id = UUID().uuidString
        handlersLock.withLock { $0[id] = handler }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        config.httpAdditionalHeaders = [sessionHeaderKey: id]
        return URLSession(configuration: config)
    }

    static func setHandler(_ handler: Handler?, for session: URLSession) {
        guard let id = session.configuration.httpAdditionalHeaders?[sessionHeaderKey] as? String else {
            return
        }
        handlersLock.withLock { $0[id] = handler }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let handler: Handler?
        if let id = request.value(forHTTPHeaderField: Self.sessionHeaderKey) {
            handler = Self.handlersLock.withLock { $0[id] }
        } else {
            handler = nil
        }

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
