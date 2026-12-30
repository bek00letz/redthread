import Foundation
import PracticeStories
import ProjectModel
import StoryMemory
import Testing

/// Scores the memory against the practice stories. Every kind of answer is scored, good and bad, because
/// the promise is about all of them: nothing wrong may be certain.
@Suite(.serialized) struct ScoreTests {
    /// Where the suggestions come from. Only `recorded` is a real model.
    enum Source: String, CaseIterable {
        case careful = "Hand-written, all correct"
        case forgetful = "Hand-written, full names only"
        case confused = "Hand-written, badly wrong"
        case recorded = "Apple's model, recorded"
    }

    /// What is true in a story: who each written form can mean, and which place is in which.
    struct Truth {
        var names: [String: Set<String>] = [:]
        var forms: [(main: String, also: String)] = []
        var inside: [String: String?] = [:]
        var suggestions: [Suggestion.Name] = []
    }

    struct Answers: Decodable {
        struct Same: Decodable { var person: String, also: [String] }
        struct Place: Decodable { var place: String, inside: String? }
        struct Evidence: Decodable { var chapter: Int, quote: String }
        struct Case: Decodable { var id: String, evidence: [Evidence] }
        var same_person: [Same]?
        var places: [Place]
        var not_mistakes: [Case]?
    }

    static func answers(_ story: String) throws -> Answers {
        let file = story == "cut-rope" ? PracticeStory.root.appending(path: "Fixtures/Stories/cut-rope/answers.json")
            : PracticeStory.fixtures.appending(path: "\(story)-answers.json")
        return try JSONDecoder().decode(Answers.self, from: Data(contentsOf: file))
    }

    static func truth(_ story: PracticeStory) throws -> Truth {
        let answers = try answers(story.name)
        var truth = Truth()
        for place in answers.places {
            truth.inside[place.place] = .some(place.inside)
            // A place may be named only as the surroundings of another.
            if let outer = place.inside, !answers.places.contains(where: { $0.place == outer }), truth.names[outer] == nil {
                truth.names[outer] = ["place " + outer]
                truth.suggestions.append(.init(outer, .place))
            }
            truth.names[place.place] = ["place " + place.place]
            truth.suggestions.append(.init(place.place, .place))
        }
        if let same = answers.same_person {
            // The answers do not mention Lena or Anton, who have one name each here, and a short form for him.
            for person in same + [.init(person: "Lena", also: []), .init(person: "Anton Brandt", also: ["Anton"])] {
                for name in [person.person] + person.also { truth.names[name, default: []].insert(person.person) }
                truth.suggestions += ([person.person] + person.also).map {
                    .init($0, .person, form: $0.first!.isLowercase ? .title : .name, sameAs: $0 == person.person ? nil : person.person)
                }
            }
            truth.forms = same.flatMap { person in person.also.map { (person.person, $0) } }
            truth.suggestions.append(.init("her father", .person, form: .implied, sameAs: "Anton Brandt"))
            truth.names["her father"] = ["Anton Brandt"]
        } else {
            for (who, marks) in Dictionary(grouping: story.marks.filter(\.isPerson), by: \.who).sorted(by: { $0.key < $1.key }) {
                // The fullest form is the main one.
                let forms = Set(marks.map { $0.isTitle ? $0.words.lowercased() : $0.words }).sorted {
                    let one = ($0.split(separator: " ").count, $0.first!.isUppercase ? 1 : 0), two = ($1.split(separator: " ").count, $1.first!.isUppercase ? 1 : 0)
                    return one == two ? $0 < $1 : (one.1, one.0) > (two.1, two.0)
                }
                let main = forms.first { !$0.contains(".") } ?? forms[0]
                for form in forms { truth.names[form, default: []].insert(who) }
                truth.forms += forms.filter { $0 != main }.map { (main, $0) }
                truth.suggestions += forms.map { .init($0, .person, form: $0.first!.isLowercase ? .title : .name, sameAs: $0 == main ? nil : main) }
            }
        }
        return truth
    }

