import Foundation
import NaturalLanguage
import StoryMemory

/// Words of a passage that look like a name and are on no list yet. A model reading a passage once leaves some out,
/// mostly the short forms, so it is asked about exactly these.
enum LeftOut {
    /// More than this in a few paragraphs are not names but a way of writing.
    private static let most = 16
    /// In these every noun has a capital, so a capital says little.
    private static let capitalNouns: Set<String> = ["de", "lb"]
    /// The point after these does not end a sentence or a name.
    private static let shortened: Set<String> = ["Mr", "Mrs", "Ms", "Dr", "St", "Prof", "Sgt", "Capt", "Lt", "Col", "Gen", "Rev", "Fr", "Hr"]

    static func words(in passage: String, after names: [Suggestion.Name], language: String) -> [String] {
        let named = names.flatMap { ranges(of: $0.written, in: passage) }
        let tagger = NLTagger(tagSchemes: [.nameTypeOrLexicalClass])
        tagger.string = passage
        tagger.setLanguage(NLLanguage(String(language.prefix(2))), range: passage.startIndex..<passage.endIndex)
        let needsTag = capitalNouns.contains(String(language.prefix(2)))

        var found: [String] = [], run: Range<String.Index>?
        func close() {
            defer { run = nil }
            guard let range = run else { return }
            let words = String(passage[range])
            if !found.contains(words) { found.append(words) }
        }
        passage.enumerateSubstrings(in: passage.startIndex..<passage.endIndex, options: .byWords) { word, range, _, _ in
            guard let word, let range = nameLike(word, range, in: passage), !named.contains(where: { $0.overlaps(range) }) else { return close() }
            let tag = tagger.tag(at: range.lowerBound, unit: .word, scheme: .nameTypeOrLexicalClass).0
            let isName = [.personalName, .placeName, .organizationName].contains(tag)
            // A capital at the beginning of a sentence says nothing by itself.
            guard isName || (!needsTag && !opensSentence(range.lowerBound, in: passage)) else { return close() }
            let between = run.map { passage[$0.upperBound..<range.lowerBound] }
            let isOne = between == " " || (between == ". " && shortened.contains(String(passage[run!].split(separator: " ").last ?? "")))
            if let open = run, isOne { run = open.lowerBound..<range.upperBound } else {
                close()
                run = range
            }
        }
        close()
        // Part of a name that is on the list, standing alone, is asked about too. "Maud had seen it."
        for part in Set(names.flatMap { $0.written.split(separator: " ").map(String.init) }).sorted()
        where part.count > 1 && part.first!.isUppercase && !part.hasSuffix(".") && !found.contains(part) && !names.contains(where: { $0.written == part }) {
            if ranges(of: part, in: passage).contains(where: { range in !named.contains { $0.overlaps(range) } }) { found.append(part) }
        }
        // "The inspector" after Inspector Quist. Whether he is meant is for the model to say.
        for name in names where name.kind == .person {
            let words = name.written.split(separator: " ")
            guard words.count > 1, words[0].first!.isUppercase, !words[0].hasSuffix(".") else { continue }
            for title in ["the " + words[0].lowercased(), "The " + words[0].lowercased()]
            where !found.contains(title) && !names.contains(where: { $0.written.lowercased() == title.lowercased() }) && !ranges(of: title, in: passage).isEmpty {
                found.append(title)
                break
            }
        }
        return Array(found.prefix(most))
    }

    /// The part of a word that may be a name: "Beth" of "Beth's" and "Alma" of "l'Alma", but nothing of "C'était".
    private static func nameLike(_ word: String, _ range: Range<String.Index>, in passage: String) -> Range<String.Index>? {
        var range = range
        if let mark = passage[range].firstIndex(where: { "'’".contains($0) }) {
            let rest = passage[passage.index(after: mark)..<range.upperBound]
            if rest.lowercased() == "s" { range = range.lowerBound..<mark }
            else if passage[range].first!.isLowercase { range = rest.startIndex..<range.upperBound }
            else if rest.first?.isUppercase != true { return nil }
        }
        return passage[range].count > 1 && passage[range].first!.isUppercase ? range : nil
    }

    private static func ranges(of words: String, in passage: String) -> [Range<String.Index>] {
        var result: [Range<String.Index>] = [], rest = passage.startIndex..<passage.endIndex
        while let next = passage.range(of: words, range: rest) {
            result.append(next)
            rest = next.upperBound..<passage.endIndex
        }
        return result
    }

    private static func opensSentence(_ index: String.Index, in passage: String) -> Bool {
        guard let last = passage[..<index].last(where: { !$0.isWhitespace && !"“\"‘'«„(–—".contains($0) }) else { return true }
        let isAfterQuote = passage[..<index].last.map { "“\"‘«„".contains($0) } ?? false
        return ".!?…:\n”".contains(last) || isAfterQuote || passage[..<index].last { $0 != " " }?.isNewline == true
    }
}
