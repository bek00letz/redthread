import Darwin
import EngineLibrary
import EngineTransport
import Foundation
import Synchronization

/// Puts the engine library behind the service's interface.
///
/// A crash inside the library ends this process and nothing else. The system
/// starts a new one when the app next asks for something.
public final class EngineServiceHost: NSObject, NSXPCListenerDelegate, EngineServiceProtocol, Sendable {
    /// How long cancelled work may take to stop by itself. The library can
    /// only stop between steps, and no step on a whole novel should come near
    /// this. Work still running after it is stuck, and a thread cannot be
    /// stopped from outside, so the process ends instead.
    private static let grace: DispatchTimeInterval = .seconds(10)

    private let running = Mutex<Set<String>>([])
    private let work = DispatchQueue(label: "engine.work", qos: .utility, attributes: .concurrent)
    private let watchdog = DispatchQueue(label: "engine.watchdog", qos: .userInitiated)

    public func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: (any EngineServiceProtocol).self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    public func call(_ request: Data, id: String, reply: @escaping @Sendable (Data) -> Void) {
        // Noted before the work is queued, so a cancel that follows finds it.
        _ = running.withLock { $0.insert(id) }
        work.async {
            let response = Self.run(request)
            _ = self.running.withLock { $0.remove(id) }
            reply(response)
        }
    }

    public func cancel(_ id: String) {
        id.withCString { engine_cancel(UnsafeMutablePointer(mutating: $0)) }
        watchdog.asyncAfter(deadline: .now() + Self.grace) {
            if self.running.withLock({ $0.contains(id) }) { _exit(EXIT_FAILURE) }
        }
    }

    public func status(reply: @escaping @Sendable (Data) -> Void) {
        // An empty reply is read as "unavailable".
        reply(Self.status().flatMap { try? JSONEncoder().encode($0) } ?? Data())
    }

    private static func run(_ request: Data) -> Data {
        var length = 0
        let response = request.withUnsafeBytes { bytes in
            engine_call(UnsafeMutableRawPointer(mutating: bytes.baseAddress), bytes.count, &length)
        }
        guard let response else { return Data() }
        return Data(bytesNoCopy: response, count: length, deallocator: .custom { pointer, _ in engine_free(pointer) })
    }

    private static func status() -> ServiceStatus? {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        guard result == 0 else { return nil }
        return ServiceStatus(
            processID: getpid(),
            footprintBytes: usage.ri_phys_footprint,
            peakFootprintBytes: usage.ri_lifetime_max_phys_footprint)
    }
}
