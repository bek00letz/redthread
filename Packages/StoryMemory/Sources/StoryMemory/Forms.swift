import Foundation
import NaturalLanguage
import ProjectModel

/// What was suggested for some paragraphs.
struct Claim: Sendable {
    var blocks: Range<Int>
    var suggestion: Suggestion
    /// From plain rules. What a model says about a name is kept apart, so that it shows whether the two agree.
    var isFromRules = false
}

/// One place in the text that matches a name: a paragraph and the words in it.
struct Hit: Hashable, Sendable {
    var block: Int
    var first: Int
    var last: Int
    var isShouted: Bool
    /// Stands right before a common noun, as in "Rose petals".
    var isBeforeNoun = false
}

/// One way of writing a name, and everywhere it is written.
struct Form: Sendable {
    var words: [String]
    var form: Suggestion.Form
    var votes: [EntityKind: Int] = [:]
    var hits: [Hit] = []
    /// Found as part of a fuller name instead of suggested.
    var isDerived = false
    /// Nobody but the plain rules says so.
    var isFromRules = false
    /// What the plain rules take it for. Nil if they don't list it.
    var kindByRules: FoundKind?
    /// Which words are not the name in this book.
    var nameWords = NameWords()

    var key: String { words.joined(separator: " ") }

    // A person's name without its titles and endings: "Dr. Ann Lee" is dr + Ann Lee, and "Old Tom" is Tom.
    // Empty when nothing is left, as in "Mother" or "the captain".
    var titles: [String] { NameParts(words, nameWords).titles }
    var core: [String] { form == .name ? NameParts(words, nameWords).name : [] }

    /// Nothing longer is a name.
    static let mostWords = 6

    /// Turns what a model or the author wrote into words to look for. Nil when it cannot be a name.
    init?(written: String, form suggested: Suggestion.Form = .name) {
        let read = Words.read(written)
        // The last ending is only grammar: "Mara’s".
        var words = read.enumerated().map { $0.offset < read.count - 1 ? $0.element.whole : $0.element.key }
        guard (1...Self.mostWords).contains(words.count), written.count <= 80 else { return nil }
        func isLower(_ word: String) -> Bool { word.unicodeScalars.first?.properties.isLowercase ?? false }
        let first = words[0].lowercased()
        let restIsLower = words.dropFirst().allSatisfy(isLower)
        if words.count > 1, LanguageRules.possessives.contains(first) || suggested == .implied {
            guard restIsLower else { return nil }
            form = .implied
            words[0] = LanguageRules.possessives.contains(first) ? first : words[0]
        } else if words.count > 1, first == "the" {
            if restIsLower {
                form = .title
                words[0] = first
            } else if !isLower(words[1]) {
                form = .name
                words.removeFirst()
            } else {
                return nil
            }
        } else {
            guard !words.allSatisfy(isLower) else { return nil }
            form = .name
        }
        guard words.count > 1 || words[0].count > 1, !words.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return nil }
        self.words = words
    }

    init(derived words: [String], from source: Form) {
        self.words = words
        form = .name
        nameWords = source.nameWords
        isDerived = true
        isFromRules = source.isFromRules
    }

    /// Whether this form is written at a word, and how far it reaches.
    func match(in block: ReadBlock, at start: Int) -> (last: Int, isShouted: Bool)? {
        guard start + words.count <= block.words.count else { return nil }
        var isShouted = false
        for (offset, expected) in words.enumerated() {
            let word = block.words[start + offset], isOwned = offset > 0 && words[offset - 1].hasSuffix("\u{2019}s")
            if offset > 0, !word.continues(block.words[start + offset - 1], isOwned: isOwned) { return nil }
            if word.key == expected || word.whole == expected { continue }
            if offset == 0, form != .name, word.key.loweringFirst == expected { continue }
            guard word.isShouted, [word.key, word.whole.uppercased()].contains(expected.uppercased()) else { return nil }
            isShouted = true
        }
        return (start + words.count - 1, isShouted)
    }
}

/// How the memory writes a name down to compare it. Nil when it cannot be one.
func nameKey(_ written: String) -> String? { Form(written: written)?.key }

