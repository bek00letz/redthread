import Foundation
import OnlineClient
import OnlineModels
import Security

/// The author's keys in the Mac's keychain, one entry for each service.
///
/// No test runs this, and none may: macOS could ask whoever runs it for a password. It is tried by hand, with a signed build.
public actor KeychainKeys: KeyStore {
    /// What the entries belong to. A build for testing has its own.
    private let owner: String

    /// - Parameter owner: the app's identifier.
    public init(owner: String) { self.owner = owner }

    public func key(for address: ServiceAddress) throws(KeyProblem) -> ServiceKey? {
        var query = entry(address)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return (found as? Data).flatMap { String(data: $0, encoding: .utf8) }.flatMap { ServiceKey($0, for: address) }
    }

    public func keep(_ key: ServiceKey) throws(KeyProblem) {
        let secret = Data(key.secret.utf8)
        // Changed in place, so that a failure leaves the older one as it was.
        let changed = SecItemUpdate(entry(key.address) as CFDictionary, [kSecValueData: secret] as CFDictionary)
        guard changed == errSecItemNotFound else { return try check(changed) }
        var new = entry(key.address)
        new[kSecValueData] = secret
        // What the author sees in Apple's own list.
        new[kSecAttrLabel] = "\(ProcessInfo.processInfo.processName): \(key.address.url.host() ?? key.address.description)"
        try check(SecItemAdd(new as CFDictionary, nil))
    }

    public func forget(_ address: ServiceAddress) throws(KeyProblem) {
        let status = SecItemDelete(entry(address) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    /// It stays on this Mac and goes to no other through iCloud.
    private func entry(_ address: ServiceAddress) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: owner, kSecAttrAccount: address.description, kSecAttrSynchronizable: false]
    }

    private func check(_ status: OSStatus) throws(KeyProblem) {
        switch status {
        case errSecSuccess: return
        case errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed: throw .notAllowed
        default: throw .failed(status)
        }
    }
}
