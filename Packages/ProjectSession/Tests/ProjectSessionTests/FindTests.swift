import Foundation
import InventedText
import ProjectFile
import ProjectModel
import Testing
@testable import ProjectSession

@Suite("Find")
struct FindTests {
    @Test("Words that no search has found are at the same place on the page")
    func passages() async throws {
        let project = try InventedText.tides().project, result = try #require(await BookFinder().find(FindQuery("tide"), in: project))
        var checked = Set<String>()
        for match in result.matches {
            guard case .block(let block) = match.text.place else { continue }
            let passage = Passage(block: block, range: match.range, quote: "")
            let places = project.outline.all.compactMap { project.sections[$0] }.map(PagePlaces.init)
            let found = places.compactMap { $0.range(of: passage) }
            #expect(found == places.compactMap { $0.range(of: match) } && found.count == 1)
            switch match.text.kind {
            case .words: checked.insert("words")
            case .footnote: checked.insert("footnote")
            case .caption: checked.insert("caption")
            case .title, .sceneTitle: break
            }
        }
        #expect(checked == ["words", "footnote", "caption"])
        let first = try #require(project.outline.all.first.flatMap { project.sections[$0] })
        #expect(PagePlaces(first).range(of: Passage(block: BlockID(UUID()), range: 0..<1, quote: "")) == nil)
    }

    @Test("The sentence around words that no search has found")
    func sentenceAround() {
        let text: ExactString = "It rained. He had red hair and a key. Nobody asked."
        let place = Range((text.string as NSString).range(of: "red hair"))!, sentence = FoundSentence(around: place, in: text)
        #expect(sentence.before == "He had " && sentence.words == "red hair" && sentence.after.hasPrefix(" and a key.") && !sentence.after.contains("Nobody"))
        // Words that are gone by now are no reason to stop.
        #expect(FoundSentence(around: 400..<420, in: text).words.isEmpty)
    }

    private func book(_ paragraphs: [String], _ language: LanguageTag = "en") throws -> Project {
        var ids = IdentityMaker(InventedText.Dice(5))
        var project = Project(id: ids.make(), title: "", language: language)
        let id = try project.addSection(role: .chapter, ids: &ids), header = try #require(project.sections[id]?.header)
        try project.setSection(ProjectSection(header: header, opening: paragraphs.map { TextBlock(id: ids.make(), text: ExactString($0)) }))
        return project
    }

    private func found(_ query: FindQuery, in text: String, _ language: LanguageTag = "en") async throws -> [String] {
        let result = try #require(await BookFinder().find(query, in: try book([text], language)))
        return result.matches.map { (text as NSString).substring(with: NSRange($0.range)) }
    }

    @Test("What is only written differently is the same word", arguments: [
        ("don't", "Don’t go. don't. DON‘T", ["Don’t", "don't", "DON‘T"]),
        ("“yes”", "\"Yes\" and “yes” and „yes‟", ["\"Yes\"", "“yes”", "„yes‟"]),
        ("a b", "a\u{A0}b a\u{202F}b a b", ["a\u{A0}b", "a\u{202F}b", "a b"]),
        ("cafe\u{301}", "café cafe\u{301} cafe", ["café", "cafe\u{301}"]),
        ("café", "café cafe\u{301} cafe", ["café", "cafe\u{301}"]),
        ("cafe", "Café cafe\u{301} cafe", ["Café", "cafe\u{301}", "cafe"]),
        ("harbour", "har\u{AD}bour", ["har\u{AD}bour"]),
    ])
    func same(_ query: String, _ text: String, _ expected: [String]) async throws {
        #expect(try await found(FindQuery(query), in: text) == expected)
    }

    /// The page shows ANSGAR and round brackets. The book says what was typed, and that is what is looked for.
    @Test("In a script a name is found and replaced as it was typed, whatever the page shows")
    func inAScript() async throws {
        var ids = IdentityMaker(InventedText.Dice(6)), project = Project(id: ids.make(), form: .screenplay)
        let id = try project.addSection(role: .script, ids: &ids), header = try #require(project.sections[id]?.header)
        let lines: [(BlockKind, ExactString)] = [(.sceneHeading, "int. Ansgar’s kitchen"), (.cue, "Ansgar (V.O.)"), (.parenthetical, "to Ansgar"), (.dialogue, "Me?")]
        try project.setSection(ProjectSection(header: header, scenes: [ProjectScene(id: ids.make(), blocks: lines.map { TextBlock(id: ids.make(), kind: $0.0, text: $0.1) })]))
        let result = try #require(await BookFinder().find(FindQuery("Ansgar", matchesCase: true), in: project))
        #expect(result.matches.count == 3)
        #expect(try #require(await BookFinder().find(FindQuery("("), in: project)).matches.count == 1)
        try project.rename(ReplacePlan(result, with: "Marek").changes)
        #expect(project.sections[id]?.scenes[0].blocks.map(\.plainText) == ["int. Marek’s kitchen", "Marek (V.O.)", "to Marek", "Me?"])
    }

