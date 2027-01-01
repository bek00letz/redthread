import Foundation
import LanguageModels
import ProjectModel
import StoryMemory
import StoryTime

/// What happened during a reading, so the app can say plainly what it does not know.
public struct FactReport: Hashable, Sendable {
    /// Phrases a model was asked about this time, and those it had answered before.
    public var asked = 0
    public var reused = 0
    /// Phrases about somebody whose kind is not known, because no model was there or it didn't answer.
    public var unsorted: [Passage] = []
    /// Why, in the order it happened.
    public var problems: [ModelProblem] = []
    /// Languages there is no table for. Nothing was read in them.
    public var unknownLanguages: Set<LanguageTag> = []
    /// Answers from the author whose words could not be found any more. They are not lost; ask the author.
    public var unplacedAnswers: [FactAnswer] = []

    public var isComplete: Bool { unsorted.isEmpty && unknownLanguages.isEmpty }
}

/// Everything the book says about its people and places. A cache: it can always be worked out again.
public struct FactReading: Sendable {
    /// Facts with an owner, in reading order.
    public internal(set) var facts: [Fact] = []
    /// Words that say something about somebody, but not certainly about whom. Each is a question, never a statement.
    public internal(set) var questions: [Fact] = []
    /// Two that don't seem to fit.
    public internal(set) var pairs: [Pair] = []
    /// What the memory asks, narrowed to what the book leaves open, and who else may be one person.
    public internal(set) var whoIsWho: [MemoryQuestion] = []
    /// Who is what to whom, each tie once with every place that says it. What `isShown` can go on a card, though the author can
    /// say no. The others are questions, and never facts.
    public internal(set) var ties: [Tie] = []
    public internal(set) var report = FactReport()
    /// Which parts of it are told by "I", and by whom. Whatever is said of an "I" is said of them.
    public internal(set) var narration = Narration()
    /// What is still to be asked, each question once, in reading order.
    public internal(set) var open: [OpenPhrase] = []
    /// Hand this to the next reading.
    public internal(set) var cache = FactCache()
    /// Parts of the book nobody was asked about yet, for `FactReader.ask`. In reading order.
    public internal(set) var openTies: [OpenTies] = []
    /// Hand this to the next reading too.
    public internal(set) var tieCache = TieCache()
    /// The same for what the book says about its people and places.
    public internal(set) var openFacts: [OpenFacts] = []
    public internal(set) var saidFacts = SaidFactCache()

    var who: WhoIsWho?
    var pages: [Page] = []
    var finders: [Finder] = []
    /// What was cut out of each page.
    var phrases: [[Phrase]] = []
    var kinds: [KindRow] = []

    /// What a card shows about one person or place.
    public func facts(about who: Who) -> [Fact] { facts.filter { $0.owner == who } }
    /// What may be said about them, for all anybody knows.
    public func questions(about who: Who) -> [Fact] { questions.filter { $0.candidates.contains(who) } }

    /// The two ties a contradiction is between, if it is one between ties: her brother here, and her cousin there.
    public func ties(in pair: Pair) -> [Tie] {
        let found = [pair.first, pair.second].compactMap { fact in fact.kin.flatMap { kin in
            ties.first { $0.basis == .words && $0.quotes.contains(fact.words) && [kin.who, kin.whose].contains($0.one) && [kin.who, kin.whose].contains($0.two) }
        } }
        return found.count == 2 ? found : []
    }

    /// What one of two is to the other.
    public func relative(_ other: ItemID, of one: ItemID, in tie: Tie) -> Relative {
        who?.relative(other, of: one, tie.relation, isFirst: other == tie.one, word: tie.word) ?? Relative(word: tie.word ?? tie.relation.name.string)
    }

