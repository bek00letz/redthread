import ProjectModel
import StoryMemory

/// One sentence of a paragraph, or the part of it inside or outside quotation marks, and how it is told.
public struct ToldStretch: Hashable, Sendable {
    /// From its first word to its last, in UTF-16.
    public var range: Range<Int>
    public var telling: Telling
    public var isQuoted: Bool
    /// Which sentence of the paragraph it belongs to.
    public var sentence: Int
}

extension TimeReader {
    /// How a paragraph is told, for other packages that read sentences, so that speech and dreams are recognised in one
    /// place only. Nil in a language without rules.
    ///
    /// - Parameter names: Where people and places are named, so that "Will" is not read as a word.
    public func stretches(of block: TextBlock, language: LanguageTag, isAside: Bool = false, names: [Range<Int>] = []) -> [ToldStretch]? {
        guard let ready = ready(for: language) else { return nil }
        let nobody = ItemID(block.id.uuid)
        // Only where a name stands matters here. As places, so that nobody is taken for who an age belongs to.
        let tokens = Tokens(block.textToRead, ready, names: names.map { Named(range: $0, item: nobody, kind: .known(.place), isSure: true) }).all
        var result: [ToldStretch] = []
        for (token, telling) in zip(tokens, Finder.tellings(tokens, block.kind, isAside: isAside, ready)) {
            if let last = result.last, last.sentence == token.sentence, last.isQuoted == token.isSpoken {
                result[result.count - 1].range = last.range.lowerBound..<token.range.upperBound
            } else {
                result.append(ToldStretch(range: token.range, telling: telling, isQuoted: token.isSpoken, sentence: token.sentence))
            }
        }
        return result
    }
}