    @Test("Letters of many languages", arguments: [
        ("și", "Și şi s\u{326}i si", "ro", ["Și", "şi", "s\u{326}i"]),
        ("si", "Și şi si", "ro", ["Și", "şi", "si"]),
        ("masse", "Maße Masse", "de", ["Masse"]),
        ("maße", "Maße Masse MAẞE", "de", ["Maße", "MAẞE"]),
        ("ılık", "ILIK ılık ilik İLİK", "tr", ["ILIK", "ılık"]),
        ("ilik", "ILIK ılık ilik İLİK", "tr", ["ilik", "İLİK"]),
        ("istanbul", "İstanbul Istanbul", "en", ["İstanbul", "Istanbul"]),
        ("σας", "ΣΑΣ σας", "el", ["ΣΑΣ", "σας"]),
        ("שלום", "אמר שלום ושלום", "he", ["שלום", "שלום"]),
        ("👩", "👩‍🚀 👩", "en", ["👩"]),
        ("🏽", "👋🏽", "en", []),
        ("が", "か が", "ja", ["が"]),
        ("か", "か が", "ja", ["か"]),
    ])
    func languages(_ query: String, _ text: String, _ language: String, _ expected: [String]) async throws {
        #expect(try await found(FindQuery(query), in: text, LanguageTag(name: ExactString(language))) == expected)
    }

    @Test func caseAndWholeWords() async throws {
        let text = "Tide, tides and riptide. TIDE’s tide-table, _tide 2tide"
        #expect(try await found(FindQuery("tide"), in: text).count == 7)
        #expect(try await found(FindQuery("tide", matchesCase: true), in: text).count == 5)
        #expect(try await found(FindQuery("tide", wholeWords: true), in: text) == ["Tide", "TIDE", "tide"])
        #expect(try await found(FindQuery("Tide", matchesCase: true, wholeWords: true), in: text) == ["Tide"])
        #expect(try await found(FindQuery("世界", wholeWords: true), in: "世界は広い", "ja") == ["世界"])
        #expect(try await found(FindQuery(", ", wholeWords: true), in: text).count == 2)
    }

    @Test func nothingOverlapsAndNothingIsEmpty() async throws {
        #expect(try await found(FindQuery("aa"), in: "aaaaa") == ["aa", "aa"])
        for nothing in ["", "\u{AD}", "\u{FFFC}", "a\u{FFFC}"] {
            #expect(FindQuery(nothing).isEmpty)
            #expect(try await found(FindQuery(nothing), in: "aaaaa").isEmpty)
        }
        #expect(!FindQuery(" ").isEmpty)
        let two = try #require(await BookFinder().find(FindQuery("end begin"), in: try book(["The end", "begin again"])))
        #expect(two.matches.isEmpty, "Nothing goes from one paragraph into the next")
    }

    // MARK: Against a slow and plain search

    /// Every character of the made-up texts, with what it is, written down by hand.
    private static let letters: [(text: String, plain: String, isCapital: Bool, accent: String, isWord: Bool)] = [
        ("e", "e", false, "", true), ("E", "e", true, "", true), ("é", "e", false, "´", true), ("e\u{301}", "e", false, "´", true),
        ("É", "e", true, "´", true), ("è", "e", false, "`", true), ("s", "s", false, "", true), ("S", "s", true, "", true),
        ("ș", "s", false, ",", true), ("ş", "s", false, ",", true), ("Ș", "s", true, ",", true), ("ß", "ß", false, "", true),
        ("'", "'", false, "", false), ("’", "'", false, "", false), ("‘", "'", false, "", false), ("“", "\"", false, "", false),
        ("\"", "\"", false, "", false), (" ", " ", false, "", false), ("\u{A0}", " ", false, "", false), ("-", "-", false, "", false),
        ("ı", "ı", false, "", true), ("i", "i", false, "", true), ("I", "i", true, "", true), ("İ", "i", true, "·", true),
        ("👩‍🚀", "👩‍🚀", false, "", false), ("🙂", "🙂", false, "", false), ("א", "א", false, "", true), ("\u{AD}", "", false, "", false),
    ]