    /// Which of look, light, sound and smell nothing was found about, for a place. It says only that. Where a word near the
    /// place hints that the book may say something after all, the sense is left out.
    public func notFound(about place: ItemID) -> [FactKind] {
        let who = Who.item(place)
        var near: [Page] = [], isNear = false
        for (index, page) in pages.enumerated() {
            let named = Set(page.tokens.compactMap { $0.place?.item })
            // It goes on being about this place until another one is named or the scene ends.
            isNear = named.contains(place) || isNear && named.isEmpty && pages[index - 1].scene == page.scene
            if isNear { near.append(page) }
        }
        guard !near.isEmpty else { return [] }
        let about = facts(about: who) + questions(about: who)
        return kinds.filter { row in
            guard row.about == .place, row.isSense, !about.contains(where: { $0.kind == row.kind }) else { return false }
            // "A narrow wooden building" says what it is, and how it looks.
            if row.kind == .look, about.contains(where: { [.whatItIs, .holds].contains($0.kind) }) { return false }
            return !near.contains { page in
                page.tokens.indices.contains { index in
                    [page.value("sense", index), page.value("partOfPlace", index), page.has("colour", index) ? FactKind.look.name.string : nil]
                        .contains(row.kind.name.string)
                }
            }
        }.map(\.kind)
    }
}

/// A question about a phrase nobody has answered yet.
public struct OpenPhrase: Hashable, Sendable, Identifiable {
    /// The same for the same words, language and model.
    public var id: String
    /// Where the phrase is first.
    public var section: SectionID
    public var question: PhraseQuestion
}

/// Reads what the book says about the people and places the memory knows.
///
/// Plain code cuts out the phrases, finds whose they are and how they are said. A model only names the kind of a phrase
/// where the words don't show it. The author's answers win. A reading after a change gives exactly what a first reading
/// would, but cuts phrases again only in the sections that changed.
public struct FactReader: Sendable {
    private let sorter: (any PhraseSorter)?
    private let suggester: (any TieSuggester)?
    private let factSuggester: (any FactSuggester)?
    let kinds: [KindRow]
    private let languages: [String: FactLanguage]
    private let time: TimeReader
    /// The longest one phrase may take. It usually takes less than a second.
    private let timePerPhrase: Duration
    /// After this many failures in a row the rest is left for another time.
    private let failuresBeforeStopping = 3

    /// - Parameter ties: whoever is asked how the people of a chapter are tied to each other. Nil to go by the rules alone.
    /// - Parameter facts: the same for what a chapter says about its people and places.
    public init(
        sorter: (any PhraseSorter)?, ties: (any TieSuggester)? = nil, facts: (any FactSuggester)? = nil, kinds: [KindRow] = KindRow.standard, languages: [FactLanguage] = [.english],
        time: TimeReader = TimeReader(), timePerPhrase: Duration = .seconds(20)
    ) {
        self.sorter = sorter
        suggester = ties
        factSuggester = facts
        self.kinds = kinds
        self.languages = Dictionary(languages.map { ($0.code, $0) }, uniquingKeysWith: { _, last in last })
        self.time = time
        self.timePerPhrase = timePerPhrase
    }

