import Foundation
import Synchronization

/// The words books use for their own parts: "Chapter One", "Kapitel 4", "第三章", "Prologue".
///
/// Reading a file asks this to find the chapters, and the page asks it so that it does not say a number twice.
public enum HeadingWords {
    /// A line that begins with a word such as "Chapter" and its number.
    public struct Numbered: Hashable, Sendable {
        public let role: SectionRole
        /// The number is written in figures or Roman numerals.
        public let isInFigures: Bool
        /// Nothing comes after the number, or something sets it apart: "Part Two: The ledger".
        public let isSetApart: Bool
    }

    /// Whether a title already says which part of the book it is, so nobody has to be told again above it.
    ///
    /// "Chapter 3", "Part Two: The ledger", "IV" and "Prologue" do. "Seven bells" and "1984 was cold" do not: a number
    /// alone counts only when there is nothing else.
    public static func isSaid(in title: String, as role: SectionRole, language: LanguageTag) -> Bool {
        numbered(title, language: language, own: [role.name.string.lowercased(): role]) != nil
            || isNumber(title, language: language) || self.role(named: title) == role
    }

    /// The part a line names without a number, such as "Prologue" or "Epilogue: The boat".
    public static func role(named line: String) -> SectionRole? {
        let text = plain(line)
        if let role = named[text.trimmingCharacters(in: .punctuationCharacters)] { return role }
        guard let first = pieces(of: text).first, let role = named[first.text], [.prologue, .epilogue].contains(role),
              text[first.range.upperBound...].first == ":" else { return nil }
        return role
    }

    /// What a word such as "Chapter" or "Teil" counts.
    public static func role(counting word: String) -> SectionRole? { counted[plain(word)] }

    /// A word such as "Chapter" at the beginning, and its number.
    /// - Parameter language: where the number may be written in words. Without one only the most usual words are known.
    /// - Parameter own: words that also count in front of a number, in small letters.
    public static func numbered(_ line: String, language: LanguageTag? = nil, own: [String: SectionRole] = [:]) -> Numbered? {
        let text = plain(line)
        if let role = eastAsian(text) { return Numbered(role: role, isInFigures: true, isSetApart: true) }
        let pieces = pieces(of: text)
        guard pieces.count >= 2 else { return nil }
        if let role = counted[pieces[0].text] ?? own[pieces[0].text] {
            if isFigure(pieces[1].text) {
                return Numbered(role: role, isInFigures: true, isSetApart: isSetApart(text, after: pieces[1].range))
            }
            let words = pieces.dropFirst().map(\.text)
            guard let count = numberWords(startOf: words, language) ?? (usualNumbers.contains(words[0]) ? 1 : nil) else { return nil }
            return Numbered(role: role, isInFigures: false, isSetApart: isSetApart(text, after: pieces[count].range))
        }
        // "1. Kapitel" and "2. Bölüm: Tuz", but not "1. Book of hours".
        if let role = counted[pieces[1].text] ?? own[pieces[1].text], isFigure(pieces[0].text),
           text[pieces[0].range.upperBound...].first == ".", isSetApart(text, after: pieces[1].range) {
            return Numbered(role: role, isInFigures: true, isSetApart: true)
        }
        return nil
    }

    /// Whether a line is a number and nothing else.
    public static func isNumber(_ line: String, language: LanguageTag) -> Bool {
        let own = pieces(of: line), words = pieces(of: plain(line)).map(\.text)
        guard let first = own.first?.text else { return false }
        if own.count == 1 {
            // "IV" and "iv" are numbers. "Mix", "Liv" and "Vi" are a word and two names.
            let isOneCase = first.count == 1 || first == first.uppercased() || first == first.lowercased()
            if first.allSatisfy(\.isNumber) || isOneCase && isRoman(first.lowercased()) { return true }
        }
        return numberWords(startOf: words, language) == words.count
    }

    // MARK: Words

    private static let counted: [String: SectionRole] = {
        var words: [String: SectionRole] = [:]
        for word in ["chapter", "capitolul", "capitol", "kapitel", "chapitre", "capítulo", "capitulo", "capitolo", "глава",
                     "розділ", "rozdział", "kapitola", "hoofdstuk", "kapittel", "luku", "fejezet", "bölüm", "κεφάλαιο", "פרק", "فصل", "الفصل"] {
            words[word] = .chapter
        }
        for word in ["part", "partea", "teil", "partie", "parte", "часть", "частина", "część", "část", "deel", "del", "osa", "rész",
                     "kısım", "μέρος", "חלק", "جزء", "الجزء", "book", "cartea", "buch", "livre", "libro", "livro", "книга"] {
            words[word] = .part
        }
        return words
    }()

