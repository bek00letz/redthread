import Foundation
import OnlineModels

/// How a request reaches a service. Tests have an invented one.
public protocol Transport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// The real one, and the only place in the whole app that opens a connection.
public final class NetworkTransport: NSObject, Transport, URLSessionTaskDelegate {
    /// A model may think for minutes before the first word comes back.
    static let patience: TimeInterval = 600

    private let configuration: URLSessionConfiguration

    public override convenience init() { self.init(.ephemeral) }

    init(_ configuration: URLSessionConfiguration) {
        // Nothing of a question or an answer stays on the disk, and no service recognises this Mac by a cookie.
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = Self.patience
        configuration.timeoutIntervalForResource = Self.patience
        // Otherwise it would wait in silence for the network to come back.
        configuration.waitsForConnectivity = false
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        self.configuration = configuration
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        // One session for one question: nothing carries over to the next.
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, response)
    }

    /// Sent on to another address, it would take the words and maybe the key along. The author said yes to this one only.
    public func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}
