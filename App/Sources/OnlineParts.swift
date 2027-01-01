import AppKit
import AppleLanguageModel
import Foundation
import KeychainKeys
import ModelPages
import OnlineClient
import OnlineModels

/// The models of the app, for all open books together. The one place where the pages about them meet the real helper and the
/// real keychain. Neither is touched before the author has added a model.
enum OnlineParts {
    /// Whether the app helps with words that are selected. Everything about it is there, in Settings as well, or nothing is.
    static var offersWording: Bool {
        #if DEBUG
        if Rehearsal.wantsModels { return true }
        #endif
        return false
    }

    static let models: Models = {
        #if DEBUG
        if Rehearsal.folderName != nil { return rehearsed }
        #endif
        return Models(helper: HelperConnection(to: Product.onlineHelper), keys: KeychainKeys(owner: Bundle.main.bundleIdentifier ?? Product.onlineHelper), apple: .apple, programs: programs, offersWording: offersWording)
    }()

    /// Others on this Mac that have models. One is only opened when the author presses a button that says so.
    private static let programs = Programs(
        isThere: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.identifier) != nil },
        open: { program in
            guard let place = NSWorkspace.shared.urlForApplication(withBundleIdentifier: program.identifier) else { return false }
            return (try? await NSWorkspace.shared.openApplication(at: place, configuration: NSWorkspace.OpenConfiguration())) != nil
        }
    )

    #if DEBUG
    /// A rehearsal has no helper, no keys and no choices from another time, so it finds the same on every Mac.
    private static var rehearsed: Models {
        let name = "\(Bundle.main.bundleIdentifier ?? "").rehearsal", defaults = UserDefaults(suiteName: name)
        defaults?.removePersistentDomain(forName: name)
        if Rehearsal.wantsModels {
            Rehearsal.note(RehearsedService.mark)
            return Models(
                helper: RehearsedService(), keys: RehearsedKeys(), apple: Rehearsal.model,
                programs: Programs(memory: 16 << 30, start: .zero, isThere: { _ in true }, open: { _ in true }), defaults: defaults ?? .standard, offersWording: offersWording
            )
        }
        return Models(helper: NoHelper(), keys: NoKeys(), apple: Rehearsal.model, defaults: defaults ?? .standard)
    }

    private struct NoHelper: OnlineHelping {
        func send(_ request: OnlineRequest) async throws(CancellationError) -> OnlineReply { .problem(.noHelper) }
    }

    private actor NoKeys: KeyStore {
        func key(for address: ServiceAddress) throws(KeyProblem) -> ServiceKey? { nil }
        func keep(_ key: ServiceKey) throws(KeyProblem) { throw .notAllowed }
        func forget(_ address: ServiceAddress) throws(KeyProblem) {}
    }
    #endif
}
