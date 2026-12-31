import Foundation
import ProjectModel
import StoryMemory

extension Search {
    /// What the new name breaks beside the words that change, and in what is spelled from the old one.
    func nearby(_ entries: [RenamePlan.Entry]) -> [Nearby] {
        var result: [Nearby] = []
        let byPlace = Dictionary(grouping: entries.filter { $0.new != nil }, by: \.place)
        let full = patterns.first { $0.form.role == .full && $0.form.new != nil }
        let initials = full.map { $0.words.compactMap(\.key.first).map(String.init) } ?? []
        let newInitials = full?.form.new.map { Words.read($0).compactMap(\.key.first).map(String.init) } ?? []
        let spelled = patterns.filter { $0.words.count == 1 && $0.form.new != nil && $0.words[0].key.count > 2 }.map { $0.words[0].key.lowercased() }
        let added = newPatterns
        for text in project.texts where text.world ?? world == world {
            // A card or an answer is no prose.
            switch text.place {
            case .itemName, .itemOtherName, .decisionName, .worldName: continue
            default: break
            }
            guard let language = languages[RenameLanguage.code(text.language.name.string)], !language.namesTakeEndings else { continue }
            let plain = text.text.string, words = Words.read(plain), here = byPlace[text.place] ?? []
            func add(_ kind: Nearby.Kind, _ range: Range<Int>) {
                let found = Nearby(kind: kind, place: text.place, section: text.section, range: range, words: plain.words(at: range))
                if !result.contains(found) { result.append(found) }
            }
            func range(_ from: Int, _ to: Int) -> Range<Int> { words[from].range.lowerBound..<words[to].end }

            // The old name in letters.
            for at in words.indices where words[at].key.count == 1 && (at == 0 || words[at - 1].key.count > 1) {
                var end = at
                while end + 1 < words.count, words[end + 1].key.count == 1, words[end + 1].gap.count < 3,
                      end == at || words[end + 1].gap == words[at + 1].gap { end += 1 }
                let letters = words[at...end].map(\.key)
                if letters.count > 2, spelled.contains(letters.joined().lowercased()) { add(.spelledOut, range(at, end)) }
                guard initials.count > 1, initials != newInitials else { continue }
                // "M. V. I had" goes on after the initials.
                if letters.starts(with: initials) { add(.initials, range(at, at + initials.count - 1)) }
                if letters == [initials[0]], words[at].isCapitalised, let entry = here.first(where: { end + 1 < words.count && $0.range.contains(words[end + 1].range.lowerBound) }),
                   words[end + 1].gap.first == "." { add(.initials, words[at].range.lowerBound..<entry.range.upperBound) }
            }
            for word in words where initials.count > 1 && initials != newInitials && word.key == initials.joined() { add(.initials, word.range) }

            // The new name, where nobody the memory knows has it.
            for at in words.indices {
                if let hit = Self.hit(added, words, at), hit.letters == .same { add(.alreadyWritten, range(hit.words.lowerBound, hit.words.upperBound - 1)) }
            }
            for list in lists(words, language) {
                let old = list.map { range($0.lowerBound, $0.upperBound - 1) }
                guard here.contains(where: { entry in old.contains { $0.overlaps(entry.range) } }) else { continue }
                let before = old.map { plain.words(at: $0) }
                let after = zip(old, before).map { range, words in here.first { $0.range.overlaps(range) }?.new ?? words }
                if isInOrder(before), !isInOrder(after) { add(.order, old[0].lowerBound..<old[old.count - 1].upperBound) }
            }
            guard !here.isEmpty else { continue }

            for (at, word) in words.enumerated() {
                let key = word.key.lowercased()
                if language.letters.contains(key), let from = (max(0, at - 2)..<at).first(where: { language.numbers.contains(words[$0].key.lowercased()) || words[$0].key.allSatisfy(\.isNumber) }) {
                    add(.letters, range(from, at))
                }
                if language.spelling.contains(key) { add(.letters, word.range) }
                // "With an a": a letter by itself, and not the word "a" or "I".
                if at > 0, word.gap == " ", key.count == 1, key.allSatisfy(\.isLetter), language.beforeLetters.contains(words[at - 1].key.lowercased()),
                   key != "a" && key != "i" || at == words.count - 1 || words[at + 1].gap.first != " " { add(.letters, range(at - 1, at)) }
                if language.rhymes.contains(key) { add(.rhyme, word.range) }
                if language.namesakes.contains(key) { add(.namesake, word.range) }
                if word.isLowercase, spelled.contains(word.key), here.contains(where: { isClose(words, $0.range, at) }) { add(.wordplay, word.range) }
            }
            for entry in here {
                guard let at = words.firstIndex(where: { $0.range.lowerBound == entry.range.lowerBound }), let new = entry.new else { continue }
                if at > 0, words[at].gap == " ", let articles = language.articles {
                    let article = words[at - 1].key.lowercased(), old = entry.old
                    if article == articles.consonant || article == articles.vowel, language.startsWithAVowel(old) != language.startsWithAVowel(new) {
                        add(.article, words[at - 1].range.lowerBound..<entry.range.upperBound)
                    }
                }
                if case .block(let id) = text.place, verses.contains(id), let end = words.lastIndex(where: { $0.end <= entry.range.upperBound }),
                   end == words.count - 1 || words[end + 1].gap.contains("\u{2028}") { add(.rhyme, entry.range) }
            }
        }
        return result + others()
    }

