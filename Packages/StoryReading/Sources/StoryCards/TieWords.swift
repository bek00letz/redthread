import ProjectModel
import StoryFacts
import StoryMemory
import StoryReading

// Who is what to whom, for where it is drawn as a line. The words are those of the cards.
extension BookReading {
    /// "Maren Hallow is Isolde’s mother", or "Maren Hallow and Edda Marsh are sisters".
    public func sentence(for tie: Tie, chapter: (SectionID) -> String) -> String {
        func name(_ id: ItemID) -> String { entity(id).map { called($0, chapter) } ?? "" }
        let one = name(tie.one), two = name(tie.two)
        if tie.relation.isMutual, tie.word == nil { return tie.relation == .family ? "\(one) and \(two) are family" : "\(one) and \(two) are \(label(for: tie))" }
        if tie.relation == .worksFor { return "\(one) works for \(two)" }
        let sides = CardWords.sides(one, two, facts.relative(tie.one, of: tie.two, in: tie))
        return "\(sides.who) is \(sides.what)"
    }

    /// "sisters", as short as it can stand on a line.
    public func label(for tie: Tie) -> String {
        switch tie.relation {
        case .siblings:
            let both = Set([facts.relative(tie.one, of: tie.two, in: tie).word, facts.relative(tie.two, of: tie.one, in: tie).word])
            return both == ["sister"] ? "sisters" : both == ["brother"] ? "brothers" : both == ["brother", "sister"] ? "brother and sister" : "siblings"
        case .worksFor: return "works for"
        case .parent: return facts.relative(tie.one, of: tie.two, in: tie).word
        case .married, .engaged, .friends, .enemies: return tie.relation.name.string
        case .family: return tie.word ?? "family"
        default: return tie.word ?? tie.relation.name.string
        }
    }

    /// Two that can't both be so: "sisters or cousin?" There is a question about it on the cards.
    public func label(for ties: [Tie]) -> String {
        let isOpen = ties.contains { one in ties.contains(where: one.contradicts) }
        return ties.map { label(for: $0) }.uniqued().joined(separator: isOpen ? " or " : ", ") + (isOpen ? "?" : "")
    }
}
