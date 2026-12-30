import Foundation
import ProjectModel

/// How words are counted, everywhere in the app.
///
/// A word is what stands between spaces or dashes and holds a letter or a number, the way people count:
/// "sea-wall" and "don’t" are one each. Writing without spaces between words is counted the way the system
/// divides it. Footnotes, titles and notes are not counted.
public enum Words {
    /// What counts towards the length of a book: the manuscript, not what is around it or not placed.
    static let zones: Set<OutlineZone> = [.body]

    public static func count(in project: Project) -> Int {
        OutlineZone.allCases.filter(zones.contains).reduce(0) { $0 + count(project.outline[$1], in: project) }
    }

    private static func count(_ nodes: [OutlineNode], in project: Project) -> Int {
        nodes.reduce(0) { sum, node in
            sum + (project.sections[node.section].map(count(in:)) ?? 0) + count(node.children, in: project)
        }
    }

    public static func count(in section: ProjectSection) -> Int {
        section.blocks.reduce(0) { $0 + count(in: $1.plainText) }
    }

    public static func count(in text: String) -> Int {
        var words = 0, hasLetter = false, isRunning = false
        var piece = String.UnicodeScalarView()
        func finish() {
            if isRunning { words += divided(String(piece)) } else if hasLetter { words += 1 }
            piece.removeAll(keepingCapacity: true)
            hasLetter = false
            isRunning = false
        }
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace || isDash(scalar) {
                finish()
                continue
            }
            piece.append(scalar)
            if !hasLetter { hasLetter = scalar.properties.isAlphabetic || scalar.properties.numericType != nil }
            if !isRunning { isRunning = scalar.value >= 0x0E00 && runsOn(scalar.value) }
        }
        finish()
        return words
    }

    private static func isDash(_ scalar: Unicode.Scalar) -> Bool { (0x2012...0x2015).contains(scalar.value) }

    /// Scripts that put no spaces between words: Thai, Lao, Burmese, Khmer, Japanese and Chinese.
    private static func runsOn(_ value: UInt32) -> Bool {
        switch value {
        case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF,
             0xF900...0xFAFF, 0x20000...0x3FFFF: true
        default: false
        }
    }

    private static func divided(_ text: String) -> Int {
        var count = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in count += 1 }
        return count
    }
}
