import Foundation

/// A place in the text that an author's decision is about.
///
/// It names a block and a range, and keeps the words as they were. If those words change, the passage
/// still points to where they stood, so the decision can be reviewed instead of being lost.
public struct Passage: Hashable, Sendable {
    public var block: BlockID
    /// UTF-16 positions inside the block.
    public var range: Range<Int>
    public var quote: ExactString
    public var extras: JSONObject

    public init(block: BlockID, range: Range<Int>, quote: ExactString, extras: JSONObject = JSONObject()) {
        self.block = block
        self.range = range
        self.quote = quote
        self.extras = extras
    }
}

/// What an edit did to positions, so passages can follow their words through splits, joins and deletions.
public struct EditMap: Hashable, Sendable {
    package struct Point: Hashable, Sendable {
        package var block: BlockID
        package var offset: Int
    }

    package var start: Point
    package var end: Point
    /// Blocks entirely inside the replaced range.
    package var removed: Set<BlockID>
    package var newStart: Point
    package var newStartLength: Int
    package var newEnd: Point
    /// Paragraphs that were cut whole. Passages in them wait for the paste instead of moving away.
    package var leaving: Set<BlockID> = []

    private enum Leaning { case before, after }

    private func moved(_ point: Point, _ leaning: Leaning) -> Point {
        if point.block == start.block,
           point.offset < start.offset || (point.offset == start.offset && leaning == .before) {
            return Point(block: newStart.block, offset: point.offset)
        }
        if point.block == end.block,
           point.offset > end.offset || (point.offset == end.offset && leaning == .after) {
            return Point(block: newEnd.block, offset: newEnd.offset + point.offset - end.offset)
        }
        if point.block == start.block || point.block == end.block || removed.contains(point.block) {
            return newStart
        }
        return point
    }

    public func moved(_ passage: Passage) -> Passage {
        if leaving.contains(passage.block) { return passage }
        let isEmpty = passage.range.isEmpty
        let low = moved(Point(block: passage.block, offset: passage.range.lowerBound), isEmpty ? .before : .after)
        let high = moved(Point(block: passage.block, offset: passage.range.upperBound), .before)
        var result = passage
        result.block = low.block
        // A passage split over two paragraphs stays with its beginning.
        let end = high.block == low.block ? high.offset : newStartLength
        result.range = low.offset..<max(low.offset, end)
        return result
    }
}

extension Passage: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        block = try fields.requiredIdentity("block")
        let from = try fields.integer("from") ?? 0
        let to = try fields.integer("to") ?? from
        guard from >= 0, to >= from else { throw FormatError(place: place, reason: "has an impossible range") }
        range = from..<to
        quote = try fields.text("quote") ?? ""
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("block", block)
        fields.set("from", .integer(range.lowerBound))
        fields.set("to", .integer(range.upperBound))
        fields.set("quote", text: quote)
        return fields.finish(extras)
    }
}

extension String {
    /// Where these words are, in UTF-16 units, if they are here exactly once.
    public func onlyPlace(of words: String) -> Range<Int>? {
        guard !words.isEmpty, let found = range(of: words, options: .literal),
              range(of: words, options: .literal, range: found.upperBound..<endIndex) == nil else { return nil }
        let low = found.lowerBound.utf16Offset(in: self)
        return low..<(low + words.utf16.count)
    }
}
