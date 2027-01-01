import Foundation
import OnlineModels
import Synchronization

/// How a request reaches a service. Tests have an invented one.
public protocol Transport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// The real one, and the only place in the whole app that opens a connection.
public final class NetworkTransport: Transport {
    /// A model may think for minutes before the first word comes back.
    static let patience: TimeInterval = 600
    /// In bytes. The longest list of models is a tenth of it. What is longer isn't read to its end.
    static let longest = 16_000_000

    private let configuration: URLSessionConfiguration

    public convenience init() { self.init(.ephemeral) }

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

    /// What goes to a program on this Mac goes there directly. Set up in System Settings, a proxy would get it first.
    func configuration(for request: URLRequest) throws -> URLSessionConfiguration {
        if request.url?.scheme == "https" { return configuration }
        guard request.url?.scheme == "http", request.url?.host() == ServiceAddress.thisMac else { throw URLError(.unsupportedURL) }
        let direct = configuration.copy() as! URLSessionConfiguration
        direct.connectionProxyDictionary = [:]
        return direct
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        // One session for one question: nothing carries over to the next.
        let watch = Watch(), session = URLSession(configuration: try configuration(for: request), delegate: watch, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > Self.longest { throw URLError(.dataLengthExceedsMaximum) }
            }
            return (data, response)
        } catch let error as URLError {
            // macOS can try a second time by itself. If that one finds no network, the first may still have arrived.
            throw NoAnswer(reaching: error).fate == .stayed && watch.hasSentAnything ? URLError(.networkConnectionLost) : error
        }
    }

    /// Looks after one request.
    private final class Watch: NSObject, URLSessionTaskDelegate {
        private let hasSent = Mutex(false)
        var hasSentAnything: Bool { hasSent.withLock { $0 } }

        func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytes: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
            hasSent.withLock { $0 = true }
        }

        /// Sent on to another address, it would take the words and maybe the key along. The author said yes to this one only.
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
        ) async -> URLRequest? { nil }
    }
}
