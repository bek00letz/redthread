import Foundation
import NaturalLanguage
import ProjectModel

/// Finds what is probably a name without any model, by plain rules and the Mac's own word tagger.
///
/// It makes the same kind of suggestions a model makes, and they go the same way. It works in two steps. *Looking* takes one
/// passage and counts how each word with a capital is used there. That is kept until the passage changes. *Choosing* weighs
/// the counts of the whole book, because a name shows itself by being used again. It would rather miss a name than list a word.
public struct NameFinder: Sendable {
    /// Raise this when looking counts anything else.
    private static let version = 3

    private let makeTagger: @Sendable () -> any WordTagger

    public init() { self.init { MacTagger() } }

    /// - Parameter tagger: the tests bring their own, so they don't depend on the Mac.
    public init(tagger: @escaping @Sendable () -> any WordTagger) { makeTagger = tagger }

    func eyes() -> Eyes { Eyes(makeTagger()) }

    /// How a name is used in a passage, or in the whole book.
    struct Signs: Hashable, Sendable {
        /// Inside a sentence, where in most languages only a name has a capital.
        var inside = 0
        /// At the beginning of one, where every word has. Only counted if something else speaks for a name.
        var opening = 0
        /// After "the" or "a".
        var article = 0
        /// Above somebody's lines in a script.
        var cue = 0
        /// What shows somebody, and what shows a place.
        var person = 0, place = 0
        /// How often the Mac calls it a name, a person's or a place's.
        var tagged = 0, taggedPerson = 0, taggedPlace = 0

        static func + (one: Signs, two: Signs) -> Signs { Signs(zip(one.counts, two.counts).map(+)) }

        /// Every place where it is written like a name.
        var total: Int { inside + opening + article + cue }

        // In one list on disk, because a book has thousands of these.
        fileprivate var counts: [Int] { [inside, opening, article, cue, person, place, tagged, taggedPerson, taggedPlace] }

        init() {}

        fileprivate init(_ counts: [Int]) {
            (inside, opening, article, cue, person) = (counts[0], counts[1], counts[2], counts[3], counts[4])
            (place, tagged, taggedPerson, taggedPlace) = (counts[5], counts[6], counts[7], counts[8])
        }
    }

    /// Reads passages. One for each reading, because what it knows about a language is worth keeping for that long.
    final class Eyes {
        private struct Known { var rules: NameLanguage, dates: Set<String>, hasNames: Bool, hasClasses: Bool }

        private let tagger: any WordTagger
        private var known: [String: Known] = [:]

        init(_ tagger: any WordTagger) { self.tagger = tagger }

        private func know(_ language: String) -> Known {
            if let known = known[language] { return known }
            let code = Self.code(language)
            let new = Known(
                rules: .of(language), dates: LanguageRules.dateWords(language),
                hasNames: tagger.hasWordData(code, asking: KnownWord.names[code] ?? []), hasClasses: tagger.hasWordData(code)
            )
            known[language] = new
            return new
        }

        private static func code(_ language: String) -> String { String(language.lowercased().prefix { $0 != "-" && $0 != "_" }) }

        /// Changes when the same words might be seen otherwise: other rules, another macOS, or word data that has arrived.
        func fingerprint(_ language: String) -> String {
            let system = ProcessInfo.processInfo.operatingSystemVersion, known = know(language)
            return "rules/\(NameFinder.version)/\(system.majorVersion).\(system.minorVersion)/\(known.hasNames ? "n" : "")\(known.hasClasses ? "c" : "")"
        }

        /// What one passage shows. The words of a name are joined by a space, as in `Form.key`.
        func look(at blocks: ArraySlice<ReadBlock>) -> [String: Signs] {
            var found: [String: Signs] = [:]
            func add(_ key: String, _ signs: Signs) { found[key] = found[key].map { $0 + signs } ?? signs }
            for block in blocks where !block.words.isEmpty {
                let known = know(block.language.description)
                switch block.role {
                case .cue: if let (key, signs) = Self.cue(block, known.rules) { add(key, signs) }
                case .sceneHeading: if let (key, signs) = Self.scene(block) { add(key, signs) }
                case .title: break
                case .text: look(at: block, known, add)
                }
            }
            return found
        }

