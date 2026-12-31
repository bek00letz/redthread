import Foundation
import ProjectModel
import StoryMemory
import StoryTime

/// Somebody or somewhere the memory found in a paragraph.
struct Named: Hashable, Sendable {
    var range: Range<Int>
    var item: ItemID
    var kind: FoundKind
    /// Whether the memory takes these words to mean this one, and nobody else who shares the name.
    var isSure: Bool
}

/// One word, or one name of several words.
struct Token: Sendable {
    /// In lower case, without an ending such as "'s".
    var key: String
    var range: Range<Int>
    var end: Int
    /// The characters since the word before.
    var gap: String
    var ending: String
    var isCapitalised: Bool
    var name: Named?
    /// Which stretch of the paragraph it is in.
    var stretch = 0

    var isPossessive: Bool { ending == "s" }
    var person: Named? { name?.kind == .known(.person) ? name : nil }
    var place: Named? { name?.kind == .known(.place) ? name : nil }
}

/// One paragraph, cut into words and sentences, with everybody the memory found in it.
struct Page: Sendable {
    /// All that the words, the sentences and the names in it come from.
    struct Source: Hashable, Sendable {
        var block: TextBlock
        var tag: LanguageTag
        var isAside: Bool
        var names: [Named]
        /// Which scene of its section it stands in.
        var sceneInSection: Int
    }

    let source: Source
    var block: BlockID { source.block.id }
    var kind: BlockKind { source.block.kind }
    var section: SectionID
    var world: WorldID
    /// Paragraphs with the same number stand in one scene.
    var scene: Int
    var text: String
    var language: FactLanguage
    var tokens: [Token] = []
    var stretches: [ToldStretch] = []

    init?(_ source: Source, section: SectionID, world: WorldID, scene: Int, language: FactLanguage, time: TimeReader) {
        self.source = source
        self.section = section
        self.world = world
        self.scene = scene
        text = source.block.plainText
        self.language = language
        let names = source.names
        guard let stretches = time.stretches(of: source.block, language: source.tag, isAside: source.isAside, names: names.map(\.range)) else { return nil }
        self.stretches = stretches
        var at = 0
        for word in Words.read(source.block.textToRead) {
            if let name = names.first(where: { $0.range.overlaps(word.range) }) {
                if tokens.last?.name == name {
                    tokens[tokens.count - 1].range = tokens[tokens.count - 1].range.lowerBound..<word.range.upperBound
                    tokens[tokens.count - 1].end = word.end
                    tokens[tokens.count - 1].ending = Self.ending(word, text)
                    continue
                }
                add(word, name)
            } else {
                add(word, nil)
            }
        }
        func add(_ word: Word, _ name: Named?) {
            while at + 1 < stretches.count, stretches[at].range.upperBound <= word.range.lowerBound { at += 1 }
            tokens.append(Token(
                key: word.key.lowercased(), range: word.range, end: word.end, gap: word.gap, ending: Self.ending(word, text),
                isCapitalised: word.isCapitalised, name: name, stretch: at
            ))
        }
    }

    private static func ending(_ word: Word, _ text: String) -> String {
        word.end > word.range.upperBound ? String(text.words(at: word.range.upperBound..<word.end).dropFirst()).lowercased() : ""
    }

    func has(_ name: String, _ index: Int) -> Bool { value(name, index) != nil }

    /// The value of a word in a class. A name is never an ordinary word.
    func value(_ name: String, _ index: Int) -> String? {
        guard tokens.indices.contains(index), tokens[index].name == nil else { return nil }
        return language.value(name, tokens[index].key)
    }

    func passage(_ range: Range<Int>) -> Passage {
        Passage(block: block, range: range, quote: ExactString(text.words(at: range)))
    }

    func passage(words range: ClosedRange<Int>) -> Passage {
        passage(tokens[range.lowerBound].range.lowerBound..<tokens[range.upperBound].range.upperBound)
    }

    /// The tokens of the same stretch.
    func stretch(of index: Int) -> ClosedRange<Int> {
        var low = index, high = index
        while low > 0, tokens[low - 1].stretch == tokens[index].stretch { low -= 1 }
        while high + 1 < tokens.count, tokens[high + 1].stretch == tokens[index].stretch { high += 1 }
        return low...high
    }

    /// The whole sentence, with its quotation marks and its full stop.
    func sentence(of index: Int) -> Passage {
        let number = stretches[tokens[index].stretch].sentence
        let own = stretches.filter { $0.sentence == number }
        let all = Array(text.utf16)
        var low = own.first!.range.lowerBound, high = tokens.last { $0.range.lowerBound < own.last!.range.upperBound }!.end
        func isSign(_ unit: UInt16, _ signs: String) -> Bool { Unicode.Scalar(unit).map { signs.unicodeScalars.contains($0) } ?? false }
        while low > 0, isSign(all[low - 1], "“„«‘\"") { low -= 1 }
        while high < all.count, isSign(all[high], ".!?…,;:”»’\"") { high += 1 }
        return passage(low..<high)
    }

    /// Whether the sentence of a word is a question.
    func isAsked(_ index: Int) -> Bool {
        let last = stretch(of: index).upperBound
        let rest = last + 1 < tokens.count ? tokens[last + 1].gap : String(text.words(at: tokens[last].end..<text.utf16.count))
        return rest.prefix { !$0.isWhitespace }.contains("?")
    }
}

extension Judgement {
    /// Whether a mention may carry a statement about somebody.
    var isPlain: Bool { certainty >= .likely && !reasons.contains(.severalShareThisName) }
}
