import Foundation
import ImageIO
import ProjectFile
import ProjectModel
import Testing
import UniformTypeIdentifiers
@testable import WordFiles

/// Random projects, exported and imported again.
///
/// WORD_SEED=n replays one project. WORD_FIRST_SEED=n runs different ones.
@Suite("Round trip")
struct RoundTripTests {
    static let batches = 8
    static let projectsPerBatch = 250
    static let onlySeed = ProcessInfo.processInfo.environment["WORD_SEED"].flatMap { UInt64($0) }
    static let firstSeed = ProcessInfo.processInfo.environment["WORD_FIRST_SEED"].flatMap { UInt64($0) } ?? 0

    @Test("keeps text exactly, and structure apart from the documented differences", arguments: 0..<RoundTripTests.batches)
    func survives(_ batch: Int) throws {
        var seeds = (0..<UInt64(Self.projectsPerBatch)).map { Self.firstSeed + UInt64(batch * Self.projectsPerBatch) + $0 }
        if let only = Self.onlySeed { seeds = batch == 0 ? [only] : [] }
        var failures = 0
        var seen: [String: Int] = [:]
        for seed in seeds {
            do {
                try Self.check(seed, &seen)
            } catch {
                Issue.record("\(error)\n(seed \(seed))")
                print("FAILING SEED \(seed): \(error)")
                failures += 1
                if failures == 3 { return }
            }
        }
        if Self.onlySeed == nil {
            // Proof that the projects really held all of this.
            for thing in ["parts", "untitled", "opening", "scenes", "blank", "footnote", "picture", "caption", "link",
                          "odd link", "language", "right to left", "line break", "tab", "marks", "heading", "kinds",
                          "back", "front", "notes in captions", "looks like a break"] {
                #expect(seen[thing, default: 0] > 10, "“\(thing)” hardly came up")
            }
        }
    }

    struct Difference: Error, CustomStringConvertible { let description: String }

    static func check(_ seed: UInt64, _ seen: inout [String: Int]) throws {
        var maker = RandomProject(seed: seed)
        let project = try maker.make()
        seen.merge(maker.seen, uniquingKeysWith: +)
        guard project.problems().isEmpty else { throw Difference(description: "The random project itself is wrong: \(project.problems())") }

        var options = WordExport.Options(page: .a4)
        options.includesSceneTitles = maker.dice.chance(50)
        options.includesPrivateNotes = maker.dice.chance(30)
        let pictures = maker.pictures
        let file = try WordExport.make(from: project, options: options) { pictures[$0]! }
        let again = try WordExport.make(from: project, options: options) { pictures[$0]! }
        guard file.data == again.data else { throw Difference(description: "Two exports differ") }

        let manuscript = try WordManuscript.read(file.data)
        var ids = IdentityMaker.repeatable(seed ^ 0xFFFF)
        let result = try manuscript.makeProject(manuscript.structure(), form: project.form, ids: &ids)
        guard result.project.problems().isEmpty else { throw Difference(description: "\(result.project.problems())") }

        let before = Kept(project, options), after = Kept(result.project, nil)
        if before != after { throw Difference(description: before.firstDifference(from: after)) }
        guard result.project.title == project.title, result.project.author == project.author,
              result.project.language == project.language else { throw Difference(description: "Title, author or language differ") }
        for (name, data) in result.pictures where pictures[name] != data { throw Difference(description: "A picture changed") }
        // What is left out must be said.
        let losses = result.report.lines(.leftOut).map(\.subject)
        guard losses.isEmpty else { throw Difference(description: "The import reports losses: \(losses)") }
        // A second trip finds nothing left to change.
        let second = try WordExport.make(from: result.project, options: options) { result.pictures[$0]! }
        let final = try WordManuscript.read(second.data)
        let last = try final.makeProject(final.structure(), form: project.form, ids: &ids)
        if Kept(last.project, nil) != after { throw Difference(description: "The second trip differs from the first") }
    }

    @Test("random projects differ from one another")
    func seedsAreIndependent() throws {
        var owners: [String: Set<UInt64>] = [:]
        for seed in UInt64(0)..<200 {
            var maker = RandomProject(seed: seed)
            for block in try maker.make().sections.values.flatMap(\.blocks) where block.plainText.count > 40 {
                owners[block.plainText, default: []].insert(seed)
            }
        }
        #expect(owners.count > 200)
        #expect(owners.values.allSatisfy { $0.count == 1 }, "The same long paragraph came up for different seeds")
    }