    private static func slowly(_ query: FindQuery, _ wanted: [Int], in text: [Int]) -> [Range<Int>] {
        let wanted = wanted.map { letters[$0] }.filter { $0.plain != "" }
        var seen: [(index: Int, from: Int, to: Int)] = [], position = 0
        for index in text {
            let length = letters[index].text.utf16.count
            if letters[index].plain != "" { seen.append((index, position, position + length)) }
            position += length
        }
        var found: [Range<Int>] = [], start = 0
        while !wanted.isEmpty, start + wanted.count <= seen.count {
            let end = start + wanted.count
            let fits = zip(wanted, seen[start..<end]).allSatisfy { want, place in
                let there = letters[place.index]
                return want.plain == there.plain && (want.accent == "" || want.accent == there.accent)
                    && (!query.matchesCase || want.isCapital == there.isCapital)
            }
            func isEdge(_ place: Int) -> Bool {
                place == 0 || place == seen.count || !letters[seen[place - 1].index].isWord || !letters[seen[place].index].isWord
            }
            if fits, !query.wholeWords || (isEdge(start) && isEdge(end)) {
                found.append(seen[start].from..<seen[end - 1].to)
                start = end
            } else {
                start += 1
            }
        }
        return found
    }

    @Test("Finds what a slow and plain search finds, also after the text changed", arguments: 0..<40)
    func likeThePlainSearch(_ seed: UInt64) async throws {
        var dice = InventedText.Dice(seed + 900)
        let few = (0..<6).map { _ in Int.random(in: Self.letters.indices, using: &dice) }
        func some(_ count: ClosedRange<Int>) -> [Int] {
            (0..<Int.random(in: count, using: &dice)).map { _ in few.randomElement(using: &dice)! }
        }
        func text(_ indices: [Int]) -> String { indices.map { Self.letters[$0].text }.joined() }
        let finder = BookFinder()
        var paragraphs = (0..<6).map { _ in some(0...30) }
        for _ in 0..<25 {
            let wanted = some(1...3)
            let query = FindQuery(text(wanted), matchesCase: Bool.random(using: &dice), wholeWords: Bool.random(using: &dice))
            let project = try book(paragraphs.map(text)), result = try #require(await finder.find(query, in: project))
            let expected = paragraphs.flatMap { Self.slowly(query, wanted, in: $0) }
            #expect(result.matches.map(\.range) == expected, "seed \(seed), \(query)")
            paragraphs[Int.random(in: 0..<6, using: &dice)] = some(0...30)
        }
    }

    // MARK: Where it was found

    @Test func saysTheNumberOfAChapterOnce() async throws {
        var project = try InventedText.tides().project, ids = IdentityMaker(InventedText.Dice(5))
        let chapters = project.outline[.body].map(\.section)
        try project.updateSection(chapters[0]) { $0.title = "Chapter 1: The lamp" }
        let aside = try project.addSection(role: .chapter, title: "Chapter 9: The tide", in: .unplaced, ids: &ids)
        let result = try #require(await BookFinder().find(FindQuery("tide"), in: project))
        let names = Dictionary(uniqueKeysWithValues: result.chapters.map { ($0.id, $0.name) })
        #expect(names[chapters[0]] == "Chapter 1: The lamp")
        #expect(names[chapters[1]] == "Chapter 2 · High tide")
        #expect(names[aside] == "Not placed · Chapter 9: The tide")
    }

