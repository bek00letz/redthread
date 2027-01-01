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

    /// The yes isn't asked for what stays here, so it has to stay here.
    @Test func whatIsForThisMacStaysOnIt() async throws {
        let transport = transport()
        let (_, response) = try await transport.send(URLRequest(url: URL(string: "http://127.0.0.1:11434/moved")!))
        #expect(response.statusCode == 307)
        #expect(Catch.seen.withLock { $0.map { $0.url?.host() } } == ["127.0.0.1"])
        for other in ["http://localhost:11434/", "http://127.0.0.1.example.com/", "http://192.168.1.20:11434/", "ftp://127.0.0.1/"] {
            await #expect(throws: URLError.self) { try await transport.send(URLRequest(url: URL(string: other)!)) }
        }
        #expect(Catch.seen.withLock { $0.count } == 1)
    }

    /// A proxy for everything would get it first, and could be anywhere.
    @Test func noProxyGetsWhatIsForThisMac() throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = ["HTTPEnable": 1, "HTTPProxy": "proxy.example", "HTTPPort": 8080]
        let transport = NetworkTransport(configuration)
        func proxy(_ url: String) throws -> [AnyHashable: Any]? { try transport.configuration(for: URLRequest(url: URL(string: url)!)).connectionProxyDictionary }
        #expect(try proxy("http://127.0.0.1:11434/api/chat")?.isEmpty == true)
        #expect(try proxy("https://service.example/")?.count == 3, "Whoever needs one to get online keeps it")
    }

    @Test func nothingIsRemembered() async throws {
        let transport = transport(), request = URLRequest(url: URL(string: "https://service.example/")!)
        for _ in 0..<2 { #expect(try await transport.send(request).0 == Data("Hello".utf8)) }
        #expect(Catch.seen.withLock { $0.map { $0.value(forHTTPHeaderField: "Cookie") } } == [nil, nil])
    }
}
