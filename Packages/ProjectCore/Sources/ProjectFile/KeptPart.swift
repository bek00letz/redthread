import Foundation
import ProjectModel

/// One part of a project as this Mac last had it, after the author stopped waiting for a newer one.
///
/// Something else can land on it at any time, also while the book is closed, and then the file has nothing left of what
/// was here. So this Mac keeps its own copy (docs/FORMAT.md).
public struct KeptPart: Codable, Hashable, Sendable {
    public let path: String
    /// The part exactly as a save writes it.
    let content: Data
    /// What was in the file before the save this is for. Nil once that save is done: from then on it is something that landed.
    var before: String?

    var mark: String { sha256(content) }

    /// The pictures it shows. Their files can go together with it.
    public var pictures: Set<AssetName> {
        guard PartPath.section(from: path) != nil, let json = try? JSON(data: content), let section = try? ProjectSection(json: json, place: path) else { return [] }
        return Set(section.assets)
    }
}

extension ProjectPackage {
    /// What is here of every part the author decided about, if it isn't just what landed there. The count of written words is
    /// no text of theirs.
    public var keptParts: [KeptPart] {
        watched.sorted().compactMap { path in
            guard let content = Self.part(path, of: project, writing)?.data else { return nil }
            let mark = sha256(content), old = fingerprint(of: path)
            return mark == landed[path] ? nil : KeptPart(path: path, content: content, before: old == mark ? nil : old)
        }
    }

    /// Whether the file has something that this Mac neither wrote nor has seen in place of this.
    private func isReplaced(_ kept: KeptPart) -> Bool {
        switch standing(kept.path) {
        case .part(let mark): mark != kept.mark && mark != kept.before
        case .deleted: true
        case .onItsWay: false
        }
    }

    /// What this Mac still has to keep after a save or once the book is open: everything the file could lose.
    public func stillKept(_ kept: [KeptPart]) -> [KeptPart] {
        kept.compactMap { kept in
            switch standing(kept.path) {
            // The author deleted it here, or it is a version by now.
            case .deleted: return nil
            case .onItsWay: return kept
            case .part(let mark):
                if mark != kept.mark, mark != kept.before { return holds(kept.mark) ? nil : kept }
                var kept = kept
                if mark == kept.mark { kept.before = nil }
                return watched.contains(kept.path) ? kept : nil
            }
        }
    }

    /// Makes a version of the book as it is now, with what was here in place of whatever landed on it. It reaches the disk
    /// with the next save. Nothing happens if the file has it all.
    /// - Parameter last: the fingerprints of what this Mac wrote last, as far as it remembers. A copy can be older than that, if
    ///   it couldn't be written. It is brought back all the same, but nobody says that it is everything.
    /// - Returns: whether there is a new version.
    @discardableResult
    public mutating func bringBack(_ kept: [KeptPart], last: [String: String] = [:], named name: ExactString, at date: Date, ids: inout IdentityMaker) -> Bool {
        let replaced = kept.filter(isReplaced)
        for kept in replaced {
            guard case .part(let mark) = standing(kept.path) else { continue }
            let isLast = filesListed[kept.path] == kept.mark
            noteLanding(of: mark, on: kept.path, wasDecided: passedOver[kept.path] != nil, insteadOf: isLast ? kept.mark : last[kept.path] ?? kept.mark)
        }
        guard replaced.contains(where: { !holds($0.mark) }) else { return false }
        keepVersion(of: project, with: Dictionary(replaced.map { ($0.path, $0.content) }) { _, new in new }, named: name, reason: .replaced, at: date, ids: &ids)
        return true
    }
}
