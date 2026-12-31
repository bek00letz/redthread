import Foundation
import ProjectModel

/// A piece of text that find looks through, and what the author knows it as.
public final class FoundText: Sendable {
    public enum Kind: Hashable, Sendable {
        /// Words on the page.
        case words
        case title
        case sceneTitle(SceneID)
        /// - Parameter count: which one it is in its section, from 1.
        case footnote(FootnoteID, count: Int)
        case caption(PictureID)
    }

    public let place: TextPlace
    public let section: SectionID
    public let kind: Kind
    public let text: ExactString
    public let language: LanguageTag

    init(_ place: TextPlace, in section: SectionID, _ kind: Kind, _ text: ExactString, _ language: LanguageTag) {
        self.place = place
        self.section = section
        self.kind = kind
        self.text = text
        self.language = language
    }

    /// The titles of scenes are only in the sidebar.
    public var isOnPage: Bool { if case .sceneTitle = kind { false } else { true } }

    /// Every text of a section that can be seen in the app, in reading order. Notes, descriptions of pictures and what
    /// was kept of joined scenes are left out: something found there could not be shown.
    static func all(in section: ProjectSection, _ language: LanguageTag) -> (texts: [FoundText], notes: Int) {
        var texts: [FoundText] = [], notes = 0
        func add(_ place: TextPlace, _ kind: Kind, _ text: ExactString, _ language: LanguageTag) {
            if !text.isEmpty { texts.append(FoundText(place, in: section.id, kind, text, language)) }
        }
        /// - Parameter element: the footnote or picture on the page that this is in.
        func add(_ blocks: [TextBlock], _ element: Kind?, _ outer: LanguageTag) {
            for block in blocks {
                let own = block.header.language ?? outer
                add(.block(block.id), element ?? .words, ExactString(block.plainText), own)
                for inline in block.inlines {
                    switch inline {
                    case .text, .unknown: break
                    case .footnote(let note):
                        if element == nil { notes += 1 }
                        add(note.content, element ?? .footnote(note.id, count: notes), own)
                    case .picture(let picture): add(picture.caption, element ?? .caption(picture.id), own)
                    }
                }
            }
        }
        add(.sectionTitle(section.id), .title, section.title, language)
        add(section.opening, nil, language)
        for scene in section.scenes {
            add(.sceneTitle(scene.id), .sceneTitle(scene.id), scene.title, language)
            add(scene.blocks, nil, language)
        }
        return (texts, notes)
    }
}

/// One place where the words were found.
public struct FindMatch: Sendable, Identifiable {
    public struct ID: Hashable, Sendable {
        public let place: TextPlace
        public let start: Int
    }

    public let text: FoundText
    /// UTF-16 positions in that text.
    public let range: Range<Int>
    /// Which of `FindResult.spellings` it is.
    let spelling: Int

    public var id: ID { ID(place: text.place, start: range.lowerBound) }
}

public struct FindResult: Sendable {
    /// The words as they were found, such as "tide" and "Tide".
    struct Spelling: Hashable, Sendable {
        var words: String
        var language: LanguageTag
    }

    public struct Chapter: Sendable, Identifiable {
        public let id: SectionID
        /// "Chapter 3 · The crossing".
        public let name: String
        /// How many footnotes the book has before it.
        let notesBefore: Int
        public let matches: Range<Int>

        /// Where in the chapter something was found, or nil for ordinary words on the page.
        public func place(of match: FindMatch) -> String? {
            switch match.text.kind {
            case .words: nil
            case .title: "Title"
            case .sceneTitle: "Scene title"
            case .footnote(_, let count): "Footnote \((notesBefore + count).formatted())"
            case .caption: "Caption"
            }
        }
    }

    public let query: FindQuery
    /// Only those in which something was found, in reading order.
    public internal(set) var chapters: [Chapter] = []
    /// In reading order.
    public internal(set) var matches: [FindMatch] = []
    var spellings: [Spelling] = []

    public init(_ query: FindQuery) { self.query = query }

    public func index(of id: FindMatch.ID) -> Int? { matches.firstIndex { $0.id == id } }
    public func chapter(ofMatch index: Int) -> Chapter? { chapters.first { $0.matches.contains(index) } }