/// Every form of name in one world, and where each is written.
struct Forms: Sendable {
    let blocks: [ReadBlock]
    /// The paragraphs of this world.
    let indices: [Int]
    private let world: WorldID
    private(set) var all: [Form] = []
    private(set) var setAside: [String] = []
    /// Words that a model says are no names.
    private(set) var denied: Set<String> = []
    /// Words that this world also writes in lower case.
    private let ordinaryWords: Set<String>
    private var position: [String: Int] = [:]
    /// Those of every language this world is written in, and the names that are one whole.
    private(set) var nameWords: NameWords
    /// Which small words hold a name together: those of the languages that have such names.
    private let languages: [NameLanguage]

    init(blocks: [ReadBlock], world: WorldID) {
        self.blocks = blocks
        self.world = world
        indices = blocks.indices.filter { blocks[$0].world == world }
        let all = Set(indices.map { blocks[$0].language.description })
        nameWords = NameWords(in: all)
        languages = all.sorted().map(NameLanguage.of).filter { !$0.definite.isEmpty }
        ordinaryWords = Set(indices.flatMap { blocks[$0].words.lazy.filter(\.isLowercase).map(\.key) })
    }

    subscript(key: String) -> Int? { position[key] }

    /// The form for something the author or a model wrote, if it is known.
    func index(written: String) -> Int? { Form(written: written).flatMap { position[$0.key] } }

    @discardableResult
    mutating func add(_ form: Form, vote kind: FoundKind, count: Int = 1) -> Int {
        let index: Int
        if let known = position[form.key] {
            index = known
            if !form.isDerived { all[known].isDerived = false }
        } else {
            index = all.count
            position[form.key] = index
            all.append(form)
            all[index].nameWords = nameWords
        }
        if case .known(let kind) = kind { all[index].votes[kind, default: 0] += count }
        return index
    }

    /// Takes in what a model or the plain rules say about some paragraphs. Only what is written there counts. The models come
    /// first: where one has named something, its votes count and the rules only agree or disagree.
    mutating func take(_ claim: Claim) {
        for name in claim.suggestion.names {
            guard let form = Form(written: name.written, form: name.form), isWritten(form, in: claim.blocks) else {
                setAside.append(name.written)
                continue
            }
            if form.form == .implied { continue }
            let known = position[form.key]
            if claim.isFromRules, let known, !all[known].isFromRules {
                all[known].kindByRules = name.kind
                continue
            }
            let index = add(form, vote: name.kind)
            if claim.isFromRules { (all[index].isFromRules, all[index].kindByRules) = (true, name.kind) }
            // Models often give the full name and forget to list it. It counts only if this world has it.
            if let fuller = name.sameAs.flatMap({ Form(written: $0) }), fuller.form == .name, position[fuller.key] == nil,
               indices.contains(where: { isWritten(fuller, in: $0..<($0 + 1)) }) {
                add(fuller, vote: name.kind)
            }
        }
    }

    /// Notes the words that a model was asked about one by one and said are no names. It doesn't take any away: another
    /// passage may name them.
    mutating func note(notNames: [String]) { denied.formUnion(notNames.compactMap(nameKey)) }

    func isWritten(_ form: Form, in range: Range<Int>) -> Bool { !hits(of: form, in: range).isEmpty }

    func hits(of form: Form, in range: Range<Int>) -> [Hit] {
        range.flatMap { index in
            blocks[index].words.indices.compactMap { start in
                form.match(in: blocks[index], at: start).map {
                    Hit(block: index, first: start, last: $0.last, isShouted: $0.isShouted)
                }
            }
        }
    }

    mutating func remove(where unwanted: (Form) -> Bool) {
        all.removeAll(where: unwanted)
        position = Dictionary(uniqueKeysWithValues: all.enumerated().map { ($0.element.key, $0.offset) })
    }

    // MARK: Names of two halves

    /// The words before the small one in the middle: "Wardens" in "Wardens of the North".
    func head(_ form: Form) -> [String]? {
        guard form.form == .name, let joint = form.words.firstIndex(where: { word in languages.contains { $0.isJoint(word) } }), joint > 0, joint < form.words.count - 1 else { return nil }
        return Array(form.words[..<joint])
    }

    /// Notes which names are one whole: those with a title first, as "Duke of Vell", and those the text writes with "the". "Tilda of
    /// Vell" has neither, and is Tilda.
    mutating func settleWholes() {
        for form in all {
            guard let head = head(form), languages.contains(where: { $0.titles.contains(head.last!.lowercased()) }) || places(of: form).contains(where: hasThe) else { continue }
            nameWords.note(whole: form.words)
        }
        for index in all.indices { all[index].nameWords = nameWords }
    }

