import Foundation
import ProjectModel

/// Someone or somewhere the memory found in a paragraph.
struct Named: Hashable, Sendable {
    var range: Range<Int>
    var item: ItemID
    var isPerson: Bool
    var isSure: Bool
}

/// One word, one number of several words, or one name.
struct Token: Sendable {
    enum Number: Sendable { case digits, words, ordinal }
    enum Whom: Hashable, Sendable { case person(ItemID), doubtful, pronoun, narrator }

    /// In lower case, with one kind of apostrophe and without an ending such as "'s".
    var key: String
    var range: Range<Int>
    /// The characters since the word before.
    var gap: String
    var ending: String?
    var isCapitalised: Bool
    var number: Int?
    var numberKind = Number.digits
    /// "1890s"
    var isDecade = false
    var whom: Whom?
    /// Part of a name, so not a word with a meaning of its own.
    var isName = false
    var isSpoken = false
    var startsSentence = false
    var sentence = 0
}

/// Cuts a paragraph into words, and joins the words of numbers and names.
struct Tokens {
    private let ready: ReadyLanguage
    private(set) var all: [Token] = []

    init(_ text: String, _ ready: ReadyLanguage, names: [Named]) {
        self.ready = ready
        all = words(text)
        joinNames(names)
        joinNumbers()
        markSpeech(text)
        markSentences()
    }

    private func words(_ text: String) -> [Token] {
        let scalars = Array(text.unicodeScalars)
        var result: [Token] = [], index = 0, offset = 0, gap = String.UnicodeScalarView()
        func isPart(_ scalar: Unicode.Scalar) -> Bool {
            scalar.properties.isAlphabetic || scalar.properties.numericType == .decimal
                || scalar.properties.generalCategory == .nonspacingMark
        }
        func isApostrophe(_ scalar: Unicode.Scalar) -> Bool { scalar == "'" || scalar == "\u{2019}" || scalar == "\u{02BC}" }
        while index < scalars.count {
            guard isPart(scalars[index]) else {
                gap.append(scalars[index])
                offset += UTF16.width(scalars[index])
                index += 1
                continue
            }
            let start = offset, first = scalars[index]
            var word = String.UnicodeScalarView(), end = offset
            var short: (key: String, end: Int)?
            while index < scalars.count {
                if isPart(scalars[index]) {
                    word.append(scalars[index])
                } else if isApostrophe(scalars[index]), index + 1 < scalars.count, isPart(scalars[index + 1]) {
                    short = (String(word), end)
                    word.append("\u{2019}")
                } else {
                    break
                }
                end += UTF16.width(scalars[index])
                index += 1
            }
            let whole = String(word).precomposedStringWithCanonicalMapping.lowercased()
            var token = Token(key: whole, range: start..<end, gap: String(gap), isCapitalised: first.properties.isUppercase)
            if let short {
                let tail = String(whole.split(separator: "\u{2019}").last ?? "")
                if ready.has("ending", tail) {
                    token.key = short.key.precomposedStringWithCanonicalMapping.lowercased()
                    token.range = start..<short.end
                    token.ending = tail
                }
            }
            readDigits(&token)
            if ready.has("pronoun", token.key) { token.whom = .pronoun }
            if ready.has("narrator", token.key), token.isCapitalised { token.whom = .narrator }
            result.append(token)
            gap = String.UnicodeScalarView()
            offset = end
        }
        return result
    }

    /// "1911", "3rd" and "1890s".
    private func readDigits(_ token: inout Token) {
        let digits = token.key.prefix { ("0"..."9").contains($0) }
        guard !digits.isEmpty, digits.count <= 4, let number = Int(digits), !token.gap.contains(where: { "$£€#".contains($0) }) else { return }
        let rest = String(token.key.dropFirst(digits.count))
        if rest.isEmpty {
            token.number = number
            token.isDecade = token.ending == "s" && digits.count == 4 && number % 10 == 0
        } else if rest == "s", digits.count == 4, number % 10 == 0 {
            token.number = number
            token.isDecade = true
        } else if ready.has("ordinalEnding", rest) {
            token.number = number
            token.numberKind = .ordinal
        }
    }

    /// Puts tokens from an index on into the one before them.
    private mutating func join(_ range: Range<Int>) {
        all[range.lowerBound].range = all[range.lowerBound].range.lowerBound..<all[range.upperBound - 1].range.upperBound
        all[range.lowerBound].ending = all[range.upperBound - 1].ending
        all.removeSubrange((range.lowerBound + 1)..<range.upperBound)
    }

