import Foundation

/// A permanent identity. The subject only stops one kind being used as another.
public struct Identity<Subject>: Hashable, Sendable, CustomStringConvertible {
    public let uuid: UUID

    public init(_ uuid: UUID) {
        self.uuid = uuid
    }

    public init?(_ string: String) {
        guard let uuid = UUID(uuidString: string) else { return nil }
        self.uuid = uuid
    }

    public var description: String { uuid.uuidString.lowercased() }
}

public enum ProjectSubject {}
public enum SectionSubject {}
public enum SceneSubject {}
public enum BlockSubject {}
public enum FootnoteSubject {}
public enum PictureSubject {}
public enum WorldSubject {}
public enum ItemSubject {}
public enum KindSubject {}
public enum LabelSubject {}
public enum DecisionSubject {}
public enum VersionSubject {}

public typealias ProjectID = Identity<ProjectSubject>
public typealias SectionID = Identity<SectionSubject>
public typealias SceneID = Identity<SceneSubject>
public typealias BlockID = Identity<BlockSubject>
public typealias FootnoteID = Identity<FootnoteSubject>
public typealias PictureID = Identity<PictureSubject>
public typealias WorldID = Identity<WorldSubject>
public typealias ItemID = Identity<ItemSubject>
public typealias KindID = Identity<KindSubject>
public typealias LabelID = Identity<LabelSubject>
public typealias DecisionID = Identity<DecisionSubject>
public typealias VersionID = Identity<VersionSubject>

/// The only source of new identities. Tests give it a seeded generator, so a failing run can be replayed.
public struct IdentityMaker: Sendable {
    private var generator: any RandomNumberGenerator & Sendable

    public init(_ generator: any RandomNumberGenerator & Sendable = SystemRandomNumberGenerator()) {
        self.generator = generator
    }

    public mutating func make<Subject>() -> Identity<Subject> {
        Identity(makeUUID())
    }

    package mutating func makeUUID() -> UUID {
        var high: UInt64 = generator.next()
        var low: UInt64 = generator.next()
        // Mark it as an ordinary random (version 4) UUID.
        high = (high & 0xFFFF_FFFF_FFFF_0FFF) | 0x0000_0000_0000_4000
        low = (low & 0x3FFF_FFFF_FFFF_FFFF) | 0x8000_0000_0000_0000
        return UUID(high: high, low: low)
    }
}

extension UUID {
    fileprivate init(high: UInt64, low: UInt64) {
        func byte(_ value: UInt64, _ index: UInt64) -> UInt8 {
            UInt8(truncatingIfNeeded: value >> (56 - index * 8))
        }
        self.init(uuid: (
            byte(high, 0), byte(high, 1), byte(high, 2), byte(high, 3),
            byte(high, 4), byte(high, 5), byte(high, 6), byte(high, 7),
            byte(low, 0), byte(low, 1), byte(low, 2), byte(low, 3),
            byte(low, 4), byte(low, 5), byte(low, 6), byte(low, 7)
        ))
    }

    /// The same identity every time for the same source. Used only to repair a file that lacks one.
    package func derived(_ salt: UInt8) -> UUID {
        var bytes = uuid
        bytes.0 ^= 0xA5
        bytes.15 ^= salt
        return UUID(uuid: bytes)
    }
}

/// Decides whether something pasted or read may keep the identity it arrived with.
/// An identity already in use is never handed out twice.
package struct IdentityClaims {
    package var used: Set<UUID>
    /// False when the text came from another project: its identities mean nothing here.
    package var trusted: Bool

    package init(used: Set<UUID>, trusted: Bool = true) {
        self.used = used
        self.trusted = trusted
    }

    package mutating func keepOrReplace(_ uuid: UUID, _ ids: inout IdentityMaker) -> UUID {
        if trusted, used.insert(uuid).inserted { return uuid }
        let fresh = ids.makeUUID()
        used.insert(fresh)
        return fresh
    }

    package mutating func keepOrReplace<Subject>(
        _ id: Identity<Subject>, _ ids: inout IdentityMaker
    ) -> Identity<Subject> {
        Identity(keepOrReplace(id.uuid, &ids))
    }
}