    /// Never fails. Without a model it finds what plain code can, and the report says what is left. Cancelling returns
    /// what is known so far.
    /// - Parameters:
    ///   - record: Who and where is in the story. Without it there is nobody to say anything about.
    ///   - timeline: Where the story is in time, if that is known.
    ///   - read: What somebody else who read the book says about it.
    ///   - telling: What the author said of who tells it.
    ///   - ties: What a model said about ties, kept from earlier.
    ///   - saidFacts: What a model that read whole chapters said about people and places, kept from earlier.
    ///   - previous: The last reading by this reader. Saves time and changes nothing else.
    ///   - isAsking: Only about phrases. What is asked about whole chapters takes much longer, so it is always left in `openTies` and `openFacts`. False to work with what is known and leave the rest in `open`, for whoever asks at their own pace
    ///     with `ask`.
    public func read(
        _ project: Project, record: StoryRecord, timeline: Timeline? = nil, read: ReadFacts = ReadFacts(), answers: [FactAnswer] = [], telling: [TellingAnswer] = [], cache: FactCache = FactCache(),
        ties said: TieCache = TieCache(), saidFacts: SaidFactCache = SaidFactCache(), previous: FactReading? = nil, isAsking: Bool = true
    ) async -> FactReading {
        var reading = FactReading()
        reading.kinds = kinds
        reading.pages = pages(of: project, record, previous, &reading.report.unknownLanguages)
        reading.finders = finders(reading.pages)
        reading.narration = Narration(reading.finders, record, project, telling)
        let tellers = Set(reading.narration.tellers.map(\.who))
        for index in reading.finders.indices {
            if case .told(let who) = reading.narration.voice(ofPage: index) {
                reading.finders[index].narrator = who
            } else if let other = reading.finders[index].narrator, tellers.contains(other) {
                // Nobody knows if that is the one who begins in this chapter.
                reading.finders[index].narrator = nil
            }
        }
        reading.phrases = phrases(of: reading, previous)

        // What the sorter said before still holds if it is the same one, or if there is none now.
        if sorter == nil || cache.sorter == sorter!.fingerprint { reading.cache = cache }
        if let sorter { reading.cache.sorter = sorter.fingerprint }
        let old = reading.cache.answers
        // What another one said stays until this one is asked. That can take a while, if the author starts it.
        let older = (cache.older ?? [:]).merging(old.isEmpty ? cache.answers : [:]) { $1 }
        (reading.cache.answers, reading.cache.older) = ([:], nil)

        var found: [Fact] = [], failures = 0, open: Set<String> = []
        for index in reading.finders.indices {
            let page = reading.pages[index]
            for phrase in reading.phrases[index] {
                var kind = phrase.kind
                if kind == nil {
                    let question = PhraseQuestion(phrase: phrase.question, about: phrase.about, language: page.source.tag)
                    let key = FactCache.key(question)
                    if let answer = reading.cache.answers[key] ?? old[key] {
                        reading.report.reused += 1
                        reading.cache.answers[key] = answer
                    } else {
                        let left = OpenPhrase(id: key + reading.cache.sorter, section: page.section, question: question)
                        do {
                            guard isAsking, failures < failuresBeforeStopping, !Task.isCancelled else {
                                throw sorter == nil ? ModelProblem.unavailable : .notAsked
                            }
                            if sorter != nil { reading.report.asked += 1 }
                            reading.cache.keep(try await withDeadline(timePerPhrase) { try await ask(left) }, about: left)
                            failures = 0
                        } catch {
                            let problem = ModelProblem(error)
                            if open.insert(left.id).inserted { reading.open.append(left) }
                            switch problem {
                            case _ where problem.isWithoutModel: failures = failuresBeforeStopping
                            case .tooSlow, .failed: failures += 1
                            default: break
                            }
                            reading.report.unsorted.append(page.passage(words: phrase.words))
                            if reading.report.problems.last != problem { reading.report.problems.append(problem) }
                            guard let answer = older[key] else { continue }
                            reading.cache.older = (reading.cache.older ?? [:]).merging([key: answer]) { $1 }
                        }
                    }
                    kind = kinds.kind(reading.cache.answers[key] ?? older[key]!, about: phrase.about).flatMap { phrase.allowed?.contains($0) ?? true ? $0 : nil }
                }
                guard let kind, kinds.contains(where: { $0.kind == kind && $0.about == phrase.about }) else { continue }
                found.append(fact(phrase, kind, on: page, record))
            }
        }
        found += containments(record, reading.finders)
        reading.saidFacts = saidFacts
        if let factSuggester {
            let all = OpenFacts.all(BookPart.parts(of: reading.pages, record, room: factSuggester.room), for: factSuggester, kinds)
            reading.saidFacts.drop(besides: all.map { ($0.id, $0.lines) })
            reading.openFacts = all.filter { saidFacts.answers[$0.id] == nil }
        }
        // Whoever read it, it goes the same way.
        add(ReadFacts(read.facts + reading.saidFacts.facts(reading.finders, record), pairs: read.pairs), to: &found, answers, reading.finders, record)
        found = Self.numbered(found)
        placeInTime(&found, reading.pages, timeline)
        apply(answers, to: &found, reading.pages, &reading.report)
        let merged = Self.joined(found)
        reading.facts = merged.filter { $0.owner != nil }
        reading.questions = merged.filter { $0.owner == nil }
        let who = WhoIsWho(record, reading.pages, reading.finders.first?.people, ties: merged.filter { $0.kind == .ties })
        reading.whoIsWho = who.questions()
        reading.who = who
        let order = Dictionary(reading.pages.enumerated().map { ($1.block, $0) }, uniquingKeysWith: { first, _ in first })
        reading.tieCache = said
        if let suggester {
            let all = OpenTies.all(BookPart.parts(of: reading.pages, record, room: suggester.room), for: suggester)
            reading.tieCache.drop(besides: all.map { ($0.id, $0.lines) })
            reading.openTies = all.filter { said.answers[$0.id] == nil }
        }
        reading.ties = [Tie].joined(who.allTies(Self.ties(found, record) + reading.tieCache.ties(reading.finders, record), besides: reading.whoIsWho)) { order[$0.block] ?? .max }
        let clashes = Clashes(facts: found, finders: reading.finders)
        reading.pairs = clashes.pairs(besides: answers, and: read.pairs) + clashes.ties(reading.ties, besides: answers)
        return reading
    }

