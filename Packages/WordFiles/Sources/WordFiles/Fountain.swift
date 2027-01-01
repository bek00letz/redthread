import Foundation
import ProjectModel

// Fountain is a script as plain text: what a line is shows in how it is written, by the published rules at
// fountain.io/syntax. Writing and reading both ask here what a line would be taken for, so they can't disagree.

enum Fountain {
    struct Look: OptionSet, Hashable, Sendable {
        let rawValue: UInt8
        static let italic = Look(rawValue: 1), bold = Look(rawValue: 2), underline = Look(rawValue: 4)

        init(rawValue: UInt8) { self.rawValue = rawValue }
        init(_ styles: Set<InlineStyle>) {
            self = []
            for (style, look) in Self.styles where styles.contains(style) { insert(look) }
        }

        static let styles: [(InlineStyle, Look)] = [(.emphasis, .italic), (.strong, .bold), (.underline, .underline)]
        var inProject: Set<InlineStyle> { Set(Self.styles.filter { contains($0.1) }.map(\.0)) }
    }

    /// Scalars and not characters: an accent behind a `*` would make another character of it.
    struct Letter: Hashable, Sendable {
        var scalar: Unicode.Scalar
        var look: Look = []
        var isSpace: Bool { scalar.properties.isWhitespace }
    }

    // MARK: What a line is

    enum Kind: Hashable { case action, heading, cue, transition, centred, lyric, section, synopsis, pageBreak }

    /// - Parameter isAfterBlank: nothing stands right above it that it could belong to.
    /// - Parameter isBeforeBlank: nothing stands right below it.
    static func kind(of line: String, isAfterBlank: Bool, isBeforeBlank: Bool) -> Kind {
        let line = trimmed(line)
        switch line.unicodeScalars.first {
        case "=": return line.unicodeScalars.count >= 3 && line.unicodeScalars.allSatisfy { $0 == "=" } ? .pageBreak : .synopsis
        case "#": return .section
        case "~": return .lyric
        case "!", nil: return .action
        case ">" where endsCentred(line): return .centred
        default: break
        }
        guard isAfterBlank else { return .action }
        switch line.unicodeScalars.first {
        case ">": return .transition
        case "@": return line.unicodeScalars.count > 1 ? .cue : .action
        // "..." begins an action, and so does a full stop alone.
        case ".":
            if let next = line.unicodeScalars.dropFirst().first, next != ".", !next.properties.isWhitespace { return .heading }
        default: if isHeading(line) { return .heading }
        }
        // What stands in brackets behind a name may be in small letters: "ILSE (off)".
        guard isInCapitals(withoutBrackets(line)) else { return .action }
        if isBeforeBlank { return isInCapitals(line) && line.hasSuffix("TO:") ? .transition : .action }
        return .cue
    }

