import Foundation
import ProjectModel

// Every name both directions must agree on is here, once.

/// Paragraph styles this package writes, and recognises again by name.
enum StyleName {
    static let sceneBreak = "Scene Break"
    static let sceneTitle = "Scene Title"
    static let privateNote = "Private Note"
    static let privateDecision = "Private Decision"
    /// For characters: the marks around a quote. The app puts them there, so an import leaves them out again.
    static let quotationMark = "Quotation Mark"

    /// Kinds of text and the style each becomes. A plain paragraph and headings have no entry.
    static let kinds: [(kind: BlockKind, style: String)] = [
        (.quote, "Quote"), (.epigraph, "Epigraph"), (.letter, "Letter"), (.verse, "Verse"),
        (.sceneHeading, "Scene Heading"), (.action, "Action"), (.cue, "Cue"), (.dialogue, "Dialogue"),
        (.parenthetical, "Parenthetical"), (.transition, "Transition"), (.stageDirection, "Stage Direction"),
    ]
    /// Only these mean the same in anybody's document. A novelist may well call an ordinary style "Dialogue".
    static let proseKinds: Set<BlockKind> = [.quote, .epigraph, .letter, .verse]

    /// For kinds a newer version added.
    static let otherPrefix = "Element "

    static func style(for kind: BlockKind) -> String? {
        if let known = kinds.first(where: { $0.kind == kind }) { return known.style }
        return isPlainName(kind.name.string, limit: 40) ? otherPrefix + kind.name.string : nil
    }

    static func isPlainName(_ name: String, limit: Int) -> Bool {
        (1...limit).contains(name.utf8.count) && name.utf8.allSatisfy {
            (0x61...0x7A).contains($0) || (0x30...0x39).contains($0) || $0 == 0x2D
        }
    }

    static func identifier(_ name: String) -> String { name.replacingOccurrences(of: " ", with: "") }
}

/// Word lets a place carry an invisible name. These say where sections and scenes begin, which the page alone
/// cannot: whether the text before the first break is a scene, or that a chapter without a title starts here.
/// They hold structure only, never words.
enum Mark: Hashable, Sendable {
    case section(zone: OutlineZone, depth: Int, isTitled: Bool, role: String)
    case scene
    case caption(picture: Int)
    case titles

    func name(_ number: Int) -> String {
        switch self {
        case .section(let zone, let depth, let isTitled, let role):
            let plain = StyleName.isPlainName(role, limit: 18) ? role.replacingOccurrences(of: "-", with: "_") : "other"
            return "_S\(number)_\(zone.rawValue)_\(depth)_\(isTitled ? "t" : "u")_\(plain)"
        case .scene: return "_Scene\(number)"
        case .caption(let picture): return "_Caption\(picture)"
        case .titles: return "_Titles\(number)"
        }
    }

    init?(_ name: String) {
        if name.hasPrefix("_Scene"), Int(name.dropFirst(6)) != nil { self = .scene; return }
        if name.hasPrefix("_Caption"), let number = Int(name.dropFirst(8)) { self = .caption(picture: number); return }
        if name.hasPrefix("_Titles") { self = .titles; return }
        let pieces = name.dropFirst().split(separator: "_", maxSplits: 4).map(String.init)
        guard name.hasPrefix("_S"), pieces.count == 5, Int(pieces[0].dropFirst()) != nil,
              let zone = OutlineZone(rawValue: pieces[1]), let depth = Int(pieces[2]), (0...1000).contains(depth)
        else { return nil }
        self = .section(
            zone: zone, depth: depth, isTitled: pieces[3] == "t",
            role: pieces[4].replacingOccurrences(of: "_", with: "-")
        )
    }
}

/// Word names languages with their country ("ro-RO"). Projects use the shortest name that means the same ("ro").
enum LanguageName {
    static func inWord(_ tag: LanguageTag) -> String {
        guard isSimple(tag.name.string) else { return tag.name.string }
        let full = Locale.Language(identifier: tag.name.string)
        let maximal = Locale.Language(identifier: full.maximalIdentifier)
        guard let language = maximal.languageCode?.identifier, let region = maximal.region?.identifier else {
            return tag.name.string
        }
        // The script is named only where it is not the usual one.
        let usual = Locale.Language(identifier: "\(language)-\(region)").maximalIdentifier
        let script = Locale.Language(identifier: usual).script
        if let own = maximal.script, own != script { return "\(language)-\(own.identifier)-\(region)" }
        return "\(language)-\(region)"
    }

    static func inProject(_ word: String) -> LanguageTag? {
        let name = word.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "_", with: "-")
        if name.isEmpty || name.lowercased() == "x-none" || name.lowercased() == "none" { return nil }
        guard isSimple(name) else { return LanguageTag(name: ExactString(name)) }
        let short = Locale.Language(identifier: name).minimalIdentifier
        return LanguageTag(name: ExactString(short.isEmpty ? name : short))
    }

    /// Whether text in this script can be in this language at all. Unknown means yes.
    static func script(of tag: String) -> String? {
        guard isSimple(tag) else { return nil }
        return Locale.Language(identifier: Locale.Language(identifier: tag).maximalIdentifier).script?.identifier
    }

    /// Letters, digits and hyphens starting with a real language code. Anything else is passed on untouched.
    private static func isSimple(_ tag: String) -> Bool {
        let first = tag.split(separator: "-").first ?? ""
        return (2...3).contains(first.count) && tag.utf8.count <= 20
            && tag.utf8.allSatisfy { $0 == 0x2D || (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) }
    }
}

enum Direction {
    /// Whether a letter is written from right to left. Nil for anything that has no direction of its own.
    static func isRightToLeft(_ scalar: Unicode.Scalar) -> Bool? {
        switch scalar.value {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF:
            scalar.properties.isAlphabetic ? true : nil
        default:
            scalar.properties.isAlphabetic ? false : nil
        }
    }

    static func startsRightToLeft(_ text: some Sequence<Unicode.Scalar>) -> Bool {
        for scalar in text { if let answer = isRightToLeft(scalar) { return answer } }
        return false
    }

    /// Cuts text where its direction turns, because Word wants to be told. Spaces and signs stay with what is before.
    static func pieces(_ text: String) -> [(text: String, isRightToLeft: Bool)] {
        guard text.unicodeScalars.contains(where: { isRightToLeft($0) == true }) else { return [(text, false)] }
        var result: [(text: String, isRightToLeft: Bool)] = []
        var piece = String.UnicodeScalarView()
        var current: Bool?
        for scalar in text.unicodeScalars {
            if let own = isRightToLeft(scalar), own != current {
                if let current {
                    result.append((String(piece), current))
                    piece = String.UnicodeScalarView()
                }
                current = own
            }
            piece.append(scalar)
        }
        result.append((String(piece), current ?? false))
        return result
    }
}