    /// Asks about one phrase. Keep the answer with `FactCache.keep`, and the next reading uses it. Whoever calls this decides how
    /// long it may take.
    /// - Returns: the word for a kind, or nothing if it fits none.
    public func ask(_ phrase: OpenPhrase) async throws(ModelProblem) -> String {
        guard let sorter else { throw .unavailable }
        do {
            let answer = try await sorter.sort(phrase.question)
            // A model that repeats the question would otherwise leave the author's words in the cache.
            return kinds.kind(answer, about: phrase.question.about) == nil ? "" : answer
        } catch {
            throw ModelProblem(error)
        }
    }

    /// Asks about one part of the book. Keep the answer with `TieCache.keep`, and the next reading uses what holds of it.
    public func ask(_ part: OpenTies) async throws(ModelProblem) -> [SaidTie] {
        guard let suggester else { throw .unavailable }
        do {
            return try await suggester.ties(in: part.question)
        } catch {
            throw ModelProblem(error)
        }
    }

    /// Asks about one part of the book. Keep the answer with `SaidFactCache.keep`, and the next reading uses what holds of it.
    public func ask(_ part: OpenFacts) async throws(ModelProblem) -> [SaidFact] {
        guard let factSuggester else { throw .unavailable }
        do {
            return try await factSuggester.facts(in: part.question)
        } catch {
            throw ModelProblem(error)
        }
    }

    // MARK: The text

    private func pages(
        of project: Project, _ record: StoryRecord, _ previous: FactReading?, _ unknown: inout Set<LanguageTag>
    ) -> [Page] {
        let old = Dictionary(previous?.pages.map { ($0.source, $0) } ?? [], uniquingKeysWith: { first, _ in first })
        var names: [BlockID: [Named]] = [:]
        for entity in record.entities {
            for mention in entity.mentions {
                // "The kitchen" is as good a name for a room as any. "The doctor" may be somebody else tomorrow.
                names[mention.passage.block, default: []].append(Named(
                    range: mention.passage.range, item: entity.id, kind: entity.kind, isSure: mention.judgement.isPlain && (entity.isNamed || entity.kind == .known(.place))
                ))
            }
        }
        // Where two names overlap, the longer one stands.
        names = names.mapValues { list in
            list.sorted { $0.range.count > $1.range.count }.reduce(into: []) { kept, name in
                if !kept.contains(where: { $0.range.overlaps(name.range) }) { kept.append(name) }
            }
        }
        var pages: [Page] = [], scene = 0
        for id in project.outline.all {
            guard let section = project.sections[id], !Pieces.outsideTheStory.contains(section.header.role) else { continue }
            let world = project.world(of: id)
            func add(_ blocks: [TextBlock], in outer: LanguageTag, isAside: Bool, _ number: Int) {
                for block in blocks {
                    let tag = block.header.language ?? outer
                    let code = tag.description.lowercased().split { $0 == "-" || $0 == "_" }.first.map(String.init) ?? ""
                    let source = Page.Source(block: block, tag: tag, isAside: isAside, names: names[block.id] ?? [], sceneInSection: number)
                    if var page = old[source] {
                        (page.section, page.world, page.scene) = (id, world, scene)
                        pages.append(page)
                    } else if let language = languages[code], let page = Page(source, section: id, world: world, scene: scene, language: language, time: time) {
                        pages.append(page)
                    } else if block.length > 0 {
                        unknown.insert(tag)
                    }
                    // Footnotes and captions hold paragraphs of their own.
                    for inline in block.inlines {
                        switch inline {
                        case .footnote(let footnote): add(footnote.content, in: tag, isAside: true, number)
                        case .picture(let picture): add(picture.caption, in: tag, isAside: true, number)
                        case .text, .unknown: break
                        }
                    }
                }
            }
            for (number, blocks) in ([section.opening] + section.scenes.map(\.blocks)).enumerated() {
                scene += 1
                add(blocks, in: project.language(of: id), isAside: false, number)
            }
        }
        return pages
    }

