import Foundation

/// How a line that is still being typed could go on: with a name that speaks in this script, a place it goes to or a time
/// of day it uses. Nothing is ever put in by itself.
public struct ScriptOffer: Hashable, Sendable {
    /// What it stands for, in the section: the letters typed so far, or none.
    public var range: Range<Int>
    /// What stands there once it is taken, written as it was the last time.
    public var words: String
    /// What is still missing behind the letters typed.
    public var rest: String
}

/// A heading and its parts: "int. ferry - night".
struct HeadingLine {
    /// Where the place begins, and where it ends. Nil without "int." or "ext.", because a heading can also be a sentence.
    var place: Range<String.Index>
    /// Where the time of day begins, once there is a dash before it.
    var time: String.Index?

    private static let openings = ["int./ext.", "ext./int.", "int/ext.", "ext/int.", "int.", "ext.", "i/e."]

    init?(_ text: String) {
        let small = text.lowercased()
        // Only for letters that keep their size, which these are.
        guard let opening = Self.openings.first(where: small.hasPrefix) else { return nil }
        let start = text.index(text.startIndex, offsetBy: opening.count), rest = text[start...]
        let first = rest.firstIndex { !$0.isWhitespace } ?? text.endIndex
        guard let dash = rest.indices.last(where: { "-–—".contains(text[$0]) && $0 > first && text[text.index(before: $0)].isWhitespace && Self.isEdge(text, after: $0) }) else {
            place = first..<text.endIndex
            return
        }
        let end = text[first..<dash].lastIndex { !$0.isWhitespace }.map(text.index(after:)) ?? first
        place = first..<end
        let behind = text.index(after: dash)
        time = text[behind...].firstIndex { !$0.isWhitespace } ?? text.endIndex
    }

    private static func isEdge(_ text: String, after dash: String.Index) -> Bool {
        let next = text.index(after: dash)
        return next == text.endIndex || text[next].isWhitespace
    }
}

/// Finds what to offer. Keeps what it read, because it is asked at every letter.
public struct ScriptOffers {
    /// What one section holds for the others, in the order it is read.
    private struct Known {
        var lines: [TextBlock]
        var names: [String] = [], places: [String] = [], times: [String] = []
    }
    private var known: [SectionID: Known] = [:]
    /// All of them together, worked out again only when a line of them changed.
    private var script = (order: [SectionID](), names: [String](), places: [String](), usedPlaces: [String](), times: [String]())

    public init() {}

    /// - Parameter position: where the caret is. Only at the end of a name or a heading there is something to offer.
    public mutating func offer(at position: Int, in id: SectionID, of project: Project) -> ScriptOffer? {
        let rules = ProjectForm.named(project.form)
        guard rules.isScript, let section = project.sections[id] else { return nil }
        var start = 0, found: (scene: [TextBlock], index: Int)?
        search: for blocks in [section.opening] + section.scenes.map(\.blocks) {
            for (index, block) in blocks.enumerated() {
                let end = start + block.length
                if end == position { found = (blocks, index); break search }
                if end > position { return nil }
                start = end + 1
            }
        }
        guard let (scene, index) = found else { return nil }
        let block = scene[index], typed = block.plainText
        switch block.kind {
        case .cue: return name(typed, in: scene[..<index], start, project, block.id)
        case .sceneHeading: return heading(typed, start, project, block.id)
        default: return nil
        }
    }

    private mutating func name(
        _ typed: String, in scene: ArraySlice<TextBlock>, _ start: Int, _ project: Project, _ own: BlockID
    ) -> ScriptOffer? {
        read(project, own)
        let here = Array(scene.lazy.filter { $0.kind == .cue }.compactMap(Self.name).reversed())
        guard !typed.isEmpty else {
            // Two people who talk take turns.
            guard let last = here.first, let other = here.first(where: { !Self.isSame($0, last) }) else { return nil }
            return ScriptOffer(range: start..<start, words: other, rest: other)
        }
        // Whoever spoke last is the least likely to go on.
        let last = here.first, ordered = here.filter { !Self.isSame($0, last ?? "") } + (last.map { [$0] } ?? [])
        return Self.offer(typed, start, [ordered, script.names])
    }

