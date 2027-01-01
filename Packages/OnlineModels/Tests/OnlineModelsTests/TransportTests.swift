import Foundation
@testable import OnlineHelper
import Synchronization
import Testing

/// The real transport, with every request caught before it reaches a network.
@Suite(.serialized) struct TransportTests {
    final class Catch: URLProtocol {
        static let seen = Mutex([URLRequest]())

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        override func startLoading() {
            Self.seen.withLock { $0.append(request) }
            let url = request.url!
            if url.path == "/moved" {
                let elsewhere = URL(string: "https://elsewhere.example/")!
                let response = HTTPURLResponse(url: url, statusCode: 307, httpVersion: nil, headerFields: ["Location": elsewhere.absoluteString])!
                client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: elsewhere), redirectResponse: response)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .allowed)
            } else {
                let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Set-Cookie": "who=you", "Cache-Control": "max-age=1000"])!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .allowed)
                client?.urlProtocol(self, didLoad: Data("Hello".utf8))
            }
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    private func transport() -> NetworkTransport {
        Catch.seen.withLock { $0 = [] }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Catch.self]
        return NetworkTransport(configuration)
    }

    @Test func itIsNotSentOnToAnotherAddress() async throws {
        let (_, response) = try await transport().send(URLRequest(url: URL(string: "https://service.example/moved")!))
        #expect(response.statusCode == 307)
        #expect(Catch.seen.withLock { $0.map { $0.url?.host() } } == ["service.example"])
    }

    @Test func nothingIsRemembered() async throws {
        let transport = transport(), request = URLRequest(url: URL(string: "https://service.example/")!)
        for _ in 0..<2 { #expect(try await transport.send(request).0 == Data("Hello".utf8)) }
        #expect(Catch.seen.withLock { $0.map { $0.value(forHTTPHeaderField: "Cookie") } } == [nil, nil])
    }
}
