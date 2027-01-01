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
    /// A copy as well, with habits of its own.
    case google
}

/// Somebody who answers questions online. One of the table, or one the author typed in.
public struct Service: Hashable, Sendable {
    public var name: String
    public var address: ServiceAddress
    public var way: Way
    /// Their pages. Nil where nobody knows them.
    public var keysPage: URL?
    public var creditPage: URL?
    public var limitsPage: URL?
    public var pricesPage: URL?
    public var privacyPage: URL?
    /// What the app says about it. Nil where nobody knows anything.
    public private(set) var words: Words?

    /// Everything that is said about one service and no other.
    public struct Words: Hashable, Sendable {
        /// What people know its models by.
        public var models: String
        /// What a key costs, for somebody about to make one.
        public var cost: String
        /// Who pays for what a model reads, where the question says how much that is. True for every key somebody can have there.
        public var payment: String
        /// What it says it does with a text, in our words, from the page behind `privacyPage`.
        public var promise: String
        /// When somebody last read that page. Whoever changes `promise` changes this.
        public var lookedUp: Date
        /// Something only the author can see for themselves, on the page for keys. Nil if there is nothing.
        public var toCheck: String?
        /// What else a key that isn't accepted can mean.
        public var wrongKey: String?
        /// What helps if a key isn't allowed something.
        public var notAllowed: String?
        /// How keys begin that belong to it and to nobody else, in small letters. Many copied the plain "sk-", which says nothing.
        public var keyStarts: [String]
    }

    public init(_ name: String, at address: ServiceAddress, way: Way = .likeOpenAI) {
        (self.name, self.address, self.way) = (name, address, way)
    }

    private init(
        _ name: String, _ address: String, _ way: Way, keys: String, credit: String, limits: String, prices: String, privacy: String,
        models: String, cost: String, payment: String? = nil, promise: String, lookedUp: (year: Int, month: Int, day: Int), toCheck: String? = nil, wrongKey: String? = nil,
        notAllowed: String? = nil, keyStarts: [String]
    ) {
        self.init(name, at: ServiceAddress(address)!, way: way)
        (keysPage, creditPage, limitsPage) = (URL(string: keys), URL(string: credit), URL(string: limits))
        (pricesPage, privacyPage) = (URL(string: prices), URL(string: privacy))
        let day = DateComponents(year: lookedUp.year, month: lookedUp.month, day: lookedUp.day, hour: 12)
        words = Words(
            models: models, cost: cost, payment: payment ?? "You pay \(name) for them, and for the answers.", promise: promise, lookedUp: Calendar(identifier: .gregorian).date(from: day)!, toCheck: toCheck,
            wrongKey: wrongKey, notAllowed: notAllowed, keyStarts: keyStarts
        )
    }

    /// Whose key this certainly is, by how it begins. Nil if nobody can tell.
    public static func owner(ofKey text: String) -> Service? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return known.first { $0.words?.keyStarts.contains(where: text.hasPrefix) == true }
    }

    /// The service the app knows at this address, whatever the author calls it.
    public static func known(at address: ServiceAddress) -> Service? { known.first { $0.address == address } }

    /// The services the app knows by name. Another one is another entry here and nothing else. It comes with an update and never
    /// from the internet: whoever could change it could send books elsewhere.
    public static let known = [
        Service(
            "Anthropic", "https://api.anthropic.com/v1", .anthropic,
            keys: "https://platform.claude.com/keys/api-keys", credit: "https://platform.claude.com/spending/billing",
            limits: "https://platform.claude.com/spending/spend-limits", prices: "https://platform.claude.com/docs/en/about-claude/pricing",
            privacy: "https://privacy.claude.com/en/articles/7996868-is-my-data-used-for-model-training",
            models: "Claude", cost: "It is paid by use, apart from a Claude subscription.",
            promise: "Doesn’t train on it unless you allow that. Deletes it within 30 days, with exceptions.", lookedUp: (2026, 12, 31),
            keyStarts: ["sk-ant-"]
        ),
        Service(
            "OpenAI", "https://api.openai.com/v1", .openAI,
            keys: "https://platform.openai.com/settings/organization/api-keys", credit: "https://platform.openai.com/settings/organization/billing",
            limits: "https://platform.openai.com/settings/organization/limits", prices: "https://developers.openai.com/api/docs/pricing",
            privacy: "https://developers.openai.com/api/docs/guides/your-data",
            models: "GPT", cost: "It is paid by use, apart from a ChatGPT subscription.",
            promise: "Doesn’t train on it unless you allow that. Keeps it for up to 30 days to look for misuse.", lookedUp: (2026, 12, 31),
            keyStarts: ["sk-proj-", "sk-svcacct-", "sk-admin-"]
        ),
        Service(
            "Google", "https://generativelanguage.googleapis.com/v1beta/openai", .google,
            keys: "https://aistudio.google.com/apikey", credit: "https://aistudio.google.com/billing",
            limits: "https://aistudio.google.com/spend", prices: "https://aistudio.google.com/docs/pricing",
            privacy: "https://aistudio.google.com/docs/terms",
            models: "Gemini", cost: "A paid one is paid by use. With an unpaid one Google may learn from what is sent.",
            payment: "With a paid key you pay Google for them, and for the answers.",
            promise: "With a paid key it doesn’t train on your text, and keeps it for up to 55 days to look for misuse.", lookedUp: (2027, 1, 1),
            toCheck: "With an unpaid key Google may train on your text and people may read it, except in the European Economic Area, Switzerland and the UK. The app can’t see which kind yours is. Look under “Plan”, beside your project on the page for keys.",
            wrongKey: "One made just now can take a minute to work.",
            notAllowed: "Its project may need a paid plan, which you see on the page for keys. Or make another key.",
            keyStarts: ["aiza"]
        ),
    ]
}

extension Service: Codable {
    private enum CodingKeys: CodingKey { case name, address, way, keysPage, creditPage, limitsPage, pricesPage, privacyPage }

    /// One at an address the app knows is that one, also if the author typed it in before the app knew it. The address stays, and
    /// with it the key, every yes and what was sent.
    public init(from decoder: any Decoder) throws {
        let parts = try decoder.container(keyedBy: CodingKeys.self)
        let address = try parts.decode(ServiceAddress.self, forKey: .address)
        if let known = Self.known(at: address) { self = known; return }
        self.init(try parts.decode(String.self, forKey: .name), at: address, way: try parts.decode(Way.self, forKey: .way))
        func page(_ key: CodingKeys) throws -> URL? { try parts.decodeIfPresent(URL.self, forKey: key) }
        (keysPage, creditPage, limitsPage) = (try page(.keysPage), try page(.creditPage), try page(.limitsPage))
        (pricesPage, privacyPage) = (try page(.pricesPage), try page(.privacyPage))
    }

    public func encode(to encoder: any Encoder) throws {
        var parts = encoder.container(keyedBy: CodingKeys.self)
        try parts.encode(name, forKey: .name)
        try parts.encode(address, forKey: .address)
        // An older build can't read a way it doesn't know, and would forget every model. This one goes by the address.
        try parts.encode(way == .google ? .likeOpenAI : way, forKey: .way)
        try parts.encodeIfPresent(keysPage, forKey: .keysPage)
        try parts.encodeIfPresent(creditPage, forKey: .creditPage)
        try parts.encodeIfPresent(limitsPage, forKey: .limitsPage)
        try parts.encodeIfPresent(pricesPage, forKey: .pricesPage)
        try parts.encodeIfPresent(privacyPage, forKey: .privacyPage)
    }
}