    private mutating func heading(_ text: String, _ start: Int, _ project: Project, _ own: BlockID) -> ScriptOffer? {
        guard let line = HeadingLine(text) else { return nil }
        read(project, own)
        let from = line.time ?? line.place.lowerBound, typed = String(text[from...])
        let offset = start + text[..<from].utf16.count
        // "int." and "ferry -" still want the space that belongs behind them.
        let space = from == text.endIndex && text.last?.isWhitespace == false ? " " : ""
        var offer: ScriptOffer?
        if line.time != nil {
            offer = typed.isEmpty ? script.times.first.map { ScriptOffer(range: offset..<offset, words: $0, rest: $0) } : Self.offer(typed, offset, [script.times])
        } else {
            let places = script.places
            offer = typed.isEmpty
                // Back to where it was before the last scene, or on in the only place there is.
                ? (places.last { !Self.isSame($0, places.last ?? "") } ?? places.last).map { ScriptOffer(range: offset..<offset, words: $0, rest: $0) }
                : Self.offer(typed, offset, [script.usedPlaces])
        }
        guard var offer else { return nil }
        offer.words = space + offer.words
        offer.rest = space + offer.rest
        return offer
    }

    /// The first that begins with what was typed. Nothing if that is one of them already.
    private static func offer(_ typed: String, _ start: Int, _ lists: [[String]]) -> ScriptOffer? {
        let all = lists.joined()
        if all.contains(where: { isSame($0, typed) }) { return nil }
        for words in all {
            guard let part = words.range(of: typed, options: [.anchored, .caseInsensitive]), part.upperBound < words.endIndex else { continue }
            return ScriptOffer(range: start..<start + typed.utf16.count, words: words, rest: String(words[part.upperBound...]))
        }
        return nil
    }

    private static func isSame(_ one: String, _ other: String) -> Bool { one.caseInsensitiveCompare(other) == .orderedSame }

    /// Each once, the most used first, and of those the latest. Written as most often.
    private static func mostUsed(_ words: [String]) -> [String] {
        var counts: [String: (count: Int, last: Int, words: String)] = [:]
        for (index, word) in words.enumerated() {
            let key = word.lowercased(), before = counts[key]
            // A script from elsewhere can have it in capitals. Typed as a name, it is a name.
            let isShouted = word == word.uppercased(), wasShouted = before.map { $0.words == $0.words.uppercased() } ?? true
            counts[key] = ((before?.count ?? 0) + 1, index, isShouted && !wasShouted ? before?.words ?? word : word)
        }
        return counts.values.sorted { ($0.count, $0.last) > ($1.count, $1.last) }.map(\.words)
    }

    /// Reads every section's names and places in the order of the script, without the line that is being typed.
    private mutating func read(_ project: Project, _ own: BlockID) {
        let order = project.outline.all
        var isSame = order == script.order
        for id in order {
            guard let section = project.sections[id] else { continue }
            var lines: [TextBlock] = []
            for block in section.opening where Self.counts(block, own) { lines.append(block) }
            for scene in section.scenes { for block in scene.blocks where Self.counts(block, own) { lines.append(block) } }
            if known[id]?.lines == lines { continue }
            isSame = false
            var new = Known(lines: lines)
            for line in lines {
                if line.kind == .cue {
                    if let name = Self.name(line) { new.names.append(name) }
                } else {
                    let text = line.plainText
                    guard line.holes.isEmpty, let heading = HeadingLine(text) else { continue }
                    if !heading.place.isEmpty { new.places.append(String(text[heading.place])) }
                    if let time = heading.time, time < text.endIndex { new.times.append(text[time...].trimmingCharacters(in: .whitespaces)) }
                }
            }
            known[id] = new
        }
        if isSame { return }
        known = known.filter { project.sections[$0.key] != nil }
        let all = order.compactMap { known[$0] }, places = all.flatMap(\.places)
        script = (order, Self.mostUsed(all.flatMap(\.names)), places, Self.mostUsed(places), Self.mostUsed(all.flatMap(\.times)))
    }

    private static func counts(_ block: TextBlock, _ own: BlockID) -> Bool {
        (block.kind == .cue || block.kind == .sceneHeading) && block.length > 0 && block.id != own
    }

    /// Who speaks, without what stands in brackets behind it: "Ilse (o.s.)". Nobody, while that is a hole.
    private static func name(_ block: TextBlock) -> String? {
        guard block.holes.isEmpty else { return nil }
        let name = block.plainText.prefix { !"(（\u{FFFC}".contains($0) }.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }
}

extension Project {
    /// Takes what was offered.
    /// - Returns: where the caret goes.
    public mutating func take(_ offer: ScriptOffer, in id: SectionID, ids: inout IdentityMaker) throws -> Int {
        try type(offer.words, replacing: offer.range, in: id, ids: &ids)
        return offer.range.lowerBound + offer.words.utf16.count
    }
}
