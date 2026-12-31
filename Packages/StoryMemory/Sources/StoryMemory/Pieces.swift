import CryptoKit
import Foundation
import ProjectModel

/// One paragraph as the memory reads it.
struct ReadBlock: Sendable {
    var id: BlockID
    var section: SectionID
    /// Reading order of its section.
    var chapter: Int
    var world: WorldID
    var language: LanguageTag
    var text: String
    var words: [Word]
    var kind = BlockKind.paragraph
    var role = Role.text
    /// Whether a new piece must begin here.
    var opensPiece: Bool

    var isEnglish: Bool { LanguageRules.isEnglish(language.description) }

    /// What capitals mean in a paragraph.
    enum Role: String, Sendable {
        case text
        /// A heading or a sign, where every word may have one.
        case title
        /// The name above somebody's lines in a script.
        case cue
        case sceneHeading
    }

    /// Whether all of it is in capitals, apart from what is in brackets.
    fileprivate var isShouted: Bool {
        var isInBrackets = false, hasWord = false
        for word in words {
            if let mark = word.gap.last(where: { "()".contains($0) }) { isInBrackets = mark == "(" }
            if isInBrackets { continue }
            if word.isShouted { hasWord = true } else if word.key.contains(where: \.isLowercase) { return false }
        }
        return hasWord
    }

    /// A project may say what a paragraph is. In text that came from elsewhere the capitals show it.
    fileprivate func role(before next: ReadBlock?) -> Role {
        switch kind {
        case .cue: return .cue
        case .sceneHeading: return .sceneHeading
        case .heading, .transition: return .title
        case .paragraph, .action, .dialogue: break
        default: return .text
        }
        let isOpen = text.last { !$0.isWhitespace }.map { !".!?…:”\"»“,;".contains($0) } ?? true
        if isShouted {
            if SceneWords.openings.contains(words[0].key.lowercased()) { return .sceneHeading }
            return isOpen && words.count <= 6 && next.map { !$0.isShouted && !$0.words.isEmpty && $0.section == section } == true ? .cue : .title
        }
        return isOpen && words.count > 2 && words.count(where: \.isCapitalised) * 3 >= words.count * 2 ? .title : .text
    }
}

/// How scene headings are written: "INT. LARKHOUSE - NIGHT".
enum SceneWords {
    static let openings: Set<String> = ["int", "ext", "i", "e"]
    static let times: Set<String> = ["day", "night", "morning", "evening", "dusk", "dawn", "later", "continuous"]
}

/// The paragraphs asked about together.
struct Piece: Sendable {
    var blocks: Range<Int>
    var world: WorldID
    var request: SuggestionRequest
    /// The first paragraph. A piece keeps its answer under this identity.
    var key: String
}

public enum Pieces {
    /// Front and back matter names real people, who do not belong to the story.
    public static let outsideTheStory: Set<SectionRole> = [
        .titlePage, .dedication, .epigraph, .foreword, .acknowledgements, .notes,
    ]

    static func blocks(of project: Project) -> [ReadBlock] {
        var result: [ReadBlock] = []
        for (chapter, id) in project.outline.all.enumerated() {
            guard let section = project.sections[id], !outsideTheStory.contains(section.header.role) else { continue }
            let world = project.world(of: id), language = project.language(of: id)
            func add(_ blocks: [TextBlock], in outer: LanguageTag, opens: Bool) {
                for (index, block) in blocks.enumerated() {
                    let own = block.header.language ?? outer
                    let text = block.plainText
                    result.append(ReadBlock(
                        id: block.id, section: id, chapter: chapter, world: world, language: own,
                        text: text, words: Words.read(text), kind: block.kind, opensPiece: opens && index == 0
                    ))
                    // Footnotes and captions hold paragraphs of their own.
                    for inline in block.inlines {
                        switch inline {
                        case .footnote(let footnote): add(footnote.content, in: own, opens: false)
                        case .picture(let picture): add(picture.caption, in: own, opens: false)
                        case .text, .unknown: break
                        }
                    }
                }
            }
            add(section.opening, in: language, opens: true)
            for scene in section.scenes { add(scene.blocks, in: language, opens: true) }
        }
        for index in result.indices { result[index].role = result[index].role(before: index + 1 < result.count ? result[index + 1] : nil) }
        return result
    }