        /// "MARA (O.S.)", as she is written elsewhere.
        private static func cue(_ block: ReadBlock, _ rules: NameLanguage) -> (String, Signs)? {
            let words = block.words.prefix { !$0.gap.contains("(") }.map(\.key)
            guard (1...4).contains(words.count), !words.contains(where: { rules.never.contains($0.lowercased()) }) else { return nil }
            var signs = Signs()
            (signs.cue, signs.person) = (block.kind == .cue ? 2 : 1, 2)
            return (words.map(\.capitalised).joined(separator: " "), signs)
        }

        /// "INT. KELPIE LIGHTHOUSE - NIGHT"
        private static func scene(_ block: ReadBlock) -> (String, Signs)? {
            let words = block.words.drop { SceneWords.openings.contains($0.key.lowercased()) }
            guard let first = words.first else { return nil }
            let place = [first] + words.dropFirst().prefix { $0.gap.allSatisfy(\.isWhitespace) }
            guard place.count <= 4, !SceneWords.times.contains(first.key.lowercased()) else { return nil }
            var signs = Signs()
            (signs.cue, signs.place) = (block.kind == .sceneHeading ? 2 : 1, 2)
            return (place.map(\.key.capitalised).joined(separator: " "), signs)
        }

        // MARK: Running text

