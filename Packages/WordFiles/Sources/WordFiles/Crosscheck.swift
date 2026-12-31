import Foundation

/// What another app says is in a document, before it made a Word file of it.
public struct OriginalWords: Hashable, Sendable {
    /// The running text. Nil if the app didn't say.
    public var text: String?
    /// The text of every box and shape beside it.
    public var boxes: [String]
    public var moviesAndSounds: Int

    public init(text: String? = nil, boxes: [String] = [], moviesAndSounds: Int = 0) {
        self.text = text
        self.boxes = boxes
        self.moviesAndSounds = moviesAndSounds
    }
}

extension WordManuscript {
    /// Compares a Word copy with what the app that made it says was there. Words the app left out without telling anyone
    /// are in the report then, like everything else that didn't come across.
    public mutating func check(against original: OriginalWords) throws {
        if original.text == nil, original.boxes.isEmpty { report.add(.notCompared) }
        var here = Pool()
        for (index, draft) in drafts.enumerated() { for line in draft.block.everyLine { here.add(line, from: index) } }
        for item in report.lines.flatMap(\.items) { for line in Pool.lines(item.text) { here.add(line, from: nil) } }

        let places = beginnings
        // Boxes first. Theirs are the words most often gone, and the text must not use up what belongs to them.
        let boxes = original.boxes.map(Pool.lines), text = Pool.lines(original.text ?? "")
        for line in (boxes.flatMap { $0 } + text) { here.want(line) }
        try here.settle()
        for box in boxes {
            let missing = box.filter { here.takeMissing($0) }
            if !missing.isEmpty { report.add(.leftOutBefore, text: missing.joined(separator: "\n")) }
        }
        var near: Int?
        for line in text {
            if here.takeMissing(line) {
                report.add(.leftOutBefore, at: near.map { WordReport.Place(paragraph: $0, near: places($0)) }, text: line)
            } else if let place = here.place(of: line) {
                near = place
            }
        }
        report.add(.moviesAndSounds, count: original.moviesAndSounds)
    }

    private var beginnings: (Int) -> String {
        let paragraphs = paragraphs
        return { WordManuscript.beginning(of: $0, in: paragraphs) }
    }
}

/// The lines of a Word copy, each to be found once. Only letters and digits are compared, because the two apps may differ
/// in spaces, quotation marks, and signs that stand for a picture.
private struct Pool {
    private var lines: [String: Int] = [:]
    private var places: [String: Int] = [:]
    private var wanted: [String: Int] = [:]
    private var order: [String] = []

    static func lines(_ text: String) -> [String] {
        text.split { $0.isNewline || $0 == "\u{2028}" || $0 == "\u{B}" || $0 == "\u{C}" }.map(String.init).filter { !bare($0).isEmpty }
    }

    private static func bare(_ line: String) -> String {
        String(line.precomposedStringWithCompatibilityMapping.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    mutating func add(_ line: String, from place: Int?) {
        let line = Self.bare(line)
        if line.isEmpty { return }
        if lines[line] == nil { order.append(line) }
        lines[line, default: 0] += 1
        if let place, places[line] == nil { places[line] = place }
    }

    mutating func want(_ line: String) { wanted[Self.bare(line), default: 0] += 1 }

    /// Afterwards `wanted` holds only what is nowhere.
    mutating func settle() throws {
        for (line, count) in wanted {
            let found = min(count, lines[line] ?? 0)
            if found == 0 { continue }
            wanted[line] = count - found
            lines[line]! -= found
        }
        // One app may divide where the other doesn't. Whatever is left is looked for inside what is left there.
        var rest = Data(order.flatMap { Array(repeating: $0, count: lines[$0] ?? 0) }.joined().utf8)
        // Some apps count the numbers of notes and lists among the words.
        var restWithoutDigits = Data(rest.filter { !(48...57).contains($0) })
        for (line, count) in wanted.sorted(by: { ($1.key.utf8.count, $0.key) < ($0.key.utf8.count, $1.key) }) where count > 0 {
            try stopIfCancelled()
            for _ in 0..<count {
                let letters = Data(line.utf8.filter { !(48...57).contains($0) })
                if let range = rest.range(of: Data(line.utf8)) {
                    rest.replaceSubrange(range, with: [10])
                    if !letters.isEmpty, let range = restWithoutDigits.range(of: letters) { restWithoutDigits.replaceSubrange(range, with: [10]) }
                } else if !letters.isEmpty, let range = restWithoutDigits.range(of: letters) {
                    restWithoutDigits.replaceSubrange(range, with: [10])
                } else {
                    continue
                }
                wanted[line]! -= 1
            }
        }
    }

    mutating func takeMissing(_ line: String) -> Bool {
        let line = Self.bare(line)
        guard let count = wanted[line], count > 0 else { return false }
        wanted[line] = count - 1
        return true
    }

    func place(of line: String) -> Int? { places[Self.bare(line)] }
}

extension DraftBlock {
    /// Every line in it: the paragraph, and each of its notes, captions and descriptions.
    fileprivate var everyLine: [String] {
        Pool.lines(plain) + inlines.flatMap { inline -> [String] in
            switch inline {
            case .text: []
            case .note(let blocks): blocks.flatMap(\.everyLine)
            case .picture(let picture): picture.caption.flatMap(\.everyLine) + Pool.lines(picture.alternativeText)
            }
        }
    }
}
