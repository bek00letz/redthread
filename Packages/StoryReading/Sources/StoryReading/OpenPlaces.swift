import ProjectModel
import StoryFacts
import StoryMemory

/// Room kept for somebody the book speaks of and doesn't name: "her mother".
public struct OpenPlace: Hashable, Sendable {
    /// Whose mother it is first said to be.
    public let owner: ItemID
    /// "mother"
    public let word: String
    public let relation: Relation
    /// Whether whoever it is comes first in the relation: the parent, and not the child.
    public let isFirst: Bool
    /// Brothers and sisters of the owner, who have the same mother.
    public let others: [ItemID]
    public let quotes: [Passage]
}

extension BookReading {
    /// "Mara's sister Edda Marsh": she has a name, also while it is a question whether that is a person or a place.
    private func isFollowedByName(_ words: Passage) -> Bool {
        record.entities.contains { entity in
            entity.isNamed && entity.mentions.contains { $0.passage.block == words.block && $0.passage.range.lowerBound == words.range.upperBound + 1 }
        }
    }

    /// Everybody of the closest family without a name, each once. Whoever the book or the author names as that keeps no place open.
    public var openPlaces: [OpenPlace] {
        var byTwo: [ItemID: [Tie]] = [:], group: [ItemID: ItemID] = [:]
        for tie in ties { for id in tie.both { byTwo[id, default: []].append(tie) } }
        func first(_ id: ItemID) -> ItemID {
            var id = id
            while let next = group[id], next != id { id = next }
            return id
        }
        for tie in ties where tie.relation == .siblings { group[first(tie.two)] = first(tie.one) }
        let siblings = Dictionary(grouping: Set(ties.filter { $0.relation == .siblings }.flatMap(\.both)), by: first)

        let neutral: Set<String> = ["parent", "child", "spouse", "sibling", "relative"]
        /// Whether somebody with a name is that to them.
        func isNamed(_ id: ItemID, _ relative: UnnamedRelative) -> Bool {
            (byTwo[id] ?? []).contains { tie in
                guard tie.relation == relative.tie.relation, tie.relation.isMutual || (tie.two == id) != relative.tie.isOfSecond else { return false }
                if [.married, .engaged].contains(tie.relation) { return true }
                let word = facts.relative(tie.one == id ? tie.two : tie.one, of: id, in: tie).word
                return word == relative.word || neutral.contains(word) || neutral.contains(relative.word)
            }
        }
        var seen: Set<String> = []
        // "His parent" says nothing that "his mother" doesn't.
        let all = facts.unnamedRelatives.compactMap { relative in
            var relative = relative
            relative.quotes.removeAll(where: isFollowedByName)
            return relative.quotes.isEmpty ? nil : relative
        }, sorted = all.filter { !neutral.contains($0.word) } + all.filter { neutral.contains($0.word) }
        return sorted.compactMap { relative in
            guard entity(relative.owner)?.kind == .known(.person) else { return nil }
            let isParent = relative.tie.relation == .parent && !relative.tie.isOfSecond
            let family = isParent ? siblings[first(relative.owner)] ?? [relative.owner] : [relative.owner]
            guard !family.contains(where: { isNamed($0, relative) }) else { return nil }
            // One husband or wife, whatever the book calls them. Of the others, one for each word.
            let key = "\(isParent ? first(relative.owner) : relative.owner) \(relative.tie.relation) \(relative.tie.isOfSecond)"
            let isOne = neutral.contains(relative.word) || [.married, .engaged].contains(relative.tie.relation)
            guard !isOne || !seen.contains(key), seen.insert("\(key) \(relative.word)").inserted else { return nil }
            seen.insert(key)
            return OpenPlace(
                owner: relative.owner, word: relative.word, relation: relative.tie.relation, isFirst: !relative.tie.isOfSecond,
                others: order.filter { family.contains($0) && $0 != relative.owner }, quotes: relative.quotes
            )
        }
    }
}
