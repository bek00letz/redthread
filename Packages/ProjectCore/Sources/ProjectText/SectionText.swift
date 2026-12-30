import AppKit
import ProjectModel

// The view of one section as AppKit attributed text.
//
// Every paragraph, the last one included, ends in one line break that carries the paragraph's tag. An empty
// paragraph therefore still has a character to hold its identity, and the string alone is enough to rebuild
// the section. Fonts, colours and spacing are for show: they are added by the caller and never read back.

extension NSAttributedString.Key {
    /// On every character of a paragraph, its line break included: which paragraph and scene it belongs to.
    public static let paragraphTag = NSAttributedString.Key("project.paragraph")
    /// Marks such as emphasis and language. Absent where there are none.
    public static let textMarks = NSAttributedString.Key("project.marks")
    /// On a single U+FFFC: the footnote, picture or unknown element it stands for.
    public static let textElement = NSAttributedString.Key("project.element")
}

/// AppKit merges neighbouring runs whose values are equal, so values are boxed with real equality.
public final class AttributeBox<Value: Hashable & Sendable>: NSObject, Sendable {
    public let value: Value

    public init(_ value: Value) {
        self.value = value
    }

    public override func isEqual(_ object: Any?) -> Bool {
        (object as? AttributeBox<Value>)?.value == value
    }

    public override var hash: Int { value.hashValue }
}

public struct ParagraphTag: Hashable, Sendable {
    public var block: BlockHeader
    /// Nil for the section's own opening.
    public var scene: SceneHeader?

    public init(block: BlockHeader, scene: SceneHeader?) {
        self.block = block
        self.scene = scene
    }
}

public enum SectionText {
    /// How things look. Whatever it returns is added to the text and ignored when reading.
    public typealias Appearance = (BlockHeader, Marks) -> [NSAttributedString.Key: Any]

    // MARK: Model to view

    public static func render(
        _ section: ProjectSection, appearance: Appearance = { _, _ in [:] }
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for block in section.opening { append(block, scene: nil, to: result, appearance) }
        for scene in section.scenes {
            for block in scene.blocks { append(block, scene: scene.header, to: result, appearance) }
        }
        return result
    }

    /// One paragraph with its line break, for a view that only redraws what changed.
    public static func render(
        _ block: TextBlock, in scene: SceneHeader?, appearance: Appearance = { _, _ in [:] }
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        append(block, scene: scene, to: result, appearance)
        return result
    }

    /// A fragment as text to insert. Its last line has no break after it.
    public static func render(
        _ fragment: Fragment, appearance: Appearance = { _, _ in [:] }
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for (index, line) in fragment.lines.enumerated() {
            let tag = line.header.map { AttributeBox(ParagraphTag(block: $0, scene: nil)) }
            for inline in line.inlines { append(inline, tag: tag, header: line.header, to: result, appearance) }
            if index < fragment.lines.count - 1 {
                result.append(NSAttributedString(string: "\n", attributes: tag.map { [.paragraphTag: $0] } ?? [:]))
            }
        }
        return result
    }

    private static func append(
        _ block: TextBlock, scene: SceneHeader?, to result: NSMutableAttributedString, _ appearance: Appearance
    ) {
        let tag = AttributeBox(ParagraphTag(block: block.header, scene: scene))
        for inline in block.inlines { append(inline, tag: tag, header: block.header, to: result, appearance) }
        var attributes = appearance(block.header, .none)
        attributes[.paragraphTag] = tag
        result.append(NSAttributedString(string: "\n", attributes: attributes))
    }

    private static func append(
        _ inline: Inline, tag: AttributeBox<ParagraphTag>?, header: BlockHeader?,
        to result: NSMutableAttributedString, _ appearance: Appearance
    ) {
        var marks = Marks.none
        var string = "\u{FFFC}"
        if case .text(let text, let own) = inline {
            marks = own
            string = text.string
        }
        var attributes = header.map { appearance($0, marks) } ?? [:]
        attributes[.paragraphTag] = tag
        if marks != .none { attributes[.textMarks] = AttributeBox(marks) }
        if inline.isElement { attributes[.textElement] = AttributeBox(inline) }
        result.append(NSAttributedString(string: string, attributes: attributes))
    }

    // MARK: View to model