    @Test func saysWhereEverythingIs() async throws {
        let project = try InventedText.tides().project, result = try #require(await BookFinder().find(FindQuery("tide"), in: project))
        #expect(result.chapters.map(\.name) == [
            "Epigraph", "Chapter 1 · The crossing", "Chapter 2 · High tide", "Not placed · Cut: the auction",
        ])
        let places = result.chapters.map { chapter in result.matches[chapter.matches].map { chapter.place(of: $0) } }
        #expect(places[1] == [nil, nil, "Footnote 1", nil, nil, nil, nil, "Scene title", nil].sortedLike(places[1]))
        #expect(places[2] == ["Title", nil, "Caption"].sortedLike(places[2]))
        #expect(result.matches.count == 14)

        // On the page every one is where its words are, and the scene title is only in the sidebar.
        let id = result.chapters[1].id, section = try #require(project.sections[id]), text = section.plainText as NSString
        let page = try #require(await BookFinder().find(FindQuery("tide"), in: project, .page(id))), pages = PagePlaces(section)
        #expect(page.matches.count == 8)
        for match in page.matches {
            let range = try #require(pages.range(of: match)), words = text.substring(with: NSRange(range))
            if match.text.kind == .words { #expect(words.lowercased() == "tide") } else { #expect(words == "\u{FFFC}") }
        }
        #expect(pages.all(page.matches).count == 8)
    }

    @Test func aRowIsTheSameRowAfterTypingAroundIt() async throws {
        let finder = BookFinder(), query = FindQuery("tide")
        let old = try #require(await finder.find(query, in: try book(["A tide, a tide and a tide."])))
        func following(_ index: Int, _ text: String) async throws -> [Int] {
            let new = try #require(await finder.find(query, in: try book([text])))
            return old.following([old.matches[index].id], to: new).map(\.start)
        }
        #expect(try await following(1, "Again a tide, a tide and a tide.") == [16])
        #expect(try await following(0, "A tide, a tide and a grey tide.") == [2])
        #expect(try await following(1, "A tide, a wave and a tide.") == [])
        #expect(try await following(2, "A tide, a wave and a tide.") == [21])
    }

    @Test func showsTheSentence() async throws {
        let text = "It was late. Before the bells had rung the old tide met the new tide at the wall. Nobody saw."
        let result = try #require(await BookFinder().find(FindQuery("tide"), in: try book([text])))
        let first = FoundSentence(0, in: result)
        #expect([first.before, first.words, first.after] == ["…the bells had rung the old ", "tide", " met the new tide at the wall."])
        let plan = ReplacePlan(result, with: "wave")
        #expect(FoundSentence(1, in: result, plan).before == "…the old wave met the new ")
        #expect(FoundSentence(0, in: result, plan).after == " met the new wave at the wall.")
        let one = ReplacePlan(result, with: "wave", leftOut: [result.matches[1].id])
        #expect(FoundSentence(0, in: result, one).after == " met the new tide at the wall.")
        #expect(FoundSentence(1, in: result, one).state == .found)
        #expect(FoundSentence(0, in: result, ReplacePlan(result, with: "")).state == .takenOut)
    }
}

extension [String?] {
    /// The same places in any order, because a footnote is read after the paragraph it is in.
    fileprivate func sortedLike(_ other: [String?]) -> [String?] {
        sorted { ($0 ?? "") < ($1 ?? "") } == other.sorted { ($0 ?? "") < ($1 ?? "") } ? other : self
    }
}

@MainActor
@Suite("Replace")
struct ReplaceTests {
    let desk: Desk

    init() throws { desk = try Desk() }

    private func find(_ words: String, _ session: ProjectSession, _ scope: BookFinder.Scope = .project) async throws -> FindResult {
        try #require(await BookFinder().find(FindQuery(words), in: session.project, scope))
    }

    @Test("A capital stays a capital", arguments: [
        ("Tide", "wave", "tide", "Wave"), ("tide", "wave", "tide", "wave"), ("TIDE", "wave", "tide", "WAVE"), ("tide", "Wave", "tide", "Wave"),
        ("Tide", "Wave", "tide", "Wave"), ("Tide", "“wave”", "tide", "“Wave”"), ("Tide", "", "tide", ""), ("A", "one", "a", "One"),
        ("NATO", "alliance", "NATO", "alliance"), ("Tide", "iPhone", "tide", "IPhone"),
    ])
    func capitals(_ found: String, _ new: String, _ wanted: String, _ expected: String) {
        #expect(ReplacePlan.keepingCapitals(of: found, in: new, "en", wanted: wanted) == expected)
    }

    @Test func turkishCapitals() {
        #expect(ReplacePlan.keepingCapitals(of: "Su", in: "ince", "tr", wanted: "su") == "İnce")
    }