    func isWhole(_ form: Form) -> Bool { nameWords.isWhole(form.words) }

    /// Everywhere in this world it is written, also as part of a longer name.
    private func places(of form: Form) -> [Hit] { indices.flatMap { hits(of: form, in: $0..<($0 + 1)) } }

    private func hasThe(_ hit: Hit) -> Bool {
        let words = blocks[hit.block].words
        return hit.first > 0 && words[hit.first].continues(words[hit.first - 1]) && languages.contains { $0.definite.contains(words[hit.first - 1].key.lowercased()) }
    }

    /// How a name is written outside of these longer ones.
    enum Alone { case never, withThe, asAName }

    func alone(_ key: String, besides longer: [Form]) -> Alone {
        guard let form = Form(written: key) else { return .never }
        let covered = longer.flatMap(places)
        let rest = places(of: form).filter { hit in !covered.contains { $0.block == hit.block && $0.first <= hit.first && $0.last >= hit.last } }
        return rest.isEmpty ? .never : rest.allSatisfy(hasThe) ? .withThe : .asAName
    }

    /// Adds what a full name implies: the first name and surname alone, and any title written before a known name.
    mutating func deriveShorterNames(isPerson: (Form) -> Bool) {
        var parts: [String: Form] = [:]
        for form in all where form.form == .name && isPerson(form) && !form.core.isEmpty {
            // A word without a capital, as in "the Lee girl", is no name by itself.
            let ends = [form.core.first!, form.core.last!].filter { $0.unicodeScalars.first?.properties.isLowercase == false }
            for end in ends where parts[end]?.isFromRules ?? true { parts[end] = form }
            guard form.core.count > 1 else { continue }
            for part in ends where part.count > 1 {
                add(Form(derived: [part], from: form), vote: position[part] == nil ? .known(.person) : .unknown)
            }
        }
        let known = all.filter { $0.form == .name && $0.titles.isEmpty }.sorted { $0.words.count > $1.words.count }
        for index in indices {
            let block = blocks[index]
            for at in block.words.indices.dropLast() {
                let title = block.words[at], name = block.words[at + 1]
                guard title.isCapitalised, nameWords.titles.contains(title.key.lowercased()), let source = parts[name.key],
                      name.continues(title) else { continue }
                // "Dr. Ann Lee" and not only "Dr. Ann".
                let rest = known.first { $0.words[0] == name.key && $0.match(in: block, at: at + 1) != nil }?.words ?? [name.key]
                let form = Form(derived: [title.key] + rest, from: source)
                add(form, vote: position[form.key] == nil ? .known(.person) : .unknown)
            }
        }
    }

    /// Finds every form everywhere. Where several fit, the longest one counts, so "Ann" never claims "Ann Lee".
    mutating func search() {
        var byFirstWord: [String: [Int]] = [:]
        for (index, form) in all.enumerated() { byFirstWord[Words.read(form.words[0])[0].key.lowercased(), default: []].append(index) }
        for key in byFirstWord.keys {
            byFirstWord[key]!.sort { left, right in
                let one = all[left], two = all[right]
                return one.words.count == two.words.count ? one.key > two.key : one.words.count > two.words.count
            }
        }
        for index in all.indices { all[index].hits = [] }
        for block in indices {
            var at = 0
            while at < blocks[block].words.count {
                for form in byFirstWord[blocks[block].words[at].key.lowercased()] ?? [] {
                    guard let found = all[form].match(in: blocks[block], at: at) else { continue }
                    all[form].hits.append(Hit(block: block, first: at, last: found.last, isShouted: found.isShouted))
                    at = found.last
                    break
                }
                at += 1
            }
        }
    }