    public struct Reading: Sendable {
        public var section: ProjectSection
        /// Halves of characters that no text can contain. Each became U+FFFD, the "unreadable" mark.
        public var brokenCharacters: Int
        /// Scenes whose text is all gone. Their titles and notes were kept on the scene before.
        public var joinedScenes: [SceneID]
    }

    /// Rebuilds a section from its text.
    ///
    /// The text decides words, marks, order and which paragraph is which. For everything else about a scene,
    /// paragraph or element the model's current version wins, because a view can hold an older copy.
    /// - Parameter elsewhere: identities used in the rest of the project.
    public static func read(
        _ text: NSAttributedString, into model: ProjectSection, elsewhere: Set<UUID> = [],
        ids: inout IdentityMaker
    ) -> Reading {
        var broken = 0
        let paragraphs = split(text, broken: &broken)

        var knownBlocks: [BlockID: BlockHeader] = [:]
        var knownElements: [UUID: Inline] = [:]
        for block in model.blocks {
            knownBlocks[block.id] = block.header
            for inline in block.inlines { if let id = inline.elementID { knownElements[id] = inline } }
        }
        var knownScenes: [SceneID: SceneHeader] = [:]
        for scene in model.scenes { knownScenes[scene.id] = scene.header }

        var reserved = elsewhere
        reserved.insert(model.id.uuid)
        reserved.formUnion(model.header.absorbedSections.map(\.id.uuid))
        var claims = IdentityClaims(used: reserved)

        // 1. A paragraph split in two has the same tag twice in a row. The first piece with text keeps it.
        var keeps = Array(repeating: false, count: paragraphs.count)
        var index = 0
        while index < paragraphs.count {
            var end = index + 1
            if let id = paragraphs[index].tag?.block.id {
                while end < paragraphs.count, paragraphs[end].tag?.block.id == id { end += 1 }
            }
            keeps[(index..<end).first { !paragraphs[$0].inlines.isEmpty } ?? index] = true
            index = end
        }

        // 2. Paragraphs, in order, into the opening and then scenes.
        var opening: [TextBlock] = []
        var scenes: [(source: SceneID, header: SceneHeader, blocks: [TextBlock])] = []
        var liveScenes: Set<SceneID> = []
        for (index, paragraph) in paragraphs.enumerated() {
            var header: BlockHeader
            if let tag = paragraph.tag {
                header = knownBlocks[tag.block.id] ?? tag.block
                header.id = keeps[index] ? claims.keepOrReplace(header.id, &ids) : ids.make()
            } else {
                header = BlockHeader(id: ids.make())
            }
            let inlines = paragraph.inlines.map { inline -> Inline in
                guard let id = inline.elementID else { return inline }
                return (knownElements[id] ?? inline).claimed(&claims, &ids)
            }
            let block = TextBlock(header: header, inlines: inlines)

            // Text without a tag, or tagged as opening after the first scene began, stays where it stands.
            if let tagged = paragraph.tag?.scene, tagged.id != scenes.last?.source {
                var sceneHeader = knownScenes[tagged.id] ?? tagged
                if elsewhere.contains(tagged.id.uuid) || !liveScenes.insert(tagged.id).inserted {
                    // A copy, or the rest of a scene that something was put in the middle of.
                    sceneHeader = SceneHeader(record: SceneRecord(id: ids.make()))
                }
                scenes.append((tagged.id, sceneHeader, [block]))
            } else if scenes.isEmpty {
                opening.append(block)
            } else {
                scenes[scenes.count - 1].blocks.append(block)
            }
        }

        // 3. Scenes with no text left. The scene before them takes over what the author said about them.
        var result = model
        var joined: [SceneID] = []
        var survivor: SceneID?
        for scene in model.scenes {
            if liveScenes.contains(scene.id) {
                survivor = scene.id
                continue
            }
            joined.append(scene.id)
            if let survivor, let index = scenes.firstIndex(where: { $0.header.id == survivor }) {
                scenes[index].header.absorb([scene.header])
            } else {
                result.header.absorbedScenes += scene.header.allRecords
            }
        }
        // A scene that came back, by undo in the view, is no longer part of another.
        result.header.absorbedScenes.removeAll { liveScenes.contains($0.id) }
        for index in scenes.indices {
            scenes[index].header.absorbed.removeAll { liveScenes.contains($0.id) || elsewhere.contains($0.id.uuid) }
        }

        if paragraphs.isEmpty, let first = model.blocks.first {
            opening = [TextBlock(header: first.header, inlines: [])]
        }
        result.setContent(
            opening: opening, scenes: scenes.map { ProjectScene(header: $0.header, blocks: $0.blocks) }
        )
        return Reading(section: result, brokenCharacters: broken, joinedScenes: joined)
    }

