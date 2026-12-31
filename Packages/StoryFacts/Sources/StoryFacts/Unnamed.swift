import ProjectModel
import StoryMemory

/// Somebody the story speaks of by what they are to somebody else, and hasn't named there: "her mother".
public struct UnnamedRelative: Hashable, Sendable {
    /// Whose.
    public var owner: ItemID
    /// "mother"
    public var word: String
    public var tie: TieWord
    /// Every place that says so.
    public var quotes: [Passage]
}

extension FactReading {
    /// The closest family only: parents, children, brothers and sisters, and whoever somebody is married to or will be. And only
    /// what the story itself says plainly, as with every tie that is shown.
    public var unnamedRelatives: [UnnamedRelative] {
        var found: [UnnamedRelative] = [], place: [String: Int] = [:]
        for fact in facts where fact.kind == .ties && fact.saying == .told {
            guard let kin = fact.kin, kin.isPlain, kin.who == nil, let owner = kin.whose, let tie = TieWord(kin.word), tie.word == nil,
                  [.parent, .married, .engaged, .siblings].contains(tie.relation), !Self.isSeveral(fact.words.quote.string) else { continue }
            let key = "\(owner) \(kin.word)"
            if let index = place[key] { found[index].quotes += [fact.words] + fact.alsoAt } else {
                place[key] = found.count
                found.append(UnnamedRelative(owner: owner, word: kin.word, tie: tie, quotes: [fact.words] + fact.alsoAt))
            }
        }
        return found
    }

    /// "Her brothers" are more than one place could be kept for, and nobody knows how many.
    private static func isSeveral(_ words: String) -> Bool {
        let last = words.split(whereSeparator: { !$0.isLetter }).last?.lowercased() ?? ""
        return last == "children" || last.hasSuffix("s")
    }
}
