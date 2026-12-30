import Foundation

/// The engine's service, as seen across the process boundary.
///
/// Requests and responses are the engine's own versioned JSON, passed through
/// unread. The request ID travels beside the JSON so that a request can be
/// cancelled without parsing it.
@objc public protocol EngineServiceProtocol {
    func call(_ request: Data, id: String, reply: @escaping @Sendable (Data) -> Void)
    func cancel(_ id: String)
    /// Replies with a JSON-encoded ``ServiceStatus``.
    func status(reply: @escaping @Sendable (Data) -> Void)
}

/// How the service process is doing. Safe to log: it holds no text.
public struct ServiceStatus: Codable, Sendable, Equatable {
    /// Changes when the service has been restarted.
    public var processID: Int32
    /// Memory in use now, as Activity Monitor counts it.
    public var footprintBytes: UInt64
    /// The most memory this process has used since it started.
    public var peakFootprintBytes: UInt64

    public init(processID: Int32, footprintBytes: UInt64, peakFootprintBytes: UInt64) {
        self.processID = processID
        self.footprintBytes = footprintBytes
        self.peakFootprintBytes = peakFootprintBytes
    }
}
