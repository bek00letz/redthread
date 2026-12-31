import OnlineModels

/// Where the author's keys are kept: one for each service. The real one is the Mac's keychain. Tests have an invented one.
public protocol KeyStore: Sendable {
    /// Nil if there is none.
    func key(for address: ServiceAddress) async throws(KeyProblem) -> ServiceKey?
    /// Takes the place of an older one.
    func keep(_ key: ServiceKey) async throws(KeyProblem)
    func forget(_ address: ServiceAddress) async throws(KeyProblem)
}

/// Why the keychain didn't do it. It never says anything about the key.
public enum KeyProblem: Error, Hashable, Sendable {
    /// The author, or this Mac, didn't allow it.
    case notAllowed
    /// This build has none, and another build of the app does.
    case ofAnotherBuild
    /// The number macOS gave.
    case failed(Int32)
}
