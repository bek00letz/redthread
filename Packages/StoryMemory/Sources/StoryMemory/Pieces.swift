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
    /// Whether a new piece must begin here.
    var opensPiece: Bool

    var isEnglish: Bool { LanguageRules.isEnglish(language.description) }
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
                        text: text, words: Words.read(text), opensPiece: opens && index == 0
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
    }

    var answers: [String: Answer] = [:]
    /// Which identity each name was given, so it stays when names are added or lost.
    var identities: [String: UUID] = [:]
    /// Which one each name was given first. Two that were taken for one and are two again get their own back.
    var firstIdentities: [String: UUID] = [:]

    public init() {}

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