    static func suggester(_ source: Source, _ truth: Truth, _ story: PracticeStory) throws -> any NameSuggester {
        switch source {
        case .careful:
            return FakeModel(truth.suggestions, inside: truth.inside.compactMap { inner, outer in
                outer.map { .init(inner, in: $0, quote: inner) }
            })
        case .forgetful:
            return FakeModel(truth.suggestions.filter { $0.sameAs == nil }.map { .init($0.written, $0.kind) })
        case .confused:
            // The slips seen in docs/READING-TEST.md: everyone filed under one person, dates and peoples listed
            // as people, invented names, a person taken for a place, and places inside each other at random.
            let names = truth.suggestions, places = truth.inside.keys.sorted()
            return Asked { request in
                let here = names.filter { request.passage.localizedCaseInsensitiveContains($0.written) }
                let first = here.first { $0.kind == .person }?.written
                let wrong = here.enumerated().map { index, name in
                    Suggestion.Name(name.written, index % 5 == 4 ? .place : name.kind, sameAs: first)
                }
                let noise = ["October", "Saturday", "Tuesday", "Friday", "August", "Monday", "Nobody", "She", "He", "Napoleon"]
                return Suggestion(
                    names: wrong + noise.map { .init($0, .person, sameAs: first) },
                    inside: places.flatMap { one in places.map { .init(one, in: $0, quote: String(request.passage.prefix(400))) } }
                )
            }
        case .recorded:
            return try Replay(story.name)
        }
    }

    /// Gives back what the model said, word for word.
    struct Replay: NameSuggester {
        let recording: Recording
        var fingerprint: String { recording.model }

