import Foundation
import LanguageModels
import NaturalLanguage
import ProjectModel
import StoryMemory

/// What a version has to keep to. A model is told the same, and this is here because being told isn't enough.
enum WordingRules {
    /// Why a version isn't shown.
    enum Fault: Error, Hashable {
        case empty
        /// It is what the author wrote.
        case same
        case tooLong
        /// A line break, a hole, a footnote or a picture is gone, or stands in another order.
        case signs
        case language
        case names([String])
        case numbers([String])
        /// Something is spoken that wasn't, or the other way round, or somebody talks another way.
        case speech
        /// Hardly a word of it is the author's.
        case ofItsOwn
    }

    /// "A little": a fifth, and room for a longer word where there are only one or two.
    static func most(_ count: Int) -> Int { count + max(20, count / 5) }

    /// The version as it would stand in the text, or why it can't.
    static func check(_ version: String, for words: SelectedWords) throws(Fault) -> String {
        let version = fitted(version, words), original = words.text
        guard version.contains(where: \.isLetter) else { throw .empty }
        if version == original { throw .same }
        guard version.count <= most(original.count) else { throw .tooLong }
        guard signs(version, words) == signs(original, words) else { throw .signs }

        let strange = StrangeNames.find(in: version, given: words.given, names: words.known, language: words.language)
        guard strange.isEmpty else { throw .names(strange) }
        let given = numbers(in: words.given), new = numbers(in: version).subtracting(given)
        guard new.isEmpty else { throw .numbers(new.sorted()) }
        guard isSameLanguage(version, words) else { throw .language }
        try checkSpeech(version, words)

        // Another word for one or two has none of them. Of whole sentences something is left.
        let before = stems(original), after = stems(version)
        if before.count >= 8, after.count(where: Set(before).contains) * 3 < after.count { throw .ofItsOwn }
        return version
    }

    // MARK: Putting it in its place

    /// Small things that models do their own way and the author did theirs: the kind of quotation marks, the capital at the
    /// beginning and the full stop at the end.
    private static func fitted(_ version: String, _ words: SelectedWords) -> String {
        let original = words.text
        var version = version.trimmingCharacters(in: .whitespaces)
        // Marks around all of it that only say "this is the version".
        if let first = version.first, let last = version.last, version.count > 2, Speech.marks.contains(first), Speech.marks.contains(last),
           marks(version).count == marks(original).count + 2, original.first.map(Speech.marks.contains) != true || original.last.map(Speech.marks.contains) != true {
            version = String(version.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        let own = marks(original)
        if marks(version).count == own.count {
            var rest = own[...]
            version = String(version.map { Speech.marks.contains($0) ? rest.removeFirst() : $0 })
        }
        let apostrophe: Character = (original + words.before + words.after).first { $0 == "'" || $0 == "’" } ?? "’"
        version = String(version.map { $0 == "'" || $0 == "’" ? apostrophe : $0 })

        let ends: Set<Character> = [".", "!", "?", "…"]
        if let last = original.last, let new = version.last {
            if !ends.contains(last), !Speech.marks.contains(last), new == "." { version.removeLast() }
            if ends.contains(last), new.isLetter || new.isNumber { version.append(last) }
        }
        // In the middle of a sentence. A name keeps its capital, because it has one in the text as well.
        if let first = original.first, first.isLowercase, let new = version.first, new.isUppercase,
           let word = Words.read(version).first, word.key != "I", Quote.places(of: word.key, in: words.given).isEmpty {
            version = version.prefix(1).lowercased() + version.dropFirst()
        }
        if let first = original.first, first.isUppercase, let new = version.first, new.isLowercase { version = version.prefix(1).uppercased() + version.dropFirst() }
        return version
    }

    private static func marks(_ text: String) -> [Character] { text.filter(Speech.marks.contains) }

    // MARK: What has to stay

    /// Line breaks, ends of paragraphs, and what the model doesn't see, in their order.
    private static func signs(_ text: String, _ words: SelectedWords) -> [String] {
        let kept = Set(words.parts.flatMap(\.kept.keys))
        return text.matches(of: /\[\d{1,6}\]|⏎|¶/).map { String($0.output) }.filter { kept.contains($0) || $0.count == 1 }
    }

    private static func numbers(in text: String) -> Set<String> {
        Set(Words.read(text.replacing(/\[\d{1,6}\]/, with: "")).map { $0.key.lowercased() }.filter { $0.contains(where: \.isNumber) || numberWords.contains($0) })
    }

    /// Only English has them here. In other languages a number counts if it is written in digits.
    private static let numberWords: Set<String> = [
        "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen",
        "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand", "million", "dozen", "twice",
    ]

    /// Enough of a word to know it again with another ending.
    private static func stems(_ text: String) -> [String] { Words.read(text).map { String($0.key.lowercased().prefix(4)) } }

    private static func isSameLanguage(_ version: String, _ words: SelectedWords) -> Bool {
        func isLatin(_ text: String) -> Set<Bool> { Set(text.unicodeScalars.filter(\.properties.isAlphabetic).map { $0.value < 0x250 || (0x1E00...0x1EFF).contains($0.value) }) }
        guard isLatin(version).isSubset(of: isLatin(words.given)) else { return false }
        // A few words can be taken for anything.
        guard Words.read(version).count >= 5 else { return true }
        func likely(_ text: String) -> [NLLanguage: Double] {
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            return recognizer.languageHypotheses(withMaximum: 8)
        }
        guard let own = likely(words.given).max(by: { $0.value < $1.value })?.key else { return true }
        let now = likely(version)
        return !now.contains { $0.key != own && $0.value > 0.8 } || now[own] ?? 0 > 0.1
    }

    /// As much is spoken as before, and whoever says "don’t" goes on saying it. Only English can be written both ways, so only
    /// there the way of talking shows.
    private static func checkSpeech(_ version: String, _ words: SelectedWords) throws(Fault) {
        func paragraphs(_ text: String) -> [Substring] { text.split(separator: SelectedWords.paragraph) }
        let old = paragraphs(words.text), new = paragraphs(version)
        guard old.count == new.count, zip(old, new).allSatisfy({ marks(String($0)) == marks(String($1)) }) else { throw .speech }
        guard words.language.description.lowercased().hasPrefix("en") else { return }
        for (part, (old, new)) in zip(words.parts, zip(old, new)) {
            let before = Speech.loose(Speech.parts(of: String(old), isOpen: part.isInSpeech).spoken), after = Speech.loose(Speech.parts(of: String(new), isOpen: part.isInSpeech).spoken)
            if after.loose * 2 < before.loose { throw .speech }
            // Somebody who speaks like a book doesn't begin to shorten.
            if before.loose == 0, before.all >= 6, after.loose > 0 { throw .speech }
        }
    }
}