        private func look(at block: ReadBlock, _ known: Known, _ add: (String, Signs) -> Void) {
            let words = block.words, rules = known.rules, language = Self.code(block.language.description)
            func lower(_ index: Int) -> String { words[index].key.lowercased() }
            func isTitle(_ index: Int) -> Bool { rules.titles.contains(lower(index)) || rules.family.contains(lower(index)) }
            func tag(_ index: Int, _ scheme: NLTagScheme) -> NLTag? {
                tagger.tag(at: words[index].range.lowerBound, in: block.text, scheme, language: language)
            }
            func isQuestion(_ index: Int) -> Bool {
                for word in words.dropFirst(index + 1) { if let end = word.gap.first(where: { ".?!".contains($0) }) { return end == "?" } }
                return block.text.last { !$0.isQuote } == "?"
            }
            // "By the middle of June Kitty was well again."
            func isDate(_ index: Int) -> Bool { index > 0 && words[index].continues(words[index - 1]) && LanguageRules.beforeDates.contains(lower(index - 1)) }
            var next = 0
            while next < words.count {
                guard var run = run(in: words, from: next, rules) else { next += 1; continue }
                next = run.upperBound
                var opens = words[run.lowerBound].opensSentence(after: run.lowerBound > 0 ? words[run.lowerBound - 1] : nil)
                var hasArticle = !opens && run.lowerBound > 0 && words[run.lowerBound].continues(words[run.lowerBound - 1])
                    && rules.articles.contains(lower(run.lowerBound - 1))
                if run.contains(where: { rules.feasts.contains(lower($0)) }) { continue }

                // What stands in front of a name, with a capital only because the sentence begins there.
                while !run.isEmpty {
                    let word = lower(run.lowerBound), isLast = run.count == 1
                    // "Sir William" and "Father Crewe", and "English Harbour" and "Old Anchor Inn".
                    if !isLast, isTitle(run.lowerBound) { break }
                    let isOfPlace = rules.isPlace(lower(run.last!))
                    let isPeople = rules.peoples.contains(word) && (isLast || !isOfPlace)
                    let isExtra = opens && !isLast && (rules.describing.contains(word) && !isOfPlace || rules.helping.contains(word) && isQuestion(run.last!)
                        || known.hasClasses && !rules.helping.contains(word) && Self.smallWords.contains(tag(run.lowerBound, .lexicalClass)) && !(known.hasNames && Self.names.contains(tag(run.lowerBound, .nameType))))
                    guard rules.never.contains(word) || rules.articles.contains(word) || isPeople || isExtra
                        || known.dates.contains(word) && (isLast || known.dates.contains(lower(run.lowerBound + 1)) || isTitle(run.lowerBound + 1) || isDate(run.lowerBound)) else { break }
                    hasArticle = rules.articles.contains(word)
                    opens = false
                    if isLast { run = run.lowerBound..<run.lowerBound; break }
                    run = (run.lowerBound + 1)..<run.upperBound
                }
                while let last = run.last, rules.never.contains(lower(last)) || (run.count > 1 && known.dates.contains(lower(last))) { run = run.dropLast() }
                // "Good-bye"
                guard let first = run.first, let last = run.last, words[first].isLikeName else { continue }

                var signs = Signs()
                let before = first > 0 ? words[first - 1] : nil, after = last + 1 < words.count ? words[last + 1] : nil
                // "Room 1812" and "Flight 7" are numbers of something.
                if run.count == 1, let after, after.gap == " ", after.isNumber { continue }
                let core = run.drop(while: isTitle)
                if core.count == 1, core.count < run.count, rules.peoples.contains(lower(core.first!)) { continue }
                if core.isEmpty {
                    // "Dad" is somebody. "The Colonel", "my Father" and "Yes, Captain" are only titles.
                    guard run.count == 1, rules.family.contains(lower(first)), !hasArticle, !opens,
                          before.map({ !LanguageRules.possessives.contains($0.key.lowercased()) && !$0.hasEnding }) ?? false else { continue }
                    signs.person = 2
                }
                if opens { signs.opening = 1 } else if hasArticle { signs.article = 1 } else { signs.inside = 1 }

                if core.count < run.count, !core.isEmpty {
                    if ["st", "saint"].contains(lower(core.startIndex - 1)) { signs.place += words[last].hasEnding ? 2 : 0 }
                    // "The Admiral Benbow" is an inn or a ship.
                    else { signs.person += hasArticle ? 1 : 3 }
                }
                if let before, words[first].gap.allSatisfy(\.isWhitespace), !words[first].gap.isEmpty {
                    if rules.speaking.contains(before.key.lowercased()) { signs.person += 3 }
                    // "In Vell", "at the Anchor", and not "looked at Mara".
                    let at = hasArticle ? first - 2 : first - 1
                    if at >= 0, !hasArticle || words[first - 1].continues(words[at]) {
                        let isAimed = at > 0 && rules.aiming.contains(lower(at - 1)), isMoved = at > 0 && rules.moving.contains(lower(at - 1))
                        if rules.inside.contains(lower(at)) || rules.at.contains(lower(at)) && !isAimed { signs.place += 2 }
                        // One may also go to Mara.
                        else if isMoved, rules.towards.contains(lower(at)) { signs.place += 1 }
                    }
                }
                if let after {
                    // In "the villagers of Kesh said" it is not Kesh who speaks.
                    let isSubject = opens || !hasArticle && !(before.map { rules.of.contains($0.key) || rules.inside.contains($0.key) || rules.at.contains($0.key) || rules.towards.contains($0.key) } ?? false)
                    if after.gap == " ", isSubject, !words[last].hasEnding {
                        if rules.speaking.contains(lower(last + 1)) { signs.person += 3 } else if rules.acting.contains(lower(last + 1)) { signs.person += 2 }
                    }
                    if words[last].hasEnding, rules.belongings.contains(lower(last + 1)) { signs.person += 2 }
                    if ["who", "whose"].contains(after.key), [" ", ", "].contains(after.gap) { signs.person += 2 }
                }
                // Spoken to: “Come on, Priya.” and “Pim,” she called.
                let end = after?.gap ?? block.text.words(at: words[last].end..<block.text.utf16.count)
                if words[first].gap.contains(","), !words[first].gap.contains(where: \.isQuote), end.first.map({ ".?!".contains($0) }) == true, end.contains(where: \.isQuote) { signs.person += 1 }
                if words[first].gap.last?.isQuote == true, end.first.map({ ",?!".contains($0) }) == true { signs.person += 1 }

                if run.count > 1, core.count == run.count || signs.person == 0 {
                    if rules.places.contains(lower(last)) || run.contains(where: { rules.of.contains(lower($0)) }) { signs.place += 3 }
                    // "Stoke Marsh", and "Tilda Marsh".
                    else if rules.mayBePlaces.contains(lower(last)) { signs.place += known.hasNames && tag(first, .nameType) == .personalName ? 1 : 2 }
                    if rules.placeOpenings.contains(lower(first)) || rules.places.contains(lower(first)) && !(known.hasNames && tag(first, .nameType) == .personalName) { signs.place += 2 }
                }
                if known.hasNames, let kind = tag(core.last ?? last, .nameType), Self.names.contains(kind) {
                    signs.tagged = 1
                    if kind == .personalName { signs.taggedPerson = 1 } else if kind == .placeName { signs.taggedPlace = 1 }
                }
                // The first word of a sentence says nothing by itself.
                if opens, run.count == 1, signs.person + signs.place + signs.tagged == 0 { continue }
                add(run.map { $0 < last ? words[$0].whole : words[$0].key }.joined(separator: " "), signs)
            }
        }