    /// Marks the names that stand right before a common noun. The Mac's own tagger tells "Rose petals" from
    /// "Rose slept". Where it cannot tell, the name counts as doubtful.
    mutating func markNamesBeforeNouns(_ known: KnownClasses) {
        var places: [(hit: Hit, form: Int, index: Int)] = []
        for form in all.indices {
            for (index, hit) in all[form].hits.enumerated() {
                let words = blocks[hit.block].words, next = hit.last + 1
                guard blocks[hit.block].isEnglish, next < words.count, words[next].isLowercase, words[next].continues(words[hit.last]) else { continue }
                places.append((hit, form, index))
            }
        }
        // Paragraph by paragraph, because a new text costs the tagger much more than a word.
        places.sort { ($0.hit.block, $0.hit.first) < ($1.hit.block, $1.hit.first) }
        let classes = known.classes(at: places.map { place in
            let block = blocks[place.hit.block]
            return (block.words[place.hit.last + 1].range.lowerBound, block.text)
        }, in: world, language: "en")
        for (place, tag) in zip(places, classes) {
            all[place.form].hits[place.index].isBeforeNoun = [nil, .noun, .adjective, .otherWord].contains(tag)
        }
    }

    /// Whether an article stands before the name.
    private func hasArticle(_ hit: Hit) -> Bool {
        let block = blocks[hit.block]
        return hit.first > 0 && block.isEnglish && block.words[hit.first].continues(block.words[hit.first - 1])
            && LanguageRules.articles.contains(block.words[hit.first - 1].key.lowercased())
    }

    // MARK: Doubts about one mention

    func passage(_ hit: Hit) -> Passage {
        let block = blocks[hit.block]
        let range = block.words[hit.first].range.lowerBound..<block.words[hit.last].range.upperBound
        return Passage(block: block.id, range: range, quote: ExactString(block.text.words(at: range)))
    }

    /// Whether every mention begins a sentence, where any word has a capital.
    func onlyStartsSentences(_ form: Form) -> Bool {
        form.words.count == 1 && !form.hits.isEmpty && form.hits.allSatisfy(startsSentence)
    }

    /// The same for a name of several words, before anything was searched for.
    func alwaysStartsSentences(_ form: Form) -> Bool { indices.allSatisfy { hits(of: form, in: $0..<($0 + 1)).allSatisfy(startsSentence) } }

    func isOrdinaryWord(_ form: Form) -> Bool {
        form.words.count == 1 && ordinaryWords.contains(form.words[0].lowercased())
    }

    private func startsSentence(_ hit: Hit) -> Bool {
        let words = blocks[hit.block].words
        // Whoever speaks in a script is named above the lines, and that is no sentence.
        if [.cue, .sceneHeading].contains(blocks[hit.block].role) { return false }
        return words[hit.first].startsSentence(after: hit.first > 0 ? words[hit.first - 1] : nil)
    }

    /// What speaks against these words being the name they look like.
    func doubt(about hit: Hit, of form: Form, dates: Set<String>) -> (Judgement.Found, Reason)? {
        let words = blocks[hit.block].words
        let before = hit.first > 0 ? words[hit.first - 1] : nil
        let after = hit.last + 1 < words.count ? words[hit.last + 1] : nil
        let starts = startsSentence(hit)
        if form.form != .name || form.titles.count == form.words.count { return (.likely, .withTitle) }
        if starts, isOrdinaryWord(form), form.titles.isEmpty { return (.question, .mayBeAnOrdinaryWord) }
        // Some places always have their article: "the Thames".
        let isPlace = form.votes[.place, default: 0] > form.votes[.person, default: 0]
        if hit.isBeforeNoun || (hasArticle(hit) && !(isPlace && form.hits.allSatisfy(hasArticle))) {
            return (.question, .mayBeSomethingElse)
        }
        if form.words.count == 1, dates.contains(form.words[0].lowercased()) {
            let near = [before, after].compactMap { $0 }
            if near.contains(where: \.isNumber) || before.map({ LanguageRules.beforeDates.contains($0.key.lowercased()) }) == true {
                return (.question, .mayBeADate)
            }
            return (.likely, .mayBeADate)
        }
        func extends(_ word: Word) -> Bool {
            word.isCapitalised && word.key.count > 1 && !dates.contains(word.key.lowercased())
        }
        if let after, after.continues(words[hit.last]), extends(after), !after.gap.contains(".") {
            return (.question, .partOfALongerName)
        }
        if !starts, let before, words[hit.first].continues(before), extends(before), !words[hit.first].gap.contains("."),
           !before.startsSentence(after: hit.first > 1 ? words[hit.first - 2] : nil) {
            return (.question, .partOfALongerName)
        }
        if hit.isShouted { return (.likely, .inCapitals) }
        return nil
    }
}
