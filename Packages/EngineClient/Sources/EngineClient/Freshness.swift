import Foundation

extension Analysis {
    /// The findings that still hold in `snapshot`.
    ///
    /// The author keeps writing while the engine reads. A place whose words
    /// have changed or moved is dropped. A person or place keeps the mentions
    /// that are left; a finding that rests on a passage goes with any part of
    /// it, because half the evidence is not the evidence.
    public func current(in snapshot: Snapshot) -> Analysis {
        let text = BlockText(snapshot)
        var result = self
        result.revision = snapshot.revision
        result.people = people.compactMap { $0.keepingMentions(in: text) }
        result.places = places.compactMap { $0.keepingMentions(in: text) }
        result.others = others.compactMap { $0.keepingMentions(in: text) }
        result.unresolved = unresolved.compactMap { $0.keepingMentions(in: text) }
        result.facts = facts.filter { text.matches($0.spans) }
        result.dialogue = dialogue.filter { text.matches($0.spans) }
        result.events = events.filter { text.matches($0.spans) }
        result.warnings = warnings.filter { text.matches($0.spans) }
        return result
    }

    /// How many places the findings point at.
    public var spanCount: Int {
        let entities = (people + places + others).reduce(0) { $0 + $1.mentions.count }
        let names = unresolved.reduce(0) { $0 + $1.mentions.count }
        let findings = facts.map(\.spans) + dialogue.map(\.spans) + events.map(\.spans) + warnings.map(\.spans)
        return entities + names + findings.reduce(0) { $0 + $1.count }
    }
}

private protocol Mentioned {
    var mentions: [Span] { get set }
}

extension Analysis.Entity: Mentioned {}
extension Analysis.Unresolved: Mentioned {}

extension Mentioned {
    fileprivate func keepingMentions(in text: BlockText) -> Self? {
        var result = self
        result.mentions = mentions.filter { text.matches($0) }
        return result.mentions.isEmpty ? nil : result
    }
}

/// Block text by UTF-16 unit. Swift calls "é" equal in its one-character and
/// two-character forms; a position needs them told apart.
private struct BlockText {
    private struct Key: Hashable {
        var sectionID: String
        var blockID: String
    }

    private var blocks: [Key: [UInt16]] = [:]

    init(_ snapshot: Snapshot) {
        for section in snapshot.sections {
            for block in section.blocks {
                blocks[Key(sectionID: section.id, blockID: block.id)] = Array(block.text.utf16)
            }
        }
    }

    func matches(_ span: Span) -> Bool {
        guard let text = blocks[Key(sectionID: span.sectionID, blockID: span.blockID)],
            span.start16 >= 0, span.length16 > 0, span.start16 <= text.count - span.length16
        else { return false }
        return text[span.start16..<(span.start16 + span.length16)].elementsEqual(span.quote.utf16)
    }

    func matches(_ spans: [Span]) -> Bool {
        !spans.isEmpty && spans.allSatisfy { matches($0) }
    }
}
