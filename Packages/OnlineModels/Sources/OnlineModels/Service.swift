import Foundation

/// Where a service answers. Only a secure address counts, or this Mac itself, and nothing in it but the place.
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

    private init(port: UInt16) { url = URL(string: "http://\(Self.thisMac):\(port)")! }

    /// A program on this Mac. What goes there stays on the Mac, so it needs no secure line. Nobody can type such an address.
    public static func onThisMac(port: UInt16) -> ServiceAddress { ServiceAddress(port: port) }

    /// The number this Mac has for itself. A name, "localhost" too, is looked up first and can lead somewhere else.
    public static let thisMac = "127.0.0.1"

    /// macOS has one right for all connections and can't hold the helper to this Mac. So this does, and the helper looks at it
    /// before anything goes to a program that should be here.
    public var isOnThisMac: Bool { url.scheme == "http" && url.host() == Self.thisMac }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer(), text = try container.decode(String.self)
        // Written exactly as this writes it, or it isn't one.
        let here = text.split(separator: ":").last.flatMap { UInt16($0) }.map(Self.onThisMac).flatMap { $0.description == text ? $0 : nil }
        guard let address = Self(text) ?? here else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a secure address") }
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
    /// A program on this Mac. It is only ever talked to here.
    case ollama
    case lmStudio = "lm-studio"

    public var isForThisMac: Bool {
        switch self {
        case .ollama, .lmStudio: true
        case .anthropic, .openAI, .likeOpenAI, .google: false
        }
    }
}

/// Somebody who answers questions, online or as a program on this Mac. One of the tables, or one the author typed in.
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
    /// Nil for everybody online.
    public private(set) var program: Program?

    /// A program on this Mac that has models. It needs no key.
    public struct Program: Hashable, Sendable {
        /// What macOS knows it by.
        public var identifier: String
        /// Where somebody gets it who doesn't have it.
        public var page: URL
        /// What is the matter if nobody answers.
        public var notOpen: String
        /// What helps if it is there and has no model.
        public var empty: String
        /// It answered, and wouldn't do this.
        public var notAllowed: String
    }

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
        words = Words(
            models: models, cost: cost, payment: payment ?? "You pay \(name) for them, and for the answers.", promise: promise, lookedUp: Self.day(lookedUp.year, lookedUp.month, lookedUp.day), toCheck: toCheck,
            wrongKey: wrongKey, notAllowed: notAllowed, keyStarts: keyStarts
        )
    }

    /// Whose key this certainly is, by how it begins. Nil if nobody can tell.
    public static func owner(ofKey text: String) -> Service? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return known.first { $0.words?.keyStarts.contains(where: text.hasPrefix) == true }
    }

    /// The service the app knows at this address, whatever the author calls it.
    public static func known(at address: ServiceAddress) -> Service? { (known + onThisMac).first { $0.address == address } }

    private init(_ name: String, port: UInt16, _ way: Way, _ program: Program, prices: String? = nil, privacy: String, words: Words) {
        self.init(name, at: .onThisMac(port: port), way: way)
        (self.program, self.words, pricesPage, privacyPage) = (program, words, prices.flatMap { URL(string: $0) }, URL(string: privacy))
    }

    private static func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    /// Programs with models that the app knows, each where it answers unless somebody changed that. Another one is another entry.
    /// What they say about money and promises is for models that don't run on this Mac, because only those are asked about.
    public static let onThisMac = [
        Service(
            "Ollama", port: 11_434, .ollama,
            Program(
                identifier: "com.electron.ollama", page: URL(string: "https://ollama.com/download/mac")!,
                notOpen: "Ollama isn’t open.", empty: "It has no model yet. Download one there, and it appears here.",
                notAllowed: "Ollama wants you to sign in for its online models, or they are turned off there. Change that in Ollama."
            ),
            prices: "https://ollama.com/pricing", privacy: "https://ollama.com/privacy",
            words: Words(
                models: "Models that run on this Mac", cost: "It needs no key.",
                payment: "This model runs online, and Ollama counts that against your plan there.",
                promise: "This model runs on Ollama’s servers and not on this Mac. Ollama says it doesn’t keep what is sent or train on it.",
                lookedUp: day(2027, 1, 1), keyStarts: []
            )
        ),
        // It can have another computer answer, and doesn't say so. So everything there is asked about.
        Service(
            "LM Studio", port: 1_234, .lmStudio,
            Program(
                identifier: "ai.elementlabs.lmstudio", page: URL(string: "https://lmstudio.ai/download")!,
                notOpen: "LM Studio isn’t open, or its server is off. You turn that on there, under Developer.",
                empty: "It has no model yet. Download one there, and it appears here.",
                notAllowed: "LM Studio wants a token from every app. Turn that off there, in the server’s settings under Developer."
            ),
            privacy: "https://lmstudio.ai/docs/developer/core/lmlink",
            words: Words(
                models: "Models that run on this Mac", cost: "It needs no key.", payment: "They cost nothing.",
                promise: "LM Studio can have another computer answer that you linked there, and the app can’t see whether it does. Without such a link the text stays on this Mac.",
                lookedUp: day(2027, 1, 1), keyStarts: []
            )
        ),
    ]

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
        try parts.encode(way == .google || way.isForThisMac ? .likeOpenAI : way, forKey: .way)
        try parts.encodeIfPresent(keysPage, forKey: .keysPage)
        try parts.encodeIfPresent(creditPage, forKey: .creditPage)
        try parts.encodeIfPresent(limitsPage, forKey: .limitsPage)
        try parts.encodeIfPresent(pricesPage, forKey: .pricesPage)
        try parts.encodeIfPresent(privacyPage, forKey: .privacyPage)
    }
}