    private static let named: [String: SectionRole] = {
        var words: [String: SectionRole] = [:]
        let all: [(SectionRole, [String])] = [
            (.prologue, ["prologue", "prolog", "prólogo", "prologo", "пролог", "πρόλογος", "proloog", "פרולוג"]),
            (.epilogue, ["epilogue", "epilog", "épilogue", "epílogo", "epilogo", "эпилог", "епілог", "επίλογος", "epiloog", "אפילוג"]),
            (.dedication, ["dedication", "dedicație", "widmung", "dédicace", "dedicatoria", "dedica", "посвящение", "dedykacja"]),
            (.epigraph, ["epigraph", "epigraf", "épigraphe", "epígrafe", "эпиграф"]),
            (.foreword, ["foreword", "preface", "introduction", "prefață", "introducere", "vorwort", "einleitung", "préface",
                         "avant-propos", "prefacio", "prefazione", "предисловие", "przedmowa", "voorwoord"]),
            (.acknowledgements, ["acknowledgements", "acknowledgments", "mulțumiri", "danksagung", "remerciements",
                                 "agradecimientos", "agradecimentos", "ringraziamenti", "благодарности", "podziękowania", "dankwoord"]),
            (.notes, ["notes", "note", "anmerkungen", "notas", "примечания"]),
        ]
        for (role, names) in all { for name in names { words[name] = role } }
        return words
    }()

    /// The first few, and the ones that say "first" where a language does. The rest comes from the system.
    private static let usualNumbers: Set<String> = [
        "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "întâi", "întâia", "doua", "treia",
        "eins", "zwei", "drei", "un", "une", "deux", "trois", "première", "deuxième", "uno", "dos", "tres", "primera", "segunda",
        "первая", "вторая", "третья", "перша", "друга",
    ]

    /// Chinese, Japanese and Korean put the number in the middle.
    private static func eastAsian(_ text: String) -> SectionRole? {
        guard let first = text.first, "第제".contains(first) else { return nil }
        let rest = text.dropFirst().drop(while: \.isWhitespace), number = rest.prefix(while: \.isNumber)
        guard !number.isEmpty, let sign = rest[number.endIndex...].first(where: { !$0.isWhitespace }) else { return nil }
        return switch sign {
        case "章", "回", "장": .chapter
        case "部", "卷", "부": .part
        default: nil
        }
    }

    // MARK: Numbers

    /// How many of these words, from the first on, are a number written out: two for "twenty one salt".
    private static func numberWords(startOf words: [String], _ language: LanguageTag?) -> Int? {
        // The app's own words are English, so an English number is one in every book.
        let known = [language?.name.string, "en"].compactMap(\.self).map(writtenOut)
        return (1...max(1, min(words.count, 8))).last { count in
            let start = words.prefix(count).joined(separator: " ")
            return known.contains { $0.contains(start) }
        }
    }

    private static let writtenOut = Mutex<[String: Set<String>]>([:])

    /// The numbers a book could need, as the system writes them in this language.
    private static func writtenOut(_ language: String) -> Set<String> {
        writtenOut.withLock { known in
            if let words = known[language] { return words }
            let formatter = NumberFormatter()
            formatter.numberStyle = .spellOut
            formatter.locale = Locale(identifier: language)
            let words = Set((0...200).compactMap { formatter.string(from: $0 as NSNumber) }.map { number in
                pieces(of: plain(number)).map(\.text).joined(separator: " ")
            })
            known[language] = words
            return words
        }
    }

    private static func isFigure(_ word: String) -> Bool { word.allSatisfy(\.isNumber) || isRoman(word) }

    /// As far as chapters go. Beyond 399 there are only words such as "mix" and "dim".
    private static func isRoman(_ word: String) -> Bool {
        !word.isEmpty && word.wholeMatch(of: /c{0,3}(xc|xl|l?x{0,3})(ix|iv|v?i{0,3})/) != nil
    }

    // MARK: Reading a line

    private static func plain(_ line: String) -> String {
        // Some languages come with places to break a long number, which nobody sees.
        line.replacingOccurrences(of: "\u{AD}", with: "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// The words of a line. "Twenty-one" is two, "I’m" is one.
    private static func pieces(of text: String) -> [(text: String, range: Range<String.Index>)] {
        text.split { !($0.isLetter || $0.isNumber || "'’".contains($0)) }.map { (String($0), $0.startIndex..<$0.endIndex) }
    }

    private static func isSetApart(_ text: String, after range: Range<String.Index>) -> Bool {
        let rest = text[range.upperBound...]
        guard let next = rest.first(where: { !$0.isWhitespace }) else { return true }
        if next.isLetter || next.isNumber { return false }
        // "Part one-way" goes on.
        return !(rest.first == "-" && rest.dropFirst().first?.isLetter == true)
    }
}