    @Test("private things stay private unless asked for")
    func privacy() throws {
        var ids = IdentityMaker.repeatable(1)
        var project = Project(id: ids.make(), title: "Low Water", author: "A. Writer")
        let chapter = try project.addSection(role: .chapter, title: "One", ids: &ids)
        try project.updateSection(chapter) { $0.note = "SECRETSECTION" }
        let first = TextBlock(id: ids.make(), text: "The lamp was lit.")
        let scene = ProjectScene(id: ids.make(), title: "SECRETTITLE", note: "SECRETSCENE", blocks: [first])
        try project.setSection(ProjectSection(header: project.sections[chapter]!.header, scenes: [scene]))
        project.addItem("SECRETPERSON", foundAs: .person, ids: &ids)
        let passage = try #require(project.passage(in: first.id, 4..<8))
        project.addDecision(.onPurpose, passages: [passage], answer: "SECRETANSWER", ids: &ids)
        let loose = try project.addSection(role: .loose, title: "SECRETCUT", in: .unplaced, ids: &ids)
        #expect(project.sections[loose] != nil)

        func text(_ options: WordExport.Options) throws -> (String, WordReport) {
            let file = try WordExport.make(from: project, options: options) { _ in Data() }
            let zip = try ZipReader(file.data, limits: .standard)
            let parts = try zip.entries.keys.sorted().map { String(decoding: try zip.read($0, limit: 1 << 24)!, as: UTF8.self) }
            return (parts.joined(), file.report)
        }
        let (plain, report) = try text(WordExport.Options(page: .a4))
        #expect(!plain.contains("SECRET"))
        #expect(report.count(.privateNotes) == 2)
        #expect(report.count(.privateDecisions) == 1)
        #expect(report.count(.sceneTitles) == 1)
        #expect(report.count(.unplacedSections) == 1)
        #expect(report.count(.storyRecord) == 1)

        var all = WordExport.Options(page: .a4)
        all.includesPrivateNotes = true
        all.includesDecisions = true
        all.includesSceneTitles = true
        let (open, _) = try text(all)
        for word in ["SECRETSECTION", "SECRETSCENE", "SECRETTITLE", "SECRETANSWER"] { #expect(open.contains(word)) }
        // Never, not even then: nobody asked for these.
        for word in ["SECRETPERSON", "SECRETCUT"] { #expect(!open.contains(word)) }
    }

    @Test("a title page is made as long as the author's own says nothing")
    func blankTitlePage() throws {
        var ids = IdentityMaker.repeatable(3), project = Project(id: ids.make(), title: "Low Water", author: "A. Writer")
        try project.addSection(role: .chapter, title: "One", ids: &ids)
        func words() throws -> String {
            let zip = try ZipReader(WordExport.make(from: project) { _ in Data() }.data, limits: .standard)
            return String(decoding: try #require(try zip.read("word/document.xml", limit: 1 << 24)), as: UTF8.self)
        }
        let before = try words(), own = try project.addSection(role: .titlePage, in: .front, ids: &ids)
        #expect(before.contains("Low Water"))
        #expect(try words() == before)
        try project.updateSection(own) { $0.title = "Mine" }
        #expect(try words().contains("Mine") && !words().contains("Low Water"))
    }

    @Test("the notes of joined scenes and chapters go along, as one text and at their place")
    func joinedNotes() throws {
        var ids = IdentityMaker.repeatable(2)
        var project = Project(id: ids.make(), title: "Low Water", author: "")
        func scene(_ text: String, _ note: ExactString) -> ProjectScene {
            ProjectScene(id: ids.make(), title: "", note: note, blocks: [TextBlock(id: ids.make(), text: ExactString(text))])
        }
        func chapter(_ title: ExactString, _ note: ExactString, _ scenes: [ProjectScene]) throws -> SectionID {
            let id = try project.addSection(role: .chapter, title: title, ids: &ids)
            try project.updateSection(id) { $0.note = note }
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: scenes))
            return id
        }
        let first = try chapter("One", "about one", [scene("The lamp was lit.", "NOTE A"), scene("It went out.", "NOTE B")])
        let second = try chapter("Two", "about two", [scene("Nobody came.", "NOTE C"), scene("Then a bell.", "")])
        // Not written yet, so only its note says that it was there.
        _ = try chapter("Three", "", [scene("", "NOTE D"), scene("", "NOTE E")])
        let third = try #require(project.outline[.body].last?.section)
        for section in [first, second, third] { try project.joinSceneToPrevious(project.sections[section]!.scenes[1].id) }
        try project.joinSectionToPrevious(second, ids: &ids)

        // What the author sees in the panel, so nothing can be missing in the file that is there.
        func shown(_ project: Project) -> [String] {
            project.outline[.body].flatMap { node in project.sections[node.section]!.scenes.map { project.note(of: .scene($0.id))!.string } }
        }
        #expect(shown(project).joined(separator: "|").contains("NOTE A\n\nNOTE B"))
        for note in ["about one", "about two", "NOTE A", "NOTE B", "NOTE C", "NOTE D", "NOTE E"] {
            #expect(shown(project).contains { $0.contains(note) }, "\(note)")
        }
        var options = WordExport.Options(page: .a4)
        options.includesPrivateNotes = true
        let file = try WordExport.make(from: project, options: options) { _ in Data() }
        let manuscript = try WordManuscript.read(file.data)
        let back = try manuscript.makeProject(manuscript.structure(), form: project.form, ids: &ids).project
        #expect(shown(back) == shown(project))

        let usual = try WordExport.make(from: project, options: .init(page: .a4)) { _ in Data() }
        let count = project.sections.values.reduce(0) { sum, section in
            sum + (section.headNote.isEmpty ? 0 : 1) + section.scenes.count { !$0.headNote.isEmpty }
        }
        #expect(usual.report.count(.privateNotes) == count, "What stays behind is counted, joined or not")
    }

    @Test("holes go out in their brackets and come back as holes, and nothing tells of brackets that are none")
    func holes() throws {
        var ids = IdentityMaker.repeatable(3)
        var project = Project(id: ids.make(), title: "Low Water", author: "")
        let chapter = try project.addSection(role: .chapter, title: "One", ids: &ids)
        try project.type("He wrote [sic] to [his father's name].", replacing: 0..<0, in: chapter, ids: &ids)
        try project.setHole(false, at: 9, in: chapter)
        let loose = try project.addSection(role: .loose, title: "", in: .unplaced, ids: &ids)
        try project.type("[stays home]", replacing: 0..<0, in: loose, ids: &ids)
        #expect(project.holesInBook.map(\.words) == ["his father's name"] && project.holes.count == 2)

        let file = try WordExport.make(from: project, options: .init(page: .a4)) { _ in Data() }
        let zip = try ZipReader(file.data, limits: .standard)
        for key in zip.entries.keys { #expect(!String(decoding: try zip.read(key, limit: 1 << 26)!, as: UTF8.self).contains("not-a-hole")) }
        #expect(file.report.count(.unknownStyles) == 0)
        let manuscript = try WordManuscript.read(file.data)
        let back = try manuscript.makeProject(manuscript.structure(), form: project.form, ids: &ids).project
        #expect(back.sections[back.outline[.body][0].section]?.plainText == project.sections[chapter]?.plainText)
        #expect(back.holes.map(\.words) == ["sic", "his father's name"])
    }

    @Test("a file says nothing about this Mac, its owner, the time or the app")
    func noTraces() throws {
        var maker = RandomProject(seed: 5)
        let project = try maker.make()
        let pictures = maker.pictures
        let file = try WordExport.make(from: project, options: .init(page: .a4)) { pictures[$0]! }
        let zip = try ZipReader(file.data, limits: .standard)
        let about = String(decoding: try #require(try zip.read("docProps/core.xml", limit: 1 << 20)), as: UTF8.self)
        for word in ["created", "modified", "lastModifiedBy", "revision"] { #expect(!about.contains(word)) }
        #expect(zip.entries["docprops/app.xml"] == nil)
        for key in zip.entries.keys where key.hasSuffix(".xml") || key.hasSuffix(".rels") {
            let text = String(decoding: try zip.read(key, limit: 1 << 26)!, as: UTF8.self)
            #expect(!text.contains(NSUserName()) && !text.contains(NSHomeDirectory()) && !text.contains("w:rsid"))
        }
    }

    @Test("photos lose where they were taken and keep how they were held")
    func pictureDetails() throws {
        let place: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 12.5, kCGImagePropertyGPSLatitudeRef: "N"] as [CFString: Any],
            kCGImagePropertyOrientation: 6,
        ]
        let photo = TestPicture.make(3, type: .jpeg, details: place)
        func facts(_ data: Data) throws -> [CFString: Any] {
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        }
        #expect(try facts(photo)[kCGImagePropertyGPSDictionary] != nil)
        let ready = try #require(PictureFile.prepared(photo))
        #expect(ready.lostDetails)
        #expect(try facts(ready.data)[kCGImagePropertyGPSDictionary] == nil)
        #expect(try facts(ready.data)[kCGImagePropertyOrientation] as? Int == 6)
        // Once clean, it goes through untouched.
        #expect(try #require(PictureFile.prepared(ready.data)).data == ready.data)
        // A type Word cannot show becomes one it can.
        let modern = try #require(PictureFile.prepared(TestPicture.make(4, type: .heic)))
        #expect(modern.type == "png" && modern.wasConverted)
    }

    /// The paragraphs of a chapter as Word shows them, and as they come back.
    private func trip(_ blocks: [TextBlock], _ language: LanguageTag, change: (String) -> String = { $0 }) throws -> (shown: [String], back: [TextBlock]) {
        var ids = IdentityMaker.repeatable(8)
        var project = Project(id: ids.make(), language: language)
        let chapter = try project.addSection(role: .chapter, title: "One", ids: &ids)
        try project.setSection(ProjectSection(header: project.sections[chapter]!.header, scenes: [ProjectScene(id: ids.make(), blocks: blocks)]))
        let file = try ZipReader(WordExport.make(from: project, options: .init(page: .a4)) { _ in Data() }.data, limits: .standard)
        var writer = ZipWriter()
        var document = ""
        for name in file.entries.values.map(\.name).sorted() {
            var content = try #require(try file.read(name, limit: 1 << 20))
            if name == "word/document.xml" {
                document = change(String(decoding: content, as: UTF8.self))
                content = Data(document.utf8)
            }
            try writer.add(name, content)
        }
        let shown = document.components(separatedBy: "<w:pStyle w:val=\"Quote\"/>").dropFirst().map { paragraph in
            paragraph.components(separatedBy: "</w:p>")[0].components(separatedBy: "<w:t xml:space=\"preserve\">").dropFirst()
                .map { $0.components(separatedBy: "</w:t>")[0] }.joined()
        }
        let manuscript = try WordManuscript.read(writer.finished())
        let back = try manuscript.makeProject(manuscript.structure(), ids: &ids).project
        return (shown, try #require(back.inOrder.first).blocks)
    }

    @Test("a quote goes out with its marks and comes back without them, however often")
    func quotationMarks() throws {
        var ids = IdentityMaker.repeatable(9)
        func quote(_ inlines: Inline...) -> TextBlock { TextBlock(header: BlockHeader(id: ids.make(), kind: .quote), inlines: inlines) }
        let note = Inline.footnote(Footnote(id: ids.make(), content: [TextBlock(id: ids.make(), kind: .quote, text: "A flat boat.")]))
        let blocks = [
            quote(.text("Nobody owns ", .none), .text("the tide.", Marks(styles: [.emphasis])), note, .text(" ", .none)),
            quote(),
            quote(.text("Ask ", .none), .text("the ferry", Marks(link: "https://example.com/ferry"))),
            TextBlock(id: ids.make(), text: "She put the book down."),
            quote(.text("„Typed by hand.”", .none)),
        ]
        for (language, expected) in [
            ("en", ["“Nobody owns the tide. ", "", "“Ask the ferry”", "„Typed by hand.”"]),
            ("fr", ["«\u{A0}Nobody owns the tide. ", "", "«\u{A0}Ask the ferry\u{A0}»", "„Typed by hand.”"]),
        ] as [(LanguageTag, [String])] {
            var now = blocks
            for _ in 0..<3 {
                let (shown, back) = try trip(now, language)
                #expect(shown == expected)
                #expect(back.map(\.plainText) == blocks.map(\.plainText) && back.map(\.kind) == blocks.map(\.kind))
                now = back
            }
        }
        let (shown, back) = try trip([quote(.text("הגאות שלנו.", .none), note)], "he")
        #expect(shown.count == 1 && back[0].plainText == "הגאות שלנו.\u{FFFC}")
    }

    @Test("a script goes out in its capitals and brackets and comes back as it was typed")
    func scripts() throws {
        for form in [FormID.screenplay, .stagePlay, .novel] {
            var ids = IdentityMaker.repeatable(11), project = Project(id: ids.make(), language: "en", form: form)
            let id = try project.addSection(role: ProjectForm.named(form).bodyRoles[0], ids: &ids)
            func scene(_ aside: ExactString) -> ProjectScene {
                let lines: [(BlockKind, ExactString)] = [(.sceneHeading, "int. harbour - night"), (.cue, "Ansgar"), (.parenthetical, aside), (.dialogue, "Stand.")]
                return ProjectScene(id: ids.make(), blocks: lines.map { TextBlock(id: ids.make(), kind: $0.0, text: $0.1) })
            }
            try project.setSection(ProjectSection(header: project.sections[id]!.header, scenes: [scene("quietly"), scene("(typed (twice))")]))
            let data = try WordExport.make(from: project, options: .init(page: .a4)) { _ in Data() }.data, file = try ZipReader(data, limits: .standard)
            let words = String(decoding: try #require(try file.read("word/document.xml", limit: 1 << 20)), as: UTF8.self)
            let styles = String(decoding: try #require(try file.read("word/styles.xml", limit: 1 << 20)), as: UTF8.self)
            let shown = words.components(separatedBy: "<w:t xml:space=\"preserve\">").dropFirst().map { $0.components(separatedBy: "</w:t>")[0] }.joined(separator: "|")
            // The name is as it was typed, so a search in Word finds it. Its style shows it in capitals.
            // In a novel the next scene is one because the author said so, and not because of its heading.
            #expect(shown == "int. harbour - night|Ansgar|(|quietly|)|Stand.|\(form == .novel ? "* * *|" : "")int. harbour - night|Ansgar|(typed (twice))|Stand.")
            let capitals = styles.components(separatedBy: "<w:style ").filter { $0.contains("<w:caps/>") }.map { $0.components(separatedBy: "w:styleId=\"")[1].prefix { $0 != "\"" } }
            #expect(capitals == (form == .stagePlay ? ["Cue"] : ["Cue", "SceneHeading"]))
            let manuscript = try WordManuscript.read(data), back = try manuscript.makeProject(manuscript.structure(), form: form, ids: &ids).project
            let section = try #require(back.inOrder.first)
            #expect(section.scenes.map { $0.blocks.map(\.plainText) } == project.sections[id]!.scenes.map { $0.blocks.map(\.plainText) })
            #expect(section.scenes.map { $0.blocks.map(\.kind) } == project.sections[id]!.scenes.map { $0.blocks.map(\.kind) })
        }
    }

    @Test("words typed in Word beside a quote's marks stay, and so do marks once it is no quote")
    func editedQuotes() throws {
        var ids = IdentityMaker.repeatable(10)
        let quote = TextBlock(id: ids.make(), kind: .quote, text: "Nobody owns the tide.")
        let typed = try trip([quote], "en") { $0.replacingOccurrences(of: ">“<", with: ">“Truly. <").replacingOccurrences(of: ">”<", with: ">” So they say.<") }
        #expect(typed.back.map(\.plainText) == ["Truly. Nobody owns the tide. So they say."])
        let plain = try trip([quote], "en") { $0.replacingOccurrences(of: "<w:pStyle w:val=\"Quote\"/>", with: "") }
        #expect(plain.back.map(\.plainText) == ["“Nobody owns the tide.”"])
    }

    @Test("what a Word file cannot hold is said, one by one")
    func exportLosses() throws {
        var ids = IdentityMaker.repeatable(2)
        var project = Project(id: ids.make(), title: "Edges")
        let chapter = try project.addSection(role: .chapter, title: "One", ids: &ids)
        let missing = AssetName(String(repeating: "a", count: 64) + ".png")!
        let inner = Footnote(id: ids.make(), content: [TextBlock(id: ids.make(), text: "The inner note.")])
        let outer = Footnote(id: ids.make(), content: [
            TextBlock(header: BlockHeader(id: ids.make()), inlines: [.text("The outer note.", .none), .footnote(inner)]),
        ])
        let caption = TextBlock(id: ids.make(), kind: .verse, text: "Under the picture.")
        var newer = JSONObject()
        newer["element"] = "hologram"
        let block = TextBlock(header: BlockHeader(id: ids.make()), inlines: [
            .text("Bell\u{07} rings.", .none), .text("both", Marks(styles: [.superscript, .subscript])),
            .text("odd", Marks(styles: ["wavy"])), .footnote(outer),
            .picture(Picture(id: ids.make(), asset: missing, caption: [caption])), .unknown(newer),
        ])
        let strange = TextBlock(id: ids.make(), kind: "Strange, kind", text: "Still here.")
        let planned = ProjectScene(id: ids.make(), blocks: [])
        try project.setSection(ProjectSection(
            header: project.sections[chapter]!.header, scenes: [ProjectScene(id: ids.make(), blocks: [block, strange]), planned]
        ))
        _ = try project.addSection(role: .chapter, ids: &ids)
        struct Missing: Error {}
        let file = try WordExport.make(from: project, options: .init(page: .a4)) { _ in throw Missing() }
        for subject: WordReport.Subject in [
            .controlCharacters, .clashingStyles, .unknownStyles, .nestedNotes, .missingPictures, .unknownElements, .textKinds,
            .emptySections, .unwrittenScenes,
        ] { #expect(file.report.count(subject) > 0, "\(subject) was not reported") }
        #expect(file.report.count(.removedPictures) == 0)
        // One the author took out is no loss, and its caption still comes along.
        let without = try WordExport.make(from: project, options: .init(page: .a4)) { _ in throw PackageError.pictureWasRemoved }
        #expect(without.report.count(.removedPictures) == 1 && without.report.count(.missingPictures) == 0)
        #expect(without.report.count(.captions) == file.report.count(.captions))
        // All words are there all the same.
        let manuscript = try WordManuscript.read(file.data)
        let back = try manuscript.makeProject(manuscript.structure(), ids: &ids).project.allWords
        for words in ["Bell rings.", "The inner note.", "The outer note.", "Under the picture.", "Still here."] {
            #expect(back.contains(words), "“\(words)” is gone")
        }
    }
}

/// A project reduced to what a Word file promises to keep. This is the list of documented differences, as code:
/// whatever is not compared here is not kept, and docs/WORD.md says so in words.
struct Kept: Equatable {
    struct Section: Equatable {
        var zone: String
        var depth: Int
        var role: String
        var title: String
        var note: String
        var opening: [Block]
        var scenes: [Scene]
    }
    struct Scene: Equatable {
        var title: String
        var note: String
        var blocks: [Block]
    }
    struct Block: Equatable {
        var kind: String
        var level: Int?
        /// Only where there are no words that could show it.
        var emptyLanguage: String?
        var pieces: [Piece]
    }
    enum Piece: Equatable {
        case text([UInt8], styles: [String], language: String, link: String?)
        case note([Block])
        case picture(String, placement: String, words: String, caption: [Block])
    }

    var sections: [Section] = []

    /// With options, what an export with them should keep. Without, everything there is.
    init(_ project: Project, _ options: WordExport.Options?) {
        func add(_ node: OutlineNode, _ zone: OutlineZone, _ depth: Int) {
            var isThere = false
            if let section = project.sections[node.section] {
                let language = section.header.language ?? project.language
                func blocks(_ list: [TextBlock]) -> [Block] { list.map { Kept.block($0, language) } }
                let withNotes = options?.includesPrivateNotes ?? true
                let withTitles = options?.includesSceneTitles ?? true
                // Scenes without text are plans, and a lone empty paragraph is only a place to begin.
                let scenes = section.scenes.filter { !$0.isUnwritten || (withNotes && !$0.headNote.isEmpty) }.map { scene in
                    Scene(
                        title: withTitles ? scene.title.string : "", note: withNotes ? scene.headNote.string : "",
                        blocks: scene.isUnwritten ? [] : blocks(scene.blocks)
                    )
                }
                let opening = section.opening.count == 1 && section.opening[0].length == 0 ? [] : blocks(section.opening)
                let note = withNotes ? section.headNote.string : ""
                isThere = !section.title.isEmpty || !note.isEmpty || !opening.isEmpty || !scenes.isEmpty
                if isThere {
                    sections.append(Section(
                        zone: zone.rawValue, depth: depth, role: section.header.role.name.string, title: section.title.string,
                        note: note, opening: opening, scenes: scenes
                    ))
                }
            }
            for child in node.children { add(child, zone, isThere ? depth + 1 : depth) }
        }
        for zone in [OutlineZone.front, .body, .back] { for node in project.outline[zone] { add(node, zone, 0) } }
    }

    /// Word names languages with a country, so "en" and "en-US" come back as the shorter one.
    static func language(_ tag: LanguageTag) -> String {
        LanguageName.inProject(LanguageName.inWord(tag))?.name.string ?? ""
    }

    static func block(_ block: TextBlock, _ outer: LanguageTag, isCaption: Bool = false) -> Block {
        let own = block.header.language ?? outer
        var pieces: [Piece] = []
        for inline in block.inlines {
            switch inline {
            case .text(let text, let marks):
                let styles = marks.styles.map(\.name.string).sorted()
                let language = Kept.language(marks.language ?? own)
                if case .text(let before, styles, language, let link)? = pieces.last, link == marks.link?.string {
                    pieces[pieces.count - 1] = .text(before + Array(text.string.utf8), styles: styles, language: language, link: link)
                } else {
                    pieces.append(.text(Array(text.string.utf8), styles: styles, language: language, link: marks.link?.string))
                }
            case .footnote(let note): pieces.append(.note(note.content.map { Kept.block($0, own) }))
            case .picture(let picture):
                pieces.append(.picture(
                    picture.asset.description, placement: picture.placement.name.string,
                    words: picture.alternativeText.string, caption: picture.caption.map { Kept.block($0, own, isCaption: true) }
                ))
            case .unknown: break
            }
        }
        let hasWords = block.inlines.contains { if case .text = $0 { true } else { false } }
        return Block(
            kind: isCaption ? "paragraph" : block.kind.name.string,
            level: block.kind == .heading && !isCaption ? max(1, block.header.level ?? 1) : nil,
            emptyLanguage: hasWords || !block.inlines.isEmpty ? nil : language(own), pieces: pieces
        )
    }

    func firstDifference(from other: Kept) -> String {
        for index in 0..<max(sections.count, other.sections.count) {
            let left = index < sections.count ? sections[index] : nil, right = index < other.sections.count ? other.sections[index] : nil
            if left == right { continue }
            guard let left, let right else { return "Section \(index): \(left.map { "\($0)" } ?? "none")\nbecame \(right.map { "\($0)" } ?? "none")" }
            if left.scenes.count == right.scenes.count {
                let blocks = zip(left.opening + left.scenes.flatMap(\.blocks), right.opening + right.scenes.flatMap(\.blocks))
                if let (a, b) = blocks.first(where: { $0 != $1 }) { return "Section \(index), a paragraph:\n\(a.readable)\nbecame\n\(b.readable)" }
            }
            func shape(_ section: Section) -> String {
                "\(section.zone) \(section.depth) \(section.role) “\(section.title)” note “\(section.note)” opening \(section.opening.count) scenes \(section.scenes.map { "“\($0.title)” “\($0.note)” \($0.blocks.count)" })"
            }
            return "Section \(index): \(shape(left))\nbecame \(shape(right))"
        }
        return "no difference"
    }
}

extension Kept.Block {
    var readable: String {
        "\(kind) \(level.map(String.init) ?? "") \(emptyLanguage ?? "") " + pieces.map { piece in
            switch piece {
            case .text(let bytes, let styles, let language, let link):
                "[\(String(decoding: bytes, as: UTF8.self).debugDescription) \(styles) \(language) \(link ?? "")]"
            case .note(let blocks): "note(\(blocks.map(\.readable)))"
            case .picture(let name, let placement, let words, let caption): "picture(\(name.prefix(6)) \(placement) \(words) \(caption.map(\.readable)))"
            }
        }.joined(separator: " ")
    }
}
