import Foundation

/// The author's key for one service. It belongs to that address and is never sent to another.
///
/// It can't be printed, and it can't be written into a file by mistake: it is not `Codable`, and whatever shows a value
/// shows "a key".
public struct ServiceKey: Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let address: ServiceAddress
    /// Only for the keychain and for the helper.
    public let secret: String

    /// - Returns: nil for what can't be a key: nothing, or something with spaces or line breaks inside.
    public init?(_ text: String, for address: ServiceAddress) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // It becomes one line of a request, where anything else could write lines of its own.
        guard !text.isEmpty, text.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else { return nil }
        (self.secret, self.address) = (text, address)
    }

    public var description: String { "a key" }
    public var debugDescription: String { "a key" }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
