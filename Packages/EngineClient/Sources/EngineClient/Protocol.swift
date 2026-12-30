import Foundation

// The engine's JSON, in Swift. The Go side of the same shapes is
// Engine/draftline/wails/bridge/core/protocol.go.

/// The version both sides must share. They ship together, so there is no
/// negotiation.
public let engineProtocolVersion = 1

struct RequestEnvelope<Payload: Encodable>: Encodable {
    var `protocol` = engineProtocolVersion
    var id: String
    var operation: String
    var payload: Payload?
}

struct ResponseEnvelope<Result: Decodable>: Decodable {
    var `protocol`: Int
    var id: String
    var result: Result?
    var error: Failure?

    struct Failure: Decodable {
        var code: String
        var message: String
    }
}

public struct EngineInfo: Codable, Sendable, Equatable {
    public var engine: String
    public var engineRevision: String
    public var `protocol`: Int
    public var operations: [String]
    public var languages: [String]
}

/// The text of one story world at one moment.
///
/// Pieces that do not share a world are analysed separately, each with a scope
/// of its own.
public struct Snapshot: Codable, Sendable, Equatable {
    public var projectID: String
    public var scopeID: String
    /// Grows with every change to the text.
    public var revision: Int64
    /// The language of any block that does not name its own, such as "en-GB".
    public var language: String
    public var sections: [Section]

    public init(projectID: String, scopeID: String, revision: Int64, language: String, sections: [Section]) {
        self.projectID = projectID
        self.scopeID = scopeID
        self.revision = revision
        self.language = language
        self.sections = sections
    }

    public struct Section: Codable, Sendable, Equatable {
        public var id: String
        public var role: Role
        public var blocks: [Block]

        public init(id: String, role: Role, blocks: [Block]) {
            self.id = id
            self.role = role
            self.blocks = blocks
        }
    }

    public enum Role: String, Codable, Sendable {
        /// Part of the story, and read.
        case story
        /// Title page, contents, acknowledgements: not read.
        case matter
    }

    public struct Block: Codable, Sendable, Equatable {
        public var id: String
        public var sceneID: String?
        /// The text element, such as "paragraph" or "characterCue". The list
        /// is open: the engine reports a kind it does not know as skipped.
        public var kind: String
        public var language: String?
        public var text: String

        public init(id: String, sceneID: String? = nil, kind: String, language: String? = nil, text: String) {
            self.id = id
            self.sceneID = sceneID
            self.kind = kind
            self.language = language
            self.text = text
        }
    }
}

/// What the author has decided, stated by name so it survives every edit.
public struct Decisions: Codable, Sendable, Equatable {
    public var samePerson: [NamePair]
    public var accepted: [String]
    public var rejected: [String]

    public init(samePerson: [NamePair] = [], accepted: [String] = [], rejected: [String] = []) {
        self.samePerson = samePerson
        self.accepted = accepted
        self.rejected = rejected
    }

    public struct NamePair: Codable, Sendable, Equatable {
        public var first: String
        public var second: String

        public init(first: String, second: String) {
            self.first = first
            self.second = second
        }
    }
}

struct AnalyzeRequest: Encodable {
    var snapshot: Snapshot
    var decisions: Decisions
}

/// A place in one block, counted in UTF-16 units as `NSRange` does.
public struct Span: Codable, Sendable, Equatable, Hashable {
    public var sectionID: String
    public var blockID: String
    public var start16: Int
    public var length16: Int
    /// The text the finding was made from. When the block no longer says this
    /// here, the finding is out of date.
    public var quote: String

    public init(sectionID: String, blockID: String, start16: Int, length16: Int, quote: String) {
        self.sectionID = sectionID
        self.blockID = blockID
        self.start16 = start16
        self.length16 = length16
        self.quote = quote
    }
}

/// Everything the engine found. IDs link findings within one analysis and mean
/// nothing in the next.
public struct Analysis: Codable, Sendable, Equatable {
    public var projectID: String
    public var scopeID: String
    public var revision: Int64
    public var people: [Entity]
    public var places: [Entity]
    public var others: [Entity]
    /// Names that fit more than one person, such as a surname a family shares.
    public var unresolved: [Unresolved]
    public var facts: [Fact]
    public var dialogue: [Dialogue]
    public var events: [Event]
    public var eventsTruncated: Bool
    public var warnings: [Warning]
    public var skipped: [Skipped]

    public struct Entity: Codable, Sendable, Equatable {
        public var id: String
        public var kind: String
        public var name: String
        public var aliases: [String]
        public var titles: [String]
        public var status: String
        public var confidence: Double
        public var mentions: [Span]
    }

    public struct Unresolved: Codable, Sendable, Equatable {
        public var name: String
        public var mentions: [Span]
    }

    public struct Fact: Codable, Sendable, Equatable {
        public var id: String
        public var kind: String
        public var subjects: [String]
        public var value: String?
        public var qualifier: String?
        public var confidence: Double
        public var rule: String?
        public var spans: [Span]
    }

    public struct Dialogue: Codable, Sendable, Equatable {
        public var id: String
        public var speaker: String?
        public var confidence: Double
        public var rule: String
        public var spans: [Span]
    }

    public struct Event: Codable, Sendable, Equatable {
        public var id: String
        public var kind: String
        public var people: [String]
        public var times: [String]
        public var confidence: Double
        public var spans: [Span]
    }

    /// A question worth asking. It has no wording; the app writes that.
    public struct Warning: Codable, Sendable, Equatable {
        public var id: String
        public var kind: String
        public var category: String
        public var severity: String
        public var people: [String]
        public var confidence: Double
        public var spans: [Span]
    }

    public struct Skipped: Codable, Sendable, Equatable {
        public var sectionID: String
        public var blockID: String?
        public var reason: String
    }
}