    /// Text on its way in from a view, as a fragment. It brings no paragraph or scene identities:
    /// moving those is what cut and paste in the model is for.
    public static func fragment(_ text: NSAttributedString) -> Fragment {
        var broken = 0
        var paragraphs = split(text, broken: &broken)
        if text.length == 0 || text.string.unicodeScalars.last.map(ParagraphBreak.isBreak) == true {
            paragraphs.append(Paragraph(tag: nil, inlines: []))
        }
        return Fragment(lines: paragraphs.map { paragraph in
            Fragment.Line(header: paragraph.tag?.block, inlines: paragraph.inlines)
        })
    }

    private struct Paragraph {
        var tag: ParagraphTag?
        var inlines: [Inline]
    }

    private static func split(_ text: NSAttributedString, broken: inout Int) -> [Paragraph] {
        let length = text.length
        var units = [unichar](repeating: 0, count: length)
        // Through a copy, because turning the text into a Swift string would already hide broken characters.
        NSMutableAttributedString(attributedString: text).mutableString
            .getCharacters(&units, range: NSRange(location: 0, length: length))

        var result: [Paragraph] = []
        var start = 0
        while start < length {
            var contentEnd = start
            while contentEnd < length, !isBreak(units[contentEnd]) { contentEnd += 1 }
            var next = min(contentEnd + 1, length)
            if contentEnd + 1 < length, units[contentEnd] == 0x0D, units[contentEnd + 1] == 0x0A { next += 1 }

            var tag: ParagraphTag?
            text.enumerateAttribute(.paragraphTag, in: NSRange(location: start, length: next - start)) { value, _, stop in
                if let box = value as? AttributeBox<ParagraphTag> {
                    tag = box.value
                    stop.pointee = true
                }
            }
            result.append(Paragraph(
                tag: tag, inlines: inlines(of: text, units, start..<contentEnd, broken: &broken)
            ))
            start = next
        }
        return result
    }

    private static func isBreak(_ unit: unichar) -> Bool {
        unit == 0x0A || unit == 0x0D || unit == 0x2029
    }

    private static func inlines(
        of text: NSAttributedString, _ units: [unichar], _ range: Range<Int>, broken: inout Int
    ) -> [Inline] {
        var result: [Inline] = []
        var position = range.lowerBound
        while position < range.upperBound {
            var run = NSRange()
            let attributes = text.attributes(
                at: position, longestEffectiveRange: &run,
                in: NSRange(location: position, length: range.upperBound - position)
            )
            var end = run.location + run.length
            // Attributes can change between the two halves of one character. The first half decides.
            if end < range.upperBound, UTF16.isLeadSurrogate(units[end - 1]), UTF16.isTrailSurrogate(units[end]) {
                end += 1
            }
            let marks = (attributes[.textMarks] as? AttributeBox<Marks>)?.value ?? .none
            let element = (attributes[.textElement] as? AttributeBox<Inline>)?.value

            var piece: [unichar] = []
            func finishPiece() {
                if piece.isEmpty { return }
                let string = String(decoding: piece, as: UTF16.self)
                broken += brokenHalves(in: piece)
                result.append(.text(ExactString(string), marks))
                piece = []
            }
            for unit in units[position..<end] {
                // Only the stand-in character is the element. Text typed next to it may have inherited the attribute.
                if let element, unit == 0xFFFC {
                    finishPiece()
                    result.append(element)
                } else {
                    piece.append(unit)
                }
            }
            finishPiece()
            position = end
        }
        return result
    }

    private static func brokenHalves(in units: [unichar]) -> Int {
        var count = 0
        var index = 0
        while index < units.count {
            if UTF16.isLeadSurrogate(units[index]), index + 1 < units.count, UTF16.isTrailSurrogate(units[index + 1]) {
                index += 2
                continue
            }
            if UTF16.isSurrogate(units[index]) { count += 1 }
            index += 1
        }
        return count
    }
}