    private mutating func joinNames(_ names: [Named]) {
        guard !names.isEmpty else { return }
        for name in names.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
            guard let first = all.firstIndex(where: { $0.range.overlaps(name.range) }),
                  let last = all.lastIndex(where: { $0.range.overlaps(name.range) }) else { continue }
            if name.isSure {
                join(first..<(last + 1))
                all[first].isName = true
                all[first].number = nil
                all[first].whom = name.isPerson ? .person(name.item) : nil
            } else if name.isPerson {
                for index in first...last { all[index].whom = .doubtful }
            }
        }
    }

    private mutating func joinNumbers() {
        var index = 0
        while index < all.count {
            defer { index += 1 }
            // "1,200" is neither 1 nor 200.
            if index > 0, all[index].number != nil, all[index - 1].range.upperBound + 1 == all[index].range.lowerBound,
               [",", "."].contains(all[index].gap), all[index - 1].key.last?.isNumber == true {
                all[index].number = nil
                all[index - 1].number = nil
            }
            guard let first = number(at: index) else { continue }
            var (value, end) = (first.value, first.end)
            // "Nineteen eleven" is a year.
            if !first.isOrdinal, (13...20).contains(value), let rest = number(at: end), !rest.isOrdinal, (10...99).contains(rest.value),
               joins(end) {
                (value, end) = (value * 100 + rest.value, rest.end)
            }
            join(index..<end)
            all[index].number = value
            all[index].numberKind = first.isOrdinal ? .ordinal : .words
        }
    }

    /// The number written in words at an index: "thirty-four", "nineteen hundred and four", "twenty-first".
    private func number(at start: Int) -> (value: Int, end: Int, isOrdinal: Bool)? {
        var sum: Int?, index = start
        /// Whether a number may follow the ones before it, as "one" follows "twenty".
        func follows(_ next: Int) -> Bool {
            guard let sum else { return true }
            return next < 100 && sum % 100 == 0 || sum < 10 && next >= 20 && next < 100 && all[index].gap.contains("-") || next < 10 && sum % 10 == 0 && sum % 100 >= 20
        }
        while index < all.count, !all[index].isName, index == start || joins(index) {
            var at = index
            // "One hundred and four", and "three-and-twenty" with its hyphens.
            if let sum, sum % 100 == 0 || sum < 10 && all[at].gap == "-", ready.has("numberJoin", all[at].key), at + 1 < all.count, joins(at + 1) { at += 1 }
            guard index == at || ready.has("cardinal", all[at].key) || ready.has("ordinalWord", all[at].key) else { break }
            if let next = ready.value("cardinal", all[at].key) {
                if next >= 100 {
                    guard at == index, sum ?? 1 < next else { break }
                    sum = (sum ?? 1) * next
                } else {
                    guard follows(next) else { break }
                    sum = (sum ?? 0) + next
                }
            } else if let next = ready.value("ordinalWord", all[at].key), follows(next) {
                return ((sum ?? 0) + next, at + 1, true)
            } else {
                break
            }
            index = at + 1
        }
        return sum.map { ($0, index, false) }
    }

    /// Whether only a space, a hyphen or the full stop of an abbreviation stands before a word.
    func joins(_ index: Int, _ join: ReadyLanguage.Join = .plain) -> Bool {
        guard index > 0, index < all.count else { return false }
        let gap = all[index].gap.trimmingCharacters(in: .whitespaces)
        switch join {
        case .plain:
            guard !all[index].gap.isEmpty else { return false }
            return gap.isEmpty || ["-", "\u{2010}", "\u{2011}"].contains(gap) || gap == "." && isAbbreviation(index - 1)
        case .comma: return gap == ","
        case .slash: return gap == "/"
        case .colon: return gap == ":" && all[index].gap == gap
        }
    }

    private func isAbbreviation(_ index: Int) -> Bool {
        let token = all[index]
        return ready.has("abbreviation", token.key) || token.key.count == 1 && token.isCapitalised && token.whom != .narrator
    }

    // MARK: Speech and sentences

    /// Marks what stands in quotation marks. When a mark is never closed, the rest of the paragraph counts as speech.
    private mutating func markSpeech(_ text: String) {
        if let first = text.first(where: { !$0.isWhitespace }), "—–".contains(first) {
            for index in all.indices { all[index].isSpoken = true }
            return
        }
        var open: Character?
        for index in all.indices {
            let gap = Array(all[index].gap)
            for (place, mark) in gap.enumerated() {
                switch mark {
                case "“", "”", "«", "»", "\"", "„":
                    if open == nil { open = mark } else if mark != "“" || open == "„" { open = nil }
                case "‘", "'":
                    // "The summer of '42" opens nothing.
                    if open == nil, place == gap.count - 1, all[index].number == nil { open = "‘" } else if open == "‘", place == 0 { open = nil }
                case "’":
                    if open == "‘", place == 0 { open = nil }
                default: break
                }
            }
            all[index].isSpoken = open != nil
        }
    }

    private mutating func markSentences() {
        var sentence = 0
        for index in all.indices {
            let gap = all[index].gap
            let isStart = index == 0 || gap.contains { "!?…“„«\"\u{2028}".contains($0) }
                || gap.contains(".") && !isAbbreviation(index - 1)
            if isStart, index > 0 { sentence += 1 }
            all[index].startsSentence = isStart
            all[index].sentence = sentence
        }
    }
}