    private func finders(_ pages: [Page]) -> [Finder] {
        let people = People(pages)
        // A letter is written by whoever signs it: the name its last paragraph ends with.
        var writers: [Int: Who] = [:], last: Who?
        for index in pages.indices.reversed() {
            guard pages[index].kind == .letter else { last = nil; continue }
            if index + 1 == pages.count || pages[index + 1].kind != .letter || pages[index + 1].scene != pages[index].scene {
                last = pages[index].tokens.last?.person.flatMap { $0.isSure ? .item($0.item) : nil }
            }
            writers[index] = last
        }
        var cue: Who?
        return pages.indices.map { index in
            if pages[index].kind == .cue {
                cue = pages[index].tokens.first?.person.map { .item($0.item) }
            } else if ![.dialogue, .parenthetical].contains(pages[index].kind) {
                cue = nil
            }
            return Finder(pages: pages, number: index, people: people, writer: writers[index], cue: cue)
        }
    }

    /// A phrase depends on its own section, on who writes or speaks, and on what the book shows about its people.
    private func phrases(of reading: FactReading, _ previous: FactReading?) -> [[Phrase]] {
        struct Part: Hashable { var pages: [Page.Source]; var voices: [[Who?]] }
        func parts(_ reading: FactReading) -> [(range: Range<Int>, section: SectionID, part: Part)] {
            var starts = reading.pages.indices.filter { $0 == 0 || reading.pages[$0 - 1].section != reading.pages[$0].section }
            starts.append(reading.pages.count)
            return zip(starts, starts.dropFirst()).map { low, high in
                let finders = reading.finders[low..<high]
                return (low..<high, reading.pages[low].section, Part(pages: finders.map(\.page.source), voices: finders.map { [$0.writer, $0.cue, $0.narrator] }))
            }
        }
        var old: [SectionID: (part: Part, phrases: [[Phrase]])] = [:]
        if let previous, previous.finders.first?.people == reading.finders.first?.people {
            for (range, section, part) in parts(previous) { old[section] = (part, Array(previous.phrases[range])) }
        }
        return parts(reading).flatMap { range, section, part in
            if let known = old[section], known.part == part { return known.phrases }
            return range.map { index in
                var finder = reading.finders[index]
                return finder.read()
            }
        }
    }

    // MARK: Facts

