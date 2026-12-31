import Foundation
import ProjectModel

/// One part of a project as this Mac last had it, after the author stopped waiting for a newer one.
///
/// The newer one can still land on it at any time, also while the book is closed, and then the file has nothing left of
/// what was here. So this Mac keeps its own copy for as long as the decision stands (docs/FORMAT.md).
public struct KeptPart: Codable, Hashable, Sendable {
    public let path: String
    /// The fingerprint of the one that may still come.
    public let expected: String
    /// The part exactly as a save writes it.
    let content: Data

    var mark: String { sha256(content) }

    /// The pictures it shows. Their files can go together with it.
    public var pictures: Set<AssetName> {
        guard PartPath.section(from: path) != nil, let json = try? JSON(data: content), let section = try? ProjectSection(json: json, place: path) else { return [] }
        return Set(section.assets)
    }
}

extension ProjectPackage {
    /// What is here of every part the author stopped waiting for. The count of written words is no text of theirs.
    public var keptParts: [KeptPart] {
        passedOver.sorted { $0.key < $1.key }.compactMap { path, expected in
            guard PartPath.historyYear(from: path) == nil, let part = Self.part(path, of: project, writing) else { return nil }
            return KeptPart(path: path, expected: expected, content: part.data)
        }
    }

    /// Whether the one that was to come is in the file now, and what was here before it is in none of its versions.
    public func isMissing(_ kept: KeptPart) -> Bool { hasCome(kept) && !holds(kept.mark) }

    private func hasCome(_ kept: KeptPart) -> Bool { fingerprint(of: kept.path) == kept.expected && kept.mark != kept.expected }

    /// Makes a version of the book as it is now, with what was here in place of the ones that came. It reaches the disk with
    /// the next save. Nothing happens if the file has it all.
    /// - Returns: whether there is a new version.
    @discardableResult
    public mutating func bringBack(_ kept: [KeptPart], named name: ExactString, at date: Date, ids: inout IdentityMaker) -> Bool {
        let came = kept.filter(hasCome)
        noteKept(Dictionary(came.map { ($0.path, $0.mark) }) { _, new in new })
        guard came.contains(where: isMissing) else { return false }
        keepVersion(of: project, with: Dictionary(came.map { ($0.path, $0.content) }) { _, new in new }, named: name, reason: .replaced, at: date, ids: &ids)
        return true
    }
}
