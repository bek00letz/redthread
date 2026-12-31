import Foundation

/// A passage of a decision in the first or last line of what was cut. Those lines become part of another paragraph when
/// they are pasted. The paragraphs between come back as themselves, and their passages with them.
package struct CutPassage: Hashable, Sendable {
    var decision: DecisionID
    /// Which of the decision's passages.
    var number: Int
    var isInLastLine: Bool
    /// UTF-16 positions in the line.
    var range: Range<Int>
}

extension Project {
    /// The passages that lie wholly within a range that is about to be cut.
    func passages(in range: Range<Int>, of section: ProjectSection, cutAs fragment: Fragment) -> [CutPassage] {
        var lines: [BlockID: (start: Int, length: Int, isLast: Bool)] = [:]
        for index in Set([0, fragment.lines.count - 1]) {
            let line = fragment.lines[index]
            guard let id = line.header?.id, let start = section.position(of: id) else { continue }
            let length = TextBlock(header: line.header!, inlines: line.inlines).length
            lines[id] = (index == 0 ? range.lowerBound - start : 0, length, index > 0)
        }
        return decisions.flatMap { decision in
            decision.passages.enumerated().compactMap { number, passage in
                guard let line = lines[passage.block], !passage.range.isEmpty, passage.range.lowerBound >= line.start,
                      passage.range.upperBound <= line.start + line.length, stillReads(passage) else { return nil }
                let range = passage.range.lowerBound - line.start..<passage.range.upperBound - line.start
                return CutPassage(decision: decision.id, number: number, isInLastLine: line.isLast, range: range)
            }
        }
    }

    /// Puts passages back on their words after a paste. One that has its words already stays, so a second paste is a copy.
    mutating func bringBack(_ passages: [CutPassage], pastedWith map: EditMap) {
        for cut in passages {
            guard let index = decisions.firstIndex(where: { $0.id == cut.decision }), decisions[index].passages.indices.contains(cut.number),
                  !stillReads(decisions[index].passages[cut.number]) else { continue }
            var passage = decisions[index].passages[cut.number]
            passage.block = cut.isInLastLine ? map.newEnd.block : map.newStart.block
            let start = cut.isInLastLine ? 0 : map.newStart.offset
            passage.range = start + cut.range.lowerBound..<start + cut.range.upperBound
            if stillReads(passage) { decisions[index].passages[cut.number] = passage }
        }
    }
}

extension CutPassage: Storable {
    package init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        decision = try fields.requiredIdentity("decision")
        number = try fields.integer("number") ?? 0
        isInLastLine = fields.value("last") == .bool(true)
        let from = try fields.integer("from") ?? 0, to = try fields.integer("to") ?? from
        guard from >= 0, to >= from else { throw FormatError(place: place, reason: "has an impossible range") }
        range = from..<to
    }

    package var json: JSON {
        var fields = FieldWriter()
        fields.set("decision", decision)
        fields.set("number", .integer(number))
        if isInLastLine { fields.set("last", .bool(true)) }
        fields.set("from", .integer(range.lowerBound))
        fields.set("to", .integer(range.upperBound))
        return fields.finish(JSONObject())
    }
}