    /// `EXT/INT.` isn't in the rules, but people write it, and the app offers it too.
    private static func isHeading(_ line: String) -> Bool { line.prefixMatch(of: #/(?i)(int\.?/ext|ext\.?/int|i/e|int|ext|est)[. ]/#) != nil }
    private static func isInCapitals(_ words: String) -> Bool { words.contains(where: \.isLetter) && words == words.uppercased() }
    /// Counted by hand and not by a pattern, which would take minutes for a line of a hundred thousand brackets.
    private static func withoutBrackets(_ line: String) -> String {
        var result = String.UnicodeScalarView(), open: String.UnicodeScalarView?
        for letter in line.unicodeScalars {
            if open == nil, letter == "(" { open = .init() }
            if open == nil { result.append(letter) } else { open?.append(letter) }
            if letter == ")" { open = nil }
        }
        // What is never closed belongs to the words.
        if let open { result.append(contentsOf: open) }
        return String(result)
    }

    private static func endsCentred(_ line: String) -> Bool {
        line.unicodeScalars.count > 1 && line.unicodeScalars.last == "<" && !isEscaped(line.unicodeScalars.index(before: line.unicodeScalars.endIndex), in: line)
    }

    /// In a speech, a line in round brackets is an aside. "(Yes.) And no. (Well.)" is a line with two of them.
    static func isAside(_ line: String) -> Bool {
        let line = trimmed(line)
        guard line.unicodeScalars.count > 1, line.unicodeScalars.first == "(", line.unicodeScalars.last == ")" else { return false }
        var depth = 0, isClosedEarly = false
        for (place, letter) in line.unicodeScalars.enumerated() {
            if letter == "(" { depth += 1 } else if letter == ")" { depth -= 1 }
            if depth == 0, place < line.unicodeScalars.count - 1 { isClosedEarly = true }
        }
        return !(isClosedEarly && depth == 0)
    }

    /// A scene number at the end of a heading: `#12A#`.
    static func sceneNumber(in line: String) -> (range: Range<String.Index>, number: String)? {
        let scalars = line.unicodeScalars
        guard let last = scalars.lastIndex(where: { !$0.properties.isWhitespace }), scalars[last] == "#", last > scalars.startIndex,
              let first = scalars[..<last].lastIndex(of: "#"), !isEscaped(first, in: line) else { return nil }
        let number = scalars[scalars.index(after: first)..<last]
        guard !number.isEmpty, number.allSatisfy({ $0 == "." || $0 == "-" || $0.properties.isAlphabetic || $0.properties.numericType != nil }),
              let end = scalars[..<first].lastIndex(where: { !$0.properties.isWhitespace }) else { return nil }
        return (scalars.index(after: end)..<line.endIndex, String(number))
    }

    /// The name of an act, for a section of the file: "Act 2", "Act Two: The tide".
    static func isAct(_ words: String) -> Bool { HeadingWords.numbered(words, own: ["act": .act])?.role == .act }

    /// "Title: The tide", and the other things on a title page. Only these begin one: "FADE IN:" ends in a colon as well.
    static let titleKeys: Set<String> = ["title", "credit", "author", "authors", "source", "notes", "draft date", "date", "contact", "copyright"]
    static func titleEntry(_ line: String) -> (key: String, value: String)? {
        guard let first = line.unicodeScalars.first, !first.properties.isWhitespace, let colon = line.firstIndex(of: ":"), colon > line.startIndex else { return nil }
        return (trimmed(String(line[..<colon])), trimmed(String(line[line.index(after: colon)...])))
    }
    static func isTitleKey(_ key: String) -> Bool { titleKeys.contains(key.lowercased()) }

    static func trimmed(_ line: String) -> String { line.trimmingCharacters(in: .whitespacesAndNewlines) }
    static func isBlank(_ line: String) -> Bool { line.unicodeScalars.allSatisfy(\.properties.isWhitespace) }

    // MARK: Bold, italics and signs

    /// Behind a backslash these are only letters. The rules name the first two. The others are signs too where they stand.
    private static let signs: Set<Unicode.Scalar> = ["*", "_", "\\", "[", "/", "~", ".", "^", "#", "<"]

    /// Whether an odd number of backslashes stands before this place.
    static func isEscaped(_ place: String.Index, in line: String) -> Bool {
        var count = 0
        for letter in line.unicodeScalars[..<place].reversed() { if letter == "\\" { count += 1 } else { break } }
        return count % 2 == 1
    }

    /// A line as Fountain writes it. No sign in it means anything else than itself.
    static func written(_ letters: [Letter]) -> String {
        enum Piece { case letter(Unicode.Scalar), sign(String) }
        var pieces: [Piece] = [], look: Look = []
        for (letter, next) in zip(letters, settled(letters)) {
            let changed = look.symmetricDifference(next)
            let stars = String(repeating: "*", count: (changed.contains(.italic) ? 1 : 0) + (changed.contains(.bold) ? 2 : 0))
            let line = changed.contains(.underline) ? "_" : ""
            // Underline goes around the others.
            let sign = next.contains(.underline) ? line + stars : stars + line
            if !sign.isEmpty { pieces.append(.sign(sign)) }
            pieces.append(.letter(letter.scalar))
            look = next
        }
        let end = (look.contains(.italic) ? "*" : "") + (look.contains(.bold) ? "**" : "") + (look.contains(.underline) ? "_" : "")
        if !end.isEmpty { pieces.append(.sign(end)) }

        var result = String.UnicodeScalarView()
        for (index, piece) in pieces.enumerated() {
            guard case .letter(let letter) = piece else {
                if case .sign(let sign) = piece { result.append(contentsOf: sign.unicodeScalars) }
                continue
            }
            let isLast = index + 1 == pieces.count
            var next: Unicode.Scalar?, nextIsSign = false
            if !isLast {
                switch pieces[index + 1] {
                case .letter(let scalar): next = scalar
                case .sign(let sign): (next, nextIsSign) = (sign.unicodeScalars.first, true)
                }
            }
            let isSign = switch letter {
            case "*", "_": true
            case "\\": next.map(signs.contains) ?? false
            // "[[" would begin a note, and "/*" something to leave out.
            case "[": next == "[" && !nextIsSign
            case "/": next == "*" && nextIsSign
            default: false
            }
            if isSign { result.append("\\") }
            result.append(letter)
        }
        return String(result)
    }

    /// A star with a space inside it is only a star, so a space looks like the words on both sides.
    private static func settled(_ letters: [Letter]) -> [Look] {
        var result = letters.map(\.look), index = 0
        while index < letters.count {
            guard letters[index].isSpace else { index += 1; continue }
            let end = letters[index...].firstIndex { !$0.isSpace } ?? letters.count
            let around = index == 0 || end == letters.count ? [] : result[index - 1].intersection(result[end])
            for space in index..<end { result[space] = around.intersection(letters[space].look) }
            // Spaces between can differ. What one of them lacks, the ones behind it can't begin again.
            let common = result[index..<end].reduce(around) { $0.intersection($1) }
            for space in index..<end { result[space] = common }
            index = end
        }
        return result
    }

    /// The other way: the letters of a line and how they look.
    static func read(_ line: String) -> [Letter] {
        struct Run { var place: Int, count: Int, look: Look, canOpen: Bool, canClose: Bool, means: Look = [] }
        let raw = Array(line.unicodeScalars)
        var letters: [(place: Int, scalar: Unicode.Scalar)] = [], runs: [Run] = [], index = 0
        func isSpace(_ place: Int) -> Bool { !raw.indices.contains(place) || raw[place].properties.isWhitespace }
        while index < raw.count {
            if raw[index] == "\\", index + 1 < raw.count, signs.contains(raw[index + 1]) {
                letters.append((index, raw[index + 1]))
                index += 2
                continue
            }
            guard raw[index] == "*" || raw[index] == "_" else {
                letters.append((index, raw[index]))
                index += 1
                continue
            }
            let end = raw[index...].firstIndex { $0 != raw[index] } ?? raw.count, count = end - index
            let looks: [Look] = raw[index] == "_" ? [.underline] : [.italic, .bold, [.italic, .bold]]
            if count <= looks.count {
                runs.append(Run(place: index, count: count, look: looks[count - 1], canOpen: !isSpace(end), canClose: !isSpace(index - 1)))
            } else {
                for place in index..<end { letters.append((place, raw[place])) }
            }
            index = end
        }
        // Every sign needs its partner. One that has none is a letter.
        for look in [Look.italic, .bold, .underline] {
            var open: Int?
            for index in runs.indices where runs[index].look.contains(look) {
                if let start = open, runs[index].canClose {
                    runs[start].means.insert(look)
                    runs[index].means.insert(look)
                    open = nil
                } else if runs[index].canOpen {
                    open = index
                }
            }
        }
        var result: [Letter] = [], look: Look = [], next = letters[...]
        func add(until place: Int) {
            while let letter = next.first, letter.place < place {
                result.append(Letter(scalar: letter.scalar, look: look))
                next.removeFirst()
            }
        }
        for run in runs {
            add(until: run.place)
            let alone = run.look.subtracting(run.means)
            let count = alone == [.italic, .bold] ? 3 : alone == .bold ? 2 : alone.isEmpty ? 0 : 1
            result += Array(repeating: Letter(scalar: raw[run.place], look: look), count: count)
            look = look.symmetricDifference(run.means)
        }
        add(until: raw.count)
        return result
    }

    static func plain(_ line: String) -> String { read(line).words }
}

/// The first and last sign of a line, whatever accent stands behind it.
extension String {
    var firstSign: Unicode.Scalar? { unicodeScalars.first }
    var lastSign: Unicode.Scalar? { unicodeScalars.last }
    var withoutFirstSign: String { String(unicodeScalars.dropFirst()) }
    var withoutLastSign: String { String(unicodeScalars.dropLast()) }
}

extension [Fountain.Letter] {
    var words: String {
        var result = String.UnicodeScalarView()
        for letter in self { result.append(letter.scalar) }
        return String(result)
    }

    var isBlank: Bool { allSatisfy(\.isSpace) }

    /// Without the spaces at both ends.
    var trimmed: [Fountain.Letter] {
        guard let first = firstIndex(where: { !$0.isSpace }), let last = lastIndex(where: { !$0.isSpace }) else { return [] }
        return Array(self[first...last])
    }
}
