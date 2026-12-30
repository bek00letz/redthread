import EngineTransport
import Foundation

/// A way to reach an engine. The app uses ``XPCEngineConnection``; tests use a
/// stand-in, and a later iPad version can call the library directly.
public protocol EngineConnection: Sendable {
    /// Sends one request and waits for its response, however long that takes.
    /// Throws ``EngineConnectionError`` when no response will come.
    func send(_ request: Data, id: String) async throws -> Data
    /// Asks for a request to stop. Safe at any time.
    func cancel(_ id: String)
    func status() async throws -> ServiceStatus
}

public enum EngineConnectionError: Error, Equatable, Sendable {
    /// The service stopped before it answered. The next request starts it again.
    case interrupted
    /// The service cannot be started.
    case unavailable
}

/// Reaches the engine in its own process.
///
/// The system starts the service on the first request and again after a crash.
public final class XPCEngineConnection: EngineConnection, @unchecked Sendable {
    private let serviceName: String
    private let lock = NSLock()
    /// Guarded by `lock`.
    private var connection: NSXPCConnection?

    /// - Parameter serviceName: The service's bundle identifier, which the app
    ///   reads from its own configuration.
    public init(serviceName: String) {
        self.serviceName = serviceName
    }

    /// The Info.plist key under which an app names its engine service. The
    /// build fills it in, so no source file holds a product's identifier.
    public static let serviceNameKey = "EngineServiceName"

    /// Uses the service named in the app's own Info.plist.
    public convenience init?(bundle: Bundle = .main, key: String = XPCEngineConnection.serviceNameKey) {
        guard let name = bundle.object(forInfoDictionaryKey: key) as? String, !name.isEmpty else { return nil }
        self.init(serviceName: name)
    }

    deinit {
        connection?.invalidate()
    }

    public func send(_ request: Data, id: String) async throws -> Data {
        try await reply { service, finish in
            service.call(request, id: id) { finish($0) }
        }
    }

    public func cancel(_ id: String) {
        let service = current().remoteObjectProxyWithErrorHandler { _ in
            // A service that is gone has nothing left to cancel.
        }
        (service as? any EngineServiceProtocol)?.cancel(id)
    }

    public func status() async throws -> ServiceStatus {
        let data = try await reply { service, finish in
            service.status { finish($0) }
        }
        guard let status = try? JSONDecoder().decode(ServiceStatus.self, from: data) else {
            throw EngineConnectionError.unavailable
        }
        return status
    }

    private func reply(
        _ ask: (any EngineServiceProtocol, @escaping @Sendable (Data) -> Void) -> Void
    ) async throws -> Data {
        let outcome = Outcome<Data>()
        let proxy = current().remoteObjectProxyWithErrorHandler { error in
            outcome.finish(.failure(Self.meaning(of: error)))
        }
        guard let service = proxy as? any EngineServiceProtocol else {
            throw EngineConnectionError.unavailable
        }
        ask(service) { outcome.finish(.success($0)) }
        return try await outcome.value()
    }

    private func current() -> NSXPCConnection {
        lock.withLock {
            if let connection { return connection }
            let new = NSXPCConnection(serviceName: serviceName)
            new.remoteObjectInterface = NSXPCInterface(with: (any EngineServiceProtocol).self)
            // An interrupted connection starts the service again by itself. An
            // invalid one never works again, so the next request makes another.
            let this = ObjectIdentifier(new)
            new.invalidationHandler = { [weak self] in self?.forget(this) }
            new.resume()
            connection = new
            return new
        }
    }

    private func forget(_ old: ObjectIdentifier) {
        lock.withLock {
            if let connection, ObjectIdentifier(connection) == old { self.connection = nil }
        }
    }

    private static func meaning(of error: any Error) -> EngineConnectionError {
        let error = error as NSError
        let interrupted = error.domain == NSCocoaErrorDomain && error.code == NSXPCConnectionInterrupted
        return interrupted ? .interrupted : .unavailable
    }
}
