import Foundation
import LanguageModels

/// What was found in one telling. It holds ranges and numbers of pieces, and no words of its own.
public struct IdeaReading: Sendable {
    public struct Card: Hashable, Sendable {
        /// A few of the author's own words.
        public var title: Range<String.Index>
        /// Pieces that hold those words. Found by plain search.
        public var named: Set<Int>
        /// Pieces the model thinks are about the same one, without the words being there.
        public var thought: Set<Int>
        public var pieces: Set<Int> { named.union(thought) }
    }

    public struct Scene: Hashable, Sendable {
        public var title: Range<String.Index>
        /// The author's sentence goes on after the title. The app then shows an ellipsis, the only thing it adds.
        public var titleGoesOn: Bool
        /// The model gave no title in the author's words, so these are the first words of the scene.
        public var hasOpeningWordsAsTitle: Bool
        public var pieces: Set<Int>
        public var order: Order
    }

    /// How sure the place of a scene is, next to the one before it.
    public enum Order: Hashable, Sendable {
        /// The author said when it happens, in these words.
        case said(Range<String.Index>)
        /// Nothing was said about when, so it stands where it was told.
        case asTold
        /// The model thinks it may belong somewhere else, or could not tell.
        case unsure
    }

    public struct Gap: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            /// The author said they don't know this yet.
            case open
            /// These words were listed twice: one person or place, or two with one name.
            case oneOrTwo
            case order
        }
        public var piece: Int
        public var kind: Kind
    }

    /// One of the new cards may be one that is already there. Never joined without the author.
    public struct Match: Hashable, Sendable {
        public var new: Subject
        public var known: Int
    }

    /// Two cards of one telling that may be the same: they share a name, such as Bastian and Bastian Orr, or were
    /// said side by side, as in "a baker, Pim".
    public struct Double: Hashable, Sendable {
        public var one: Subject
        public var other: Subject
    }

    public enum Subject: Hashable, Sendable { case person(Int), place(Int) }

    public struct Unread: Hashable, Sendable {
        public var pieces: Range<Int>
        public var problem: ModelProblem
    }

    public var told: Told
    public var people: [Card] = []
    public var places: [Card] = []
    /// In story order, as far as that is known.
    public var scenes: [Scene] = []
    public var gaps: [Gap] = []
    public var matches: [Match] = []
    public var doubles: [Double] = []
    public var unread: [Unread] = []
    /// What the model sent back and plain code threw away.
    public var dropped: [String] = []

    /// What was said and is on no card. Always worked out, so nothing can go missing.
    public var leftOver: [Int] {
        let placed = (people + places).reduce(into: Set<Int>()) { $0.formUnion($1.pieces) }
        let all = scenes.reduce(into: placed) { $0.formUnion($1.pieces) }
        return told.pieces.indices.filter { !all.contains($0) }
    }

    /// Everything was read and there was nobody, no place and no event in it, as in an idea that is only a mood.
    public var isOnlyWords: Bool { people.isEmpty && places.isEmpty && scenes.isEmpty && unread.isEmpty }
    /// Long tellings come out poorly, and the app should say so.
    public var isLong: Bool { told.words.count > IdeaReader.comfortable }

    public func title(_ card: Card) -> String { told.said(card.title) }
    public func title(_ scene: Scene) -> String { told.said(scene.title) + (scene.titleGoesOn ? "…" : "") }
}

/// A person, place or scene that is already in the project.
public struct KnownCard: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Hashable, Sendable { case person, place, scene }
    public var kind: Kind
    public var title: String
    /// What the author said about it.
    public var words: String
    public init(_ kind: Kind, _ title: String, words: String) { (self.kind, self.title, self.words) = (kind, title, words) }
}

extension IdeaReading {
    /// The cards as the next telling will meet them.
    public var known: [KnownCard] {
        func said(_ pieces: Set<Int>) -> String { told.passages(pieces).joined(separator: " ") }
        return people.map { KnownCard(.person, title($0), words: said($0.pieces)) }
            + places.map { KnownCard(.place, title($0), words: said($0.pieces)) }
            + scenes.map { KnownCard(.scene, title($0), words: said($0.pieces)) }
    }
}