        init(_ story: String) throws {
            recording = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: PracticeStory.recording(of: story)))
        }

        func suggest(_ request: SuggestionRequest) async throws -> Suggestion {
            guard let entry = recording.entries.first(where: { $0.passage == request.passage }) else { throw SuggesterProblem.failed }
            if let answer = entry.answer { return answer }
            throw entry.problem ?? .failed
        }
    }

    // MARK: Scoring

    struct Tally {
        var right: [Certainty: Int] = [:]
        var wrong: [Certainty: [String]] = [:]
        var missing: [String] = []

        func line(_ title: String) -> String {
            func count(_ certainty: Certainty) -> String { "\(right[certainty] ?? 0) | \((wrong[certainty] ?? []).count)" }
            return "| \(title) | \(count(.certain)) | \(count(.likely)) | \(right[.question] ?? 0) | \(missing.count) |"
        }
    }

    static func score(_ record: StoryRecord, _ truth: Truth, _ story: PracticeStory) -> (names: Tally, places: Tally, mentions: Tally) {
        var names = Tally(), places = Tally(), mentions = Tally()
        func find(_ name: String) -> [StoryEntity] { record.entities.filter { $0.names.contains { $0.text.lowercased() == name.lowercased() } } }

        for (main, also) in truth.forms {
            let known = find(main).filter { $0.names[0].text == main || truth.names[$0.label] == truth.names[main] }
            if let link = known.lazy.compactMap({ entity in entity.names.first { $0.text.lowercased() == also.lowercased() } }).first {
                names.right[link.judgement.certainty, default: 0] += 1
            } else if known.contains(where: { one in find(also).contains { record.asksAbout(one.id, $0.id) } }) {
                names.right[.question, default: 0] += 1
            } else {
                names.missing.append("\(also) = \(main)")
            }
        }
        // Every link that was made, asked for or not, must be true of someone who has both names.
        for entity in record.entities where entity.names.count > 1 {
            for link in entity.names.dropFirst() {
                let one = truth.names[entity.label] ?? truth.names[entity.label.lowercased()] ?? []
                let two = truth.names[link.text] ?? truth.names[link.text.lowercased()] ?? []
                if one.isDisjoint(with: two) { names.wrong[link.judgement.certainty, default: []].append("\(link.text) = \(entity.label)") }
            }
        }

        for (inner, outer) in truth.inside.sorted(by: { $0.key < $1.key }) {
            guard let one = record.entities.first(where: { $0.label == inner }) else {
                if outer != nil { places.missing.append("\(inner) in \(outer!)") }
                continue
            }
            let found = record.containments.filter { $0.inner == one.id }
            for edge in found where record.entity(edge.outer)?.label != outer {
                places.wrong[edge.judgement.certainty, default: []].append("\(inner) in \(record.entity(edge.outer)?.label ?? "?")")
            }
            guard let outer else { continue }
            if let edge = found.first(where: { record.entity($0.outer)?.label == outer }) {
                places.right[edge.judgement.certainty, default: 0] += 1
            } else if let two = record.entities.first(where: { $0.label == outer }),
                      record.questions.contains(where: { $0.subject == .inside(one.id, two.id) }) {
                places.right[.question, default: 0] += 1
            } else {
                places.missing.append("\(inner) in \(outer)")
            }
        }

        // Mention by mention, where the story is marked. An entity is whoever its main name first means.
        func who(_ entity: StoryEntity) -> String? {
            entity.mentions.lazy.filter { $0.passage.quote.string == entity.label }.compactMap { mention in
                story.marks.first { $0.block == mention.passage.block && $0.range.overlaps(mention.passage.range) }?.who
            }.first ?? entity.mentions.lazy.compactMap { mention in
                story.marks.first { $0.block == mention.passage.block && $0.range.overlaps(mention.passage.range) }?.who
            }.first
        }
        let owners = Dictionary(uniqueKeysWithValues: record.entities.map { ($0.id, who($0)) })
        for mark in story.marks {
            let place = Passage(block: mark.block, range: mark.range, quote: ExactString(mark.words))
            guard let (entity, mention) = record.mention(at: place) else {
                mentions.missing.append(mark.words)
                continue
            }
            if mention.judgement.certainty == .question || owners[entity.id] == mark.who {
                mentions.right[mention.judgement.certainty, default: 0] += 1
            } else {
                mentions.wrong[mention.judgement.certainty, default: []].append("\(mark.words) (\(mark.who)) taken for \(entity.label)")
            }
        }
        if !story.marks.isEmpty {
            for entity in record.entities {
                for mention in entity.mentions where mention.judgement.certainty > .question && !story.marks.contains(where: {
                    $0.block == mention.passage.block && $0.range.overlaps(mention.passage.range)
                }) { mentions.wrong[mention.judgement.certainty, default: []].append("\(mention.passage.quote) is nobody") }
            }
        }
        return (names, places, mentions)
    }

    @Test func nothingWrongIsCertain() async throws {
        var lines: [String] = []
        for story in try PracticeStory.all() {
            let truth = try Self.truth(story)
            lines += ["", "### \(story.name)"]
            for source in Source.allCases {
                if source == .recorded, !FileManager.default.fileExists(atPath: PracticeStory.recording(of: story.name).path) {
                    lines += ["", "**\(source.rawValue):** not recorded yet, so not scored."]
                    continue
                }
                let reading = await MemoryReader(suggester: try Self.suggester(source, truth, story)).read(story.project)
                let score = Self.score(reading.record, truth, story)
                lines += [
                    "", "**\(source.rawValue)**", "",
                    "| | Certain, right | Certain, wrong | Likely, right | Likely, wrong | Question | Missing |",
                    "|---|--:|--:|--:|--:|--:|--:|",
                    score.names.line("Same person"), score.places.line("Place inside place"),
                ]
                if !story.marks.isEmpty { lines.append(score.mentions.line("Single mentions")) }
                lines += ["", "Questions for the author: \(reading.record.questions.count). Passages not read: \(reading.report.unread.count)."]
                for (title, tally) in [("Names", score.names), ("Places", score.places), ("Mentions", score.mentions)] {
                    for certainty in Certainty.allCases.reversed() {
                        for wrong in tally.wrong[certainty] ?? [] { lines.append("- \(title), wrong and \(certainty): \(wrong)") }
                    }
                    if !tally.missing.isEmpty { lines.append("- \(title), missing: \(tally.missing.joined(separator: ", "))") }
                    #expect((tally.wrong[.certain] ?? []).isEmpty, "\(story.name), \(source.rawValue)")
                }
            }
        }
        let report = lines.joined(separator: "\n") + "\n"
        print(report)
        if let path = ProcessInfo.processInfo.environment["MEMORY_SCORES"], !path.isEmpty {
            try report.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    /// The four things in the practice story that only look like mistakes must not join anyone wrongly.
    @Test(arguments: [Source.careful, .forgetful, .confused])
    func whatOnlyLooksLikeAMistakeJoinsNobody(source: Source) async throws {
        let story = try PracticeStory.cutRope()
        let truth = try Self.truth(story), cases = try #require(try Self.answers(story.name).not_mistakes)
        #expect(cases.count == 4)
        let record = await MemoryReader(suggester: try Self.suggester(source, truth, story)).read(story.project).record
        let people = ["Ilse Brandt", "Marta Brandt", "Odo Farrow", "Lena", "Anton Brandt"]
        #expect(Set(people.compactMap { record.one($0)?.id }).count == people.count)
        for evidence in cases.flatMap(\.evidence) {
            let place = story.project.passage(evidence.quote)
            let block = try #require(story.project.sections.values.lazy.compactMap { $0.block(place.block) }.first)
            for mention in record.entities.flatMap({ entity in entity.mentions.map { (entity, $0) } }) where mention.1.passage.block == block.id {
                let one = truth.names[mention.0.label] ?? [], two = truth.names[mention.1.passage.quote.string.lowercased()]
                    ?? truth.names[mention.1.passage.quote.string] ?? []
                #expect(!one.isDisjoint(with: two), "\(mention.1.passage.quote) taken for \(mention.0.label)")
            }
            #expect(record.mention(at: place).map { $0.entity.isNamed || $0.mention.judgement.certainty == .question } ?? true)
        }
        #expect(record.one("a dead man") == nil)
    }
}
