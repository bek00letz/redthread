import Foundation

/// Where a service answers. Only a secure address counts, and nothing in it but the place.
public struct ServiceAddress: Hashable, Sendable, Codable, CustomStringConvertible {
    public let url: URL

    /// - Parameter text: as somebody types it. "https://" may be left out.
    /// - Returns: nil if it isn't secure, or has a name, a password or a question in it.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace),
              var parts = URLComponents(string: text.contains("://") ? text : "https://" + text),
              parts.scheme?.lowercased() == "https", let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil else { return nil }
        // Two ways to write one place are one place, or a yes to it would be asked for twice.
        (parts.scheme, parts.host) = ("https", host)
        if parts.port == 443 { parts.port = nil }
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        guard let url = parts.url else { return nil }
        self.url = url
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer(), text = try container.decode(String.self)
        guard let address = Self(text) else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a secure address") }
        self = address
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(url.absoluteString)
    }

    public var description: String { url.absoluteString }
}

/// How a service wants to be talked to.
public enum Way: String, Codable, Hashable, Sendable {
    case anthropic
    case openAI = "openai"
    /// Whoever copied OpenAI's first way of talking, and may not know what came to it later.
    case likeOpenAI = "like-openai"
}

/// Somebody who answers questions online. One of the table, or one the author typed in.
public struct Service: Codable, Hashable, Sendable {
    public var name: String
    public var address: ServiceAddress
    public var way: Way
    /// Their pages. Nil where nobody knows them.
    public var keysPage: URL?
    public var creditPage: URL?
    public var limitsPage: URL?
    public var pricesPage: URL?
    public var privacyPage: URL?

    public init(_ name: String, at address: ServiceAddress, way: Way = .likeOpenAI) {
        (self.name, self.address, self.way) = (name, address, way)
    }

    private init(_ name: String, _ address: String, _ way: Way, keys: String, credit: String, limits: String, prices: String, privacy: String) {
        self.init(name, at: ServiceAddress(address)!, way: way)
        (keysPage, creditPage, limitsPage) = (URL(string: keys), URL(string: credit), URL(string: limits))
        (pricesPage, privacyPage) = (URL(string: prices), URL(string: privacy))
    }

    /// How keys begin that belong to one service and to nobody else. Many others copied the plain "sk-", so that alone says nothing.
    private static let keyStarts = [("sk-ant-", 0), ("sk-proj-", 1), ("sk-svcacct-", 1), ("sk-admin-", 1)]

    /// Whose key this certainly is, by how it begins. Nil if nobody can tell.
    public static func owner(ofKey text: String) -> Service? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return keyStarts.first { text.hasPrefix($0.0) }.map { known[$0.1] }
    }

    /// The services the app knows by name. Another one is another row. It comes with an update and never from the internet:
    /// whoever could change it could send books elsewhere.
    public static let known = [
        Service(
            "Anthropic", "https://api.anthropic.com/v1", .anthropic,
            keys: "https://platform.claude.com/keys/api-keys", credit: "https://platform.claude.com/spending/billing",
            limits: "https://platform.claude.com/spending/spend-limits", prices: "https://platform.claude.com/docs/en/about-claude/pricing",
            privacy: "https://privacy.claude.com/en/articles/7996868-is-my-data-used-for-model-training"
        ),
        Service(
            "OpenAI", "https://api.openai.com/v1", .openAI,
            keys: "https://platform.openai.com/settings/organization/api-keys", credit: "https://platform.openai.com/settings/organization/billing",
            limits: "https://platform.openai.com/settings/organization/limits", prices: "https://developers.openai.com/api/docs/pricing",
            privacy: "https://developers.openai.com/api/docs/guides/your-data"
        ),
    ]
}
