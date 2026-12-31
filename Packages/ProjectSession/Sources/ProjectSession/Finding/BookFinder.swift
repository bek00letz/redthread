import Foundation
import ProjectModel

/// Finds words in a project, away from the main thread. It keeps every section ready to be looked through, so after a
/// change only the sections that changed are read again.
public actor BookFinder {
    public enum Scope: Hashable, Sendable {
        case project
        /// What is seen on the page of one section.
        case page(SectionID)
    }

    private var known: [SectionID: (section: ProjectSection, language: LanguageTag, texts: FindableSection)] = [:]

    public init() {}

    /// - Returns: nil if something else was asked for meanwhile.
    public func find(_ query: FindQuery, in project: Project, _ scope: Scope = .project) -> FindResult? {
        let pattern = FindPattern(query)
        var result = FindResult(query)
        if pattern.isEmpty { return result }
        var spellings: [FindResult.Spelling: Int] = [:], notes = 0
        let names = SectionNames.all(in: project)
        let sections = if case .page(let id) = scope { [id] } else { project.outline.all }
        let isPage = scope != .project
        for id in sections {
            if Task.isCancelled { return nil }
            guard let section = project.sections[id] else { continue }
            let texts = texts(of: section, project.language(of: id)), start = result.matches.count
            for (text, range) in texts.find(pattern) where !isPage || text.isOnPage {
                let words = text.text.string.utf16
                let low = words.index(words.startIndex, offsetBy: range.lowerBound), high = words.index(low, offsetBy: range.count)
                let spelling = FindResult.Spelling(words: String(text.text.string[low..<high]), language: text.language)
                let number = spellings[spelling] ?? result.spellings.count
                if number == result.spellings.count {
                    spellings[spelling] = number
                    result.spellings.append(spelling)
                }
                result.matches.append(FindMatch(text: text, range: range, spelling: number))
            }
            if result.matches.count > start {
                result.chapters.append(.init(
                    id: id, name: Self.name(of: section, names[id] ?? "", project.outline.zone(of: id)), notesBefore: notes,
                    matches: start..<result.matches.count
                ))
            }
            notes += texts.notes
        }
        if !isPage, known.count > sections.count { known = known.filter { project.sections[$0.key] != nil } }
        return result
    }

    /// Reads the sections before anything is typed, so that the first letter is answered as fast as the others.
    public func prepare(_ project: Project, _ scope: Scope) {
        let sections = if case .page(let id) = scope { [id] } else { project.outline.all }
        for id in sections {
            if let section = project.sections[id] { _ = texts(of: section, project.language(of: id)) }
        }
    }

    /// Nothing is looked for any more, so nothing has to be kept ready.
    public func rest() { known = [:] }

    private func texts(of section: ProjectSection, _ language: LanguageTag) -> FindableSection {
        if let known = known[section.id], known.language == language, known.section == section { return known.texts }
        let texts = FindableSection(section, language)
        known[section.id] = (section, language, texts)
        return texts
    }

    private static func name(of section: ProjectSection, _ name: String, _ zone: OutlineZone?) -> String {
        let title = SectionNames.line(section.title.string)
        if zone == .unplaced {
            let aside = SectionNames.name(of: .unplaced)
            let own = title.isEmpty ? section.looseScene.map { SectionNames.line($0.title.string) } ?? "" : title
            return own.isEmpty ? aside : "\(aside) · \(own)"
        }
        return title.isEmpty ? name : "\(name) · \(title)"
    }
}

/// The texts of one section as letters to compare, one after the other.
struct FindableSection: Sendable {
    let texts: [FoundText]
    /// How many footnotes stand on its page.
    let notes: Int
    /// Where the letters of each text end.
    private var ends: [Int] = []
    private var plain: [UInt32] = [], cased: [UInt32] = [], accents: [UInt64] = []
    /// The character each letter belongs to, in UTF-16 positions of its text.
    private var from: [Int32] = [], to: [Int32] = []
    private var begins: [Bool] = [], kinds: [FindLetter.Kind] = []

    init(_ section: ProjectSection, _ language: LanguageTag) {
        (texts, notes) = FoundText.all(in: section, language)
        let size = texts.reduce(0) { $0 + $1.text.string.utf8.count }
        plain.reserveCapacity(size)
        cased.reserveCapacity(size)
        accents.reserveCapacity(size)
        from.reserveCapacity(size)
        to.reserveCapacity(size)
        begins.reserveCapacity(size)
        kinds.reserveCapacity(size)
        var usual = FindLetters(isDotted: false), dotted = FindLetters(isDotted: true)
        for text in texts {
            if FindLetters.isDotted(text.language.name.string) { read(text.text.string, &dotted) } else { read(text.text.string, &usual) }
            ends.append(plain.count)
        }
    }

    private mutating func read(_ text: String, _ reader: inout FindLetters) {
        var position: Int32 = 0
        for character in text {
            let end = position + Int32(character.utf16.count)
            for letter in reader.letters(of: character) {
                plain.append(letter.plain)
                cased.append(letter.cased)
                accents.append(letter.accents)
                from.append(position)
                to.append(end)
                begins.append(letter.begins)
                kinds.append(letter.kind)
            }
            position = end
        }
    }

    /// Every place, from the beginning on. None overlaps the one before.
    func find(_ pattern: FindPattern) -> [(text: FoundText, range: Range<Int>)] {
        var found: [(FoundText, Range<Int>)] = [], start = 0
        for (text, end) in zip(texts, ends) {
            let letters = pattern.letters(isDotted: FindLetters.isDotted(text.language.name.string))
            defer { start = end }
            guard let first = letters.first?.plain, end - start >= letters.count else { continue }
            var words: WordEdges?
            var place = start
            while place + letters.count <= end {
                guard plain[place] == first, fits(letters, at: place, before: end, pattern.query.matchesCase),
                      !pattern.query.wholeWords || (isEdge(place, start..<end, text, &words) && isEdge(place + letters.count, start..<end, text, &words))
                else {
                    place += 1
                    continue
                }
                found.append((text, Int(from[place])..<Int(to[place + letters.count - 1])))
                place += letters.count
            }
        }
        return found
    }

    private func fits(_ letters: [FindLetter], at place: Int, before end: Int, _ matchesCase: Bool) -> Bool {
        let last = place + letters.count
        guard begins[place], last == end || begins[last] else { return false }
        for (offset, letter) in letters.enumerated() {
            let index = place + offset
            guard plain[index] == letter.plain, letter.accents == 0 || accents[index] == letter.accents,
                  !matchesCase || cased[index] == letter.cased else { return false }
        }
        return true
    }

    /// Whether no word goes on across a letter's beginning. An apostrophe and a hyphen end one, so that a name is found
    /// in "Ansgar’s" too.
    private func isEdge(_ place: Int, _ whole: Range<Int>, _ text: FoundText, _ words: inout WordEdges?) -> Bool {
        guard place > whole.lowerBound, place < whole.upperBound else { return true }
        let before = kinds[place - 1], after = kinds[place]
        if before == .other || after == .other { return true }
        if before == .word, after == .word { return false }
        let edges = words ?? WordEdges(text.text.string)
        words = edges
        return edges.places.contains(Int(from[place]))
    }

    /// Where words begin and end in languages written without spaces, as the system knows them.
    private struct WordEdges {
        let places: Set<Int>

        init(_ text: String) {
            let text = text as NSString
            var places: Set<Int> = []
            text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byWords, .substringNotRequired]) { _, range, _, _ in
                places.insert(range.location)
                places.insert(range.location + range.length)
            }
            self.places = places
        }
    }
}