        private static let names: Set<NLTag?> = [.personalName, .placeName, .organizationName]
        private static let smallWords: Set<NLTag?> = [
            .preposition, .verb, .conjunction, .determiner, .pronoun, .particle, .interjection,
        ]

        /// Words that may be one name: "Mara Voss", "Dr. Ysmay Thole", "Hill of Sorrows", "Ilse von Brandt".
        private func run(in words: [Word], from start: Int, _ rules: NameLanguage) -> Range<Int>? {
            guard words[start].isLikeName else { return nil }
            var end = start
            while end + 1 < words.count {
                // "Tanner’s Row"
                if words[end + 1].continues(words[end], isOwned: true), words[end + 1].isLikeName,
                   !words[end].hasEnding || rules.isPlace(words[end + 1].key.lowercased()) { end += 1; continue }
                guard words[end + 1].continues(words[end]) else { break }
                // "Spy-glass"
                if words[end + 1].gap == "-", words[end].key.count > 1, end + 2 == words.count || words[end + 2].gap != "-" { end += 1; continue }
                var far = end + 2
                let joint = words[end + 1].key, last = words[end].key.lowercased()
                func reaches() -> Bool { far < words.count && words[far].isLikeName && (end + 2...far).allSatisfy { words[$0].continues(words[$0 - 1]) } }
                if rules.of.contains(joint), rules.isPlace(last) {
                    if far < words.count, rules.articles.contains(words[far].key) { far += 1 }
                    guard reaches() else { break }
                } else if rules.and.contains(joint) {
                    // "The Crown and Anchor", and never "Mara and Tobin" or "the Fenns and Brandts".
                    guard end == start, start > 0, words[start].continues(words[start - 1]), rules.articles.contains(words[start - 1].key.lowercased()),
                          !last.hasSuffix("s"), !rules.peoples.contains(last), !rules.titles.contains(last), reaches() else { break }
                } else {
                    guard Self.particles.contains(joint) else { break }
                    if far < words.count, Self.particles.contains(words[far].key) { far += 1 }
                    guard reaches() else { break }
                }
                end = far
            }
            // An initial is only something with a name after it.
            return words[end].key.count > 1 ? start..<(end + 1) : nil
        }

        private static let particles: Set<String> = ["von", "van", "de", "der", "den", "du", "di", "da", "del", "della", "dos", "la", "le", "ter", "ibn", "bin"]
    }
}

extension NameFinder.Signs: Codable {
    init(from decoder: any Decoder) throws {
        let counts = try decoder.singleValueContainer().decode([Int].self)
        guard counts.count == 9 else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Nine counts")) }
        self.init(counts)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(counts)
    }
}