    private func fact(_ phrase: Phrase, _ kind: FactKind, on page: Page, _ record: StoryRecord) -> Fact {
        let words = page.passage(words: phrase.words)
        var owner: Who?, candidates: [Who] = []
        switch phrase.owner {
        case .one(let who): owner = who
        case .open(let list):
            for who in list {
                // Where it isn't sure which of two with the same name is meant, it may be either.
                guard case .item(let id) = who, !page.tokens.contains(where: { $0.name?.item == id && $0.name?.isSure == true }) else { candidates.append(who); continue }
                candidates += record.whoMayBeMeant(by: id).map(Who.item)
            }
            candidates = candidates.enumerated().filter { !candidates[..<$0.offset].contains($0.element) }.map(\.element)
        }
        return Fact(
            id: .init(block: page.block, words: words.quote, number: 0, owner: owner), section: page.section, world: page.world, owner: owner,
            candidates: candidates, kind: kind, words: words, sentence: page.sentence(of: phrase.words.lowerBound), saying: phrase.saying,
            isEarlier: phrase.isEarlier, judgement: Judgement(owner == nil ? .question : .likely, phrase.kind == nil ? [.modelSuggests] : []),
            alsoAt: [], kin: phrase.kin
        )
    }

    /// What is inside what is read by the memory already. Here it only becomes a line on both cards.
    private func containments(_ record: StoryRecord, _ finders: [Finder]) -> [Fact] {
        record.containments.flatMap { link in
            link.evidence.prefix(1).flatMap { passage -> [Fact] in
                guard let finder = finders.first(where: { $0.page.block == passage.block }),
                      let index = finder.page.tokens.firstIndex(where: { $0.range.overlaps(passage.range) }),
                      let saying = finder.saying(at: index) else { return [] }
                let page = finder.page
                return [(link.inner, FactKind.inside), (link.outer, .holds)].map { item, kind in
                    Fact(
                        id: .init(block: page.block, words: passage.quote, number: 0, owner: .item(item)), section: page.section, world: page.world,
                        owner: .item(item), candidates: [], kind: kind, words: passage, sentence: page.sentence(of: index), saying: saying,
                        isEarlier: false, judgement: link.judgement, alsoAt: []
                    )
                }
            }
        }
    }

    /// What the book says of two people in one place.
    private static func ties(_ facts: [Fact], _ record: StoryRecord) -> [Tie] {
        facts.compactMap { fact in
            guard fact.kind == .ties, let kin = fact.kin, let who = kin.who, let whose = kin.whose, let word = TieWord(kin.word), word.isListed,
                  ![who, whose].contains(where: { record.entity($0).map { !$0.isNamed || $0.world != fact.world } ?? true }) else { return nil }
            return Tie(word.isOfSecond ? whose : who, word.isOfSecond ? who : whose, word.relation, in: fact.world, word: word.word, quotes: [fact.words],
                       // Only the story's own plain words are certain, or what the author said of these.
                       basis: kin.isPlain && fact.saying == .told || fact.judgement.certainty == .certain ? .words : .said)
        }
    }

    private static func numbered(_ facts: [Fact]) -> [Fact] {
        var seen: [Fact.ID: Int] = [:]
        return facts.map { fact in
            var fact = fact
            let number = seen[fact.id, default: 0]
            seen[fact.id] = number + 1
            fact.id.number = number
            return fact
        }
    }

    /// The last thing on the timeline before a fact, in the same chapter and told by the story itself.
    private func placeInTime(_ facts: inout [Fact], _ pages: [Page], _ timeline: Timeline?) {
        guard let timeline else { return }
        let order = Dictionary(pages.enumerated().map { ($1.block, $0) }, uniquingKeysWith: { first, _ in first })
        let moments = timeline.moments.compactMap { moment -> (page: Int, at: Int, section: SectionID, id: MomentID)? in
            guard let expression = moment.expression, expression.telling == .narrated, moment.placement.days != nil,
                  let page = order[expression.passage.block] else { return nil }
            return (page, expression.passage.range.lowerBound, expression.section, moment.id)
        }
        for index in facts.indices where !facts[index].isEarlier {
            let fact = facts[index]
            guard let page = order[fact.words.block] else { continue }
            facts[index].when = moments.last { $0.section == fact.section && ($0.page, $0.at) < (page, fact.sentence.range.upperBound) }?.id
        }
    }