    /// Where the same places are in a newer result, after something was written around them. What was written over is gone.
    public func following(_ ids: Set<FindMatch.ID>, to new: FindResult) -> Set<FindMatch.ID> {
        if ids.isEmpty { return [] }
        let wanted = Set(ids.map(\.place))
        // There can be a hundred thousand. Those in one text stand together, so each text is asked about only once.
        func here(_ result: FindResult) -> (matches: [FindMatch], texts: [TextPlace: FoundText]) {
            var matches: [FindMatch] = [], texts: [TextPlace: FoundText] = [:], last: FoundText?, isWanted = false
            for match in result.matches {
                if match.text !== last {
                    last = match.text
                    isWanted = wanted.contains(match.text.place)
                    if isWanted { texts[match.text.place] = match.text }
                }
                if isWanted { matches.append(match) }
            }
            return (matches, texts)
        }
        let (matches, before) = here(self), (others, after) = here(new), there = Set(others.lazy.map(\.id))
        var shifts: [TextPlace: (head: Int, tail: Int, growth: Int)] = [:]
        for (place, old) in before {
            guard let new = after[place], new.text != old.text else { continue }
            let was = Array(old.text.string.utf16), now = Array(new.text.string.utf16)
            let head = zip(was, now).prefix { $0 == $1 }.count
            let tail = zip(was[head...].reversed(), now[head...].reversed()).prefix { $0 == $1 }.count
            shifts[place] = (head, was.count - tail, now.count - was.count)
        }
        var found: Set<FindMatch.ID> = []
        for match in matches where ids.contains(match.id) {
            var id = match.id
            if let shift = shifts[id.place], match.range.upperBound > shift.head {
                guard match.range.lowerBound >= shift.tail else { continue }
                id = FindMatch.ID(place: id.place, start: id.start + shift.growth)
            }
            if there.contains(id) { found.insert(id) }
        }
        return found
    }
}

/// Where the texts of a section are on its page.
public struct PagePlaces {
    private var blocks: [BlockID: (start: Int, block: TextBlock)] = [:]
    private var elements: [UUID: Int] = [:]
    /// The paragraphs of footnotes and captions, by the number or the picture they belong to.
    private var inner: [BlockID: Int] = [:]

    public init(_ section: ProjectSection) {
        var position = 0
        for block in section.blocks {
            blocks[block.id] = (position, block)
            for inline in block.inlines {
                switch inline {
                case .footnote(let note):
                    elements[note.id.uuid] = position
                    for block in note.content { inner[block.id] = position }
                case .picture(let picture):
                    elements[picture.id.uuid] = position
                    for block in picture.caption { inner[block.id] = position }
                case .text, .unknown: break
                }
                position += inline.length
            }
            position += 1
        }
    }

    /// The characters of the page that show a match. For a footnote that is its number, for a caption its picture. Nil for a
    /// title, and when the paragraph reads otherwise by now.
    public func range(of match: FindMatch) -> Range<Int>? {
        switch match.text.kind {
        case .words:
            guard case .block(let id) = match.text.place, let (start, block) = blocks[id],
                  ExactString(block.plainText) == match.text.text else { return nil }
            return (start + match.range.lowerBound)..<(start + match.range.upperBound)
        case .footnote(let id, _): return elements[id.uuid].map { $0..<($0 + 1) }
        case .caption(let id): return elements[id.uuid].map { $0..<($0 + 1) }
        case .title, .sceneTitle: return nil
        }
    }

    /// The same for words that something else than a search has found. Nil when the paragraph isn't in this section.
    public func range(of passage: Passage) -> Range<Int>? {
        if let position = inner[passage.block] { return position..<(position + 1) }
        guard let (start, block) = blocks[passage.block], passage.range.upperBound <= block.length else { return nil }
        return (start + passage.range.lowerBound)..<(start + passage.range.upperBound)
    }

    /// The same for many, in the order of the page. A footnote that holds several is there several times.
    public func all(_ matches: some Sequence<FindMatch>) -> [(match: FindMatch, range: Range<Int>)] {
        var places: [(match: FindMatch, range: Range<Int>)] = [], last: (text: FoundText, start: Int?)?
        for match in matches {
            guard case .words = match.text.kind else {
                if let range = range(of: match) { places.append((match, range)) }
                continue
            }
            // Many can be in one paragraph, which is compared only once.
            if last?.text !== match.text { last = (match.text, range(of: match).map { $0.lowerBound - match.range.lowerBound }) }
            if let start = last?.start { places.append((match, (start + match.range.lowerBound)..<(start + match.range.upperBound))) }
        }
        return places.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }
}