    @Test func replacesEverywhereAsOneUndoWithAVersion() async throws {
        let session = try desk.open(try desk.save(try InventedText.tides().project, as: "Ferry"))
        let before = session.project, writing = session.package.writing
        let result = try await find("tide", session), out = result.matches[1].id
        let plan = ReplacePlan(result, with: "wave", leftOut: [out])
        #expect(plan.count == 13)
        let kept = try #require(try await session.replaceAll(plan, undoName: "Replace all", keeping: "Before"))
        #expect(try await session.contents(of: kept).project == before)
        #expect(session.package.writing == writing, "Replacing is no writing")
        #expect(session.undoName == "Replace all")
        #expect(try await find("tide", session).matches.map(\.id.place) == [out.place])
        #expect(try await find("wave", session).matches.count == 13)
        let crossing = session.project.outline[.body][0].section, section = try #require(session.project.sections[crossing])
        #expect(section.scenes[1].header.record.title == "Before the wave")
        #expect(section.plainText.contains("HIGH WAVE, it said"))

        // The new words look like the first letter they replace, and nothing beside them changed.
        let styled = section.scenes[0].blocks[1].inlines.compactMap { if case .text(let text, let marks) = $0 { (text.string, marks.styles) } else { nil } }
        #expect(styled[0] == ("Ansgar had been told that the ", []))
        #expect(styled[1] == ("wave", [.emphasis]))
        #expect(styled[2] == (" would wait for a man who was polite to it", []))
        session.undo()
        #expect(session.project == before)
        session.redo()
        #expect(try await find("wave", session).matches.count == 13)
        await session.close()
    }

    @Test func refusesWhatTheListNeverShowed() async throws {
        let session = try desk.open(try desk.save(try InventedText.tides().project, as: "Ferry"))
        let plan = ReplacePlan(try await find("tide", session), with: "wave"), crossing = session.project.outline[.body][0].section
        try session.change("Typing") { project, ids in
            try project.type("Low ", replacing: 0..<0, in: crossing, ids: &ids)
            return nil
        }
        let before = session.project, versions = try await session.versions().versions.count
        await #expect(throws: EditError.textChanged) { try await session.replaceAll(plan, undoName: "Replace all", keeping: "Before") }
        #expect(session.project == before)
        #expect(try await session.versions().versions.count == versions, "No version of something that did not happen")
        #expect(VersionFailure(EditError.textChanged) == .textChanged)
        // Nothing to do is no failure.
        let nothing = ReplacePlan(try await find("no such words", session), with: "wave")
        #expect(try await session.replaceAll(nothing, undoName: "Replace all", keeping: "Before") == nil)
        await session.close()
    }

    @Test func replacesOne() async throws {
        let session = try desk.open(try desk.save(try InventedText.tides().project, as: "Ferry"))
        let crossing = session.project.outline[.body][0].section, before = session.project
        let plan = ReplacePlan(try await find("tide", session, .page(crossing)), with: "wave"), match = plan.result.matches[0]
        try session.replace(match, in: plan, undoName: "Replace", at: .init(section: crossing, range: 0..<4))
        #expect(session.text(crossing).hasPrefix("Wave first, then wind"))
        #expect(throws: EditError.textChanged) { try session.replace(match, in: plan, undoName: "Replace") }
        session.undo()
        #expect(session.project == before)
        await session.close()
    }

    @Test("There and back is exactly the same project", arguments: 0..<30)
    func thereAndBack(_ seed: UInt64) async throws {
        let session = try desk.open(try desk.save(try InventedText.tides().project, as: "Ferry"))
        var random = RandomChanges(seed + 300, session)
        try random.make(20)
        var dice = InventedText.Dice(seed)
        for _ in 0..<4 {
            let before = session.project, words = ["tide", "e", "the ", "a", "’"].randomElement(using: &dice)!
            let new = ["", "wave", "é", "🙂 two"].randomElement(using: &dice)!
            let result = try await find(words, session)
            let out = Set(result.matches.map(\.id).filter { _ in Int.random(in: 0..<4, using: &dice) == 0 })
            let plan = ReplacePlan(result, with: new, leftOut: out)
            try await session.replaceAll(plan, undoName: "Replace all", keeping: "Before")
            #expect(session.project.problems() == [], "seed \(seed)")
            let after = session.project
            for change in plan.changes {
                let text = NSMutableString(string: change.was.string)
                for part in change.parts.reversed() { text.replaceCharacters(in: NSRange(part.range), with: part.new.string) }
                #expect(after.texts.first { $0.place == change.place }?.text ?? "" == ExactString(text as String), "seed \(seed)")
            }
            if plan.count > 0 {
                session.undo()
                #expect(session.project == before, "seed \(seed)")
                session.redo()
                #expect(session.project == after, "seed \(seed)")
            }
        }
        await session.close()
    }
}