    /// The same words about the same one, said in the same way, are one fact in several places. So is the same conclusion,
    /// whatever words it rests on and wherever each time is put.
    private static func joined(_ facts: [Fact]) -> [Fact] {
        struct Same: Hashable { var owner: Who; var kind: FactKind?; var saying: Saying; var words: String; var conclusion: Conclusion?; var isEarlier = false }
        var known: [Same: Int] = [:], result: [Fact] = []
        for fact in facts {
            guard let owner = fact.owner else { result.append(fact); continue }
            let same = fact.conclusion.map { Same(owner: owner, saying: fact.saying, words: "", conclusion: $0, isEarlier: fact.isEarlier) }
                ?? Same(owner: owner, kind: fact.kind, saying: fact.saying, words: fact.words.quote.string.lowercased())
            if let index = known[same], fact.judgement != .author || result[index].judgement == .author {
                result[index].alsoAt.append(fact.words)
            } else {
                known[same] = result.count
                result.append(fact)
            }
        }
        return result
    }

    // MARK: Answers

    private func apply(_ answers: [FactAnswer], to facts: inout [Fact], _ pages: [Page], _ report: inout FactReport) {
        for answer in answers {
            let passages = switch answer {
            case .fact(let one, of: _, _, _), .notAbout(let one, _, _), .notAFact(let one, _): [one]
            case .bothRight(let one, let two, _, _): [one, two]
            }
            let places = passages.compactMap { passage in pages.first { $0.block == passage.block }.flatMap { page in page.find(passage).map { (page, $0) } } }
            guard places.count == passages.count, let (page, range) = places.first else {
                report.unplacedAnswers.append(answer)
                continue
            }
            let place = page.passage(range)
            switch answer {
            case .fact(_, of: let item, let kind, let conclusion):
                func isMeant(_ fact: Fact) -> Bool { fact.words.block == page.block && fact.words.range.overlaps(range) && fact.conclusion == conclusion }
                func isSettled(_ fact: Fact) -> Bool { isMeant(fact) && (fact.owner == .item(item) || fact.owner == nil || fact.isOpen && fact.kind == kind) }
                let old = facts.first(where: isSettled)
                let index = facts.firstIndex(where: isMeant) ?? facts.count
                // What was found about somebody else in the same words stays: "Ilse's brother Tom" is about both.
                facts.removeAll(where: isSettled)
                guard let first = page.tokens.firstIndex(where: { $0.range.overlaps(range) }) else { continue }
                facts.insert(Fact(
                    id: .init(block: page.block, words: place.quote, number: old?.id.number ?? 0, owner: .item(item), conclusion: conclusion), section: page.section,
                    world: page.world, owner: .item(item), candidates: [], kind: kind, words: place, sentence: page.sentence(of: first),
                    saying: old?.saying ?? .told, isEarlier: old?.isEarlier ?? false, judgement: .author, when: old?.when, alsoAt: [], kin: old?.kin?.with(item)
                ), at: min(index, facts.count))
            case .notAbout(_, let item, let conclusion):
                facts.removeAll { $0.isDenied(at: place, conclusion) && $0.owner == .item(item) }
                // "Her brother Tobin" is on his card too. If it isn't about her, he is nobody's brother by these words.
                for index in facts.indices where facts[index].isDenied(at: place, conclusion) {
                    if let kin = facts[index].kin, [kin.who, kin.whose].contains(item) { facts[index].kin = nil }
                }
                for index in facts.indices where facts[index].isDenied(at: place, conclusion) { facts[index].candidates.removeAll { $0 == .item(item) } }
                facts.removeAll { $0.isDenied(at: place, conclusion) && $0.owner == nil && $0.candidates.isEmpty }
            case .notAFact(_, let conclusion): facts.removeAll { $0.isDenied(at: place, conclusion) }
            case .bothRight: break
            }
        }
    }
}

extension Page {
    /// Where the words of an answer are now: at the same place, or at the only place that still has them.
    func find(_ passage: Passage) -> Range<Int>? {
        let quote = passage.quote.string
        guard !quote.isEmpty else { return nil }
        if passage.range.upperBound <= text.utf16.count, text.words(at: passage.range) == quote { return passage.range }
        return text.onlyPlace(of: quote)
    }
}
