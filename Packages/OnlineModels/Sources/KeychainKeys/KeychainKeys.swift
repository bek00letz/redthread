import Foundation
import OnlineClient
import OnlineModels
import Security

/// The author's keys in the Mac's keychain, one entry for each service.
///
/// macOS lets a build read only what a build of the same signature kept, and asks the author otherwise. So each signature has
/// entries of its own, and one build never writes over the key of another or takes it away. If only another one has a key,
/// that is said (`ofAnotherBuild`).
///
/// No test runs this, and none may: macOS could ask whoever runs it for a password. It is tried by hand, with a signed build.
public actor KeychainKeys: KeyStore {
    /// What the entries belong to. A build for testing has its own.
    private let owner: String
    private let signature: String
    private var service: String { "\(owner) \(signature)" }

    /// - Parameter owner: the app's identifier.
    public init(owner: String) { (self.owner, signature) = (owner, Self.signature) }

    /// Who signed this build: the same after every update with a certificate, and another one for each build without.
    private static var signature: String {
        var me: SecCode?, onDisk: SecStaticCode?, found: CFDictionary?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &onDisk) == errSecSuccess, let onDisk,
              SecCodeCopySigningInformation(onDisk, SecCSFlags(rawValue: kSecCSSigningInformation), &found) == errSecSuccess,
              let about = found as? [CFString: Any] else { return "unsigned" }
        if let team = about[kSecCodeInfoTeamIdentifier] as? String { return team }
        return (about[kSecCodeInfoUnique] as? Data)?.map { String(format: "%02x", $0) }.joined() ?? "unsigned"
    }

    /// Whether another build has a key for this address. It only looks at what the entries are called, which macOS allows
    /// everybody without a question.
    private func isWithAnotherBuild(_ address: ServiceAddress) -> Bool {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrAccount: address.description, kSecMatchLimit: kSecMatchLimitAll, kSecReturnAttributes: true,
        ]
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess else { return false }
        return (found as? [[CFString: Any]] ?? []).contains { ($0[kSecAttrService] as? String).map { $0.hasPrefix(owner + " ") && $0 != service } ?? false }
    }

    public func key(for address: ServiceAddress) throws(KeyProblem) -> ServiceKey? {
        var query = entry(address)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound {
            if isWithAnotherBuild(address) { throw .ofAnotherBuild }
            return nil
        }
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
        // That one isn't ours to delete, and the author should know that it is there.
        if isWithAnotherBuild(address) { throw .ofAnotherBuild }
    }

    /// It stays on this Mac and goes to no other through iCloud.
    private func entry(_ address: ServiceAddress) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: address.description, kSecAttrSynchronizable: false]
    }

    private func check(_ status: OSStatus) throws(KeyProblem) {
        switch status {
        case errSecSuccess: return
        case errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed: throw .notAllowed
        default: throw .failed(status)
        }
    }
}