    private func isClose(_ words: [Word], _ range: Range<Int>, _ at: Int) -> Bool {
        guard let name = words.firstIndex(where: { $0.range.overlaps(range) }) else { return false }
        return abs(name - at) <= 8
    }

    private func isInOrder(_ names: [String]) -> Bool {
        zip(names, names.dropFirst()).allSatisfy { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Three or more names one after another, as "Bo, Ilse and Marta".
    private func lists(_ words: [Word], _ language: RenameLanguage) -> [[Range<Int>]] {
        var result: [[Range<Int>]] = [], list: [Range<Int>] = [], at = 0
        func close() { if list.count > 2 { result.append(list) }; list = [] }
        while at < words.count {
            guard words[at].isCapitalised else { close(); at += 1; continue }
            var end = at + 1
            while end < words.count, words[end].isCapitalised, words[end].gap == " " { end += 1 }
            list.append(at..<end)
            at = end
            guard at < words.count else { break }
            let isAnd = language.and.contains(words[at].key.lowercased()) && at + 1 < words.count && words[at + 1].isCapitalised && words[at + 1].gap == " "
            if isAnd, [" ", ", "].contains(words[at].gap) { at += 1 } else if words[at].gap != ", " { close() }
        }
        close()
        return result
    }

    /// The new names, to look for in the text. Names somebody has are left to `others`.
    private var newPatterns: [Pattern] {
        let known = Set(record.entities.filter { $0.world == world }.flatMap(\.names).flatMap { Words.read($0.text).map(\.key) } + patterns.flatMap { $0.words.map(\.key) })
        return patterns.compactMap { pattern -> Pattern? in
            guard let new = pattern.form.new, let found = Pattern(NameForm(pattern.form.role, new, to: nil)), pattern.form.role != .titled,
                  !found.words.allSatisfy({ known.contains($0.key) }) else { return nil }
            return found
        }.sorted { $0.words.count > $1.words.count }
    }

    /// Other people and places whose names are now the same, or differ by a letter or two.
    private func others() -> [Nearby] {
        func parts(_ text: String) -> Set<String> { Set(Words.read(text).map(\.key).filter { !LanguageRules.titles.contains($0.lowercased()) }) }
        let kept = patterns.reduce(into: Set<String>()) { $0.formUnion(parts($1.form.old)) }
        let new = patterns.reduce(into: Set<String>()) { $0.formUnion(parts($1.form.new ?? "")) }.subtracting(kept).sorted()
        return record.entities.filter { $0.world == world && $0.isNamed && $0.id != name.item }.compactMap { entity in
            let theirs = entity.names.reduce(into: Set<String>()) { $0.formUnion(parts($1.text)) }.sorted()
            func nearby(_ kind: Nearby.Kind, _ words: String) -> Nearby { Nearby(kind: kind, place: nil, section: nil, range: 0..<0, words: words) }
            if let same = theirs.first(where: new.contains) { return nearby(.sameName(entity.id), same) }
            let near = theirs.first { other in
                new.contains { mine in
                    let length = min(mine.count, other.count)
                    return length > 2 && LanguageRules.distance(Array(mine.lowercased()), Array(other.lowercased())) <= (length > 4 ? 2 : 1)
                }
            }
            return near.map { nearby(.similarName(entity.id), $0) }
        }
    }
}