    /// Cuts the text into pieces to ask about.
    ///
    /// Where a piece ends follows from the identities of the paragraphs, not from how many words came before.
    /// Changing a paragraph therefore changes its own piece and leaves the rest as they were. Only a long run
    /// without such a place is cut by length.
    static func cut(_ blocks: [ReadBlock], wordLimit: Int) -> [Piece] {
        var pieces: [Piece] = []
        var start = 0, words = 0
        func close(at end: Int) {
            defer { start = end; words = 0 }
            guard start < end, blocks[start..<end].contains(where: { !$0.words.isEmpty }) else { return }
            let passage = blocks[start..<end].map { $0.text.replacingOccurrences(of: "\u{FFFC}", with: "") }
            pieces.append(Piece(
                blocks: start..<end, world: blocks[start].world,
                request: SuggestionRequest(passage: passage.joined(separator: "\n"), language: blocks[start].language),
                key: blocks[start].id.description
            ))
        }
        for index in blocks.indices {
            let block = blocks[index]
            if index > start {
                let previous = blocks[index - 1]
                if block.opensPiece || block.section != previous.section || block.language != previous.language
                    || previous.id.uuid.uuid.15 & 7 == 0 || words + block.words.count > wordLimit {
                    close(at: index)
                }
            }
            words += block.words.count
        }
        close(at: blocks.count)
        return pieces
    }
}

/// What earlier readings left behind. It belongs in the app's cache on this Mac, never in the project.
/// Losing it costs time, not facts.
public struct ReadingCache: Codable, Hashable, Sendable {
    struct Answer: Codable, Hashable, Sendable {
        /// Fingerprint of the words and their language.
        var passage: String
        /// Which suggester gave it.
        var asker: String
        var suggestion: Suggestion
        /// Words that look like a name there, and that it didn't name. Nil until somebody looked.
        var leftOut: [String]?
    }

    /// What the plain rules saw in a passage.
    struct Seen: Codable, Hashable, Sendable {
        /// Fingerprint of the words and their language, as in `Answer`.
        var passage: String
        /// The rules, and anything else that decides what they see.
        var by: String
        var names: [String: NameFinder.Signs]
    }

    var answers: [String: Answer] = [:]
    var seen: [String: Seen] = [:]
    /// Names that only the plain rules found and that were shown. They stay until a model has read everything they are in.
    var shown: [String] = []
    /// Which identity each name was given, so it stays when names are added or lost.
    var identities: [String: UUID] = [:]
    /// Which one each name was given first. Two that were taken for one and are two again get their own back.
    var firstIdentities: [String: UUID] = [:]

    public init() {}

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        answers = try container.decode([String: Answer].self, forKey: .answers)
        // A file from before there were rules has none of it, and its answers are as good as ever.
        seen = try container.decodeIfPresent([String: Seen].self, forKey: .seen) ?? [:]
        shown = try container.decodeIfPresent([String].self, forKey: .shown) ?? []
        identities = try container.decode([String: UUID].self, forKey: .identities)
        firstIdentities = try container.decode([String: UUID].self, forKey: .firstIdentities)
    }

    /// Notes which words a model passed over, once both it and the rules have read the same words.
    mutating func noteLeftOut(_ key: String) {
        guard let answer = answers[key], let seen = seen[key], seen.passage == answer.passage else { return }
        answers[key]!.leftOut = seen.names.keys.filter { !answer.suggestion.names($0) }.sorted()
    }

    static func fingerprint(_ parts: String...) -> String {
        SHA256.hash(data: Data(parts.joined(separator: "\u{0}").utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// An identity that follows from the words alone, so two Macs arrive at the same one.
    static func identity(_ parts: String...) -> ItemID {
        var bytes = Array(SHA256.hash(data: Data(parts.joined(separator: "\u{0}").utf8)).prefix(16))
        bytes[6] = bytes[6] & 0x0F | 0x80
        bytes[8] = bytes[8] & 0x3F | 0x80
        return bytes.withUnsafeBytes { ItemID(UUID(uuid: $0.loadUnaligned(as: uuid_t.self))) }
    }
}
