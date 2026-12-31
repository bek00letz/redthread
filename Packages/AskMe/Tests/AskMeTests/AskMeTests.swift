import AppKit
import InventedText
import ProjectEditor
import ProjectFile
import ProjectModel
import ProjectSession
import Testing
@testable import AskMe
@testable import PinboardPage

/// The same dice in every run.
struct Dice: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Somebody the reading would have found, without waiting for a reading.
@MainActor
final class Wondering: QuestionSource {
    var all: [OwnQuestion] = []
    var refused: [String] = []
    func questions() -> [OwnQuestion] { all.filter { !refused.contains($0.id) } }
    func neverAgain(_ question: OwnQuestion) throws { refused.append(question.id) }
}

/// An open book with holes and the page that asks, without a window. Everything in it is invented.
@MainActor
final class Evening: PinboardGuide {
    let session: ProjectSession, desk: PinboardDesk, page: AskMeController
    let wondering = Wondering(), tobin = ItemID(UUID())
    private let folder: URL

    init(holes: [(chapter: Int, line: String)] = [], tobin asks: Bool = false, size: CGSize = CGSize(width: 860, height: 620), appearance: NSAppearance.Name = .aqua) throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "ask-me-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var fresh = IdentityMaker()
        session = ProjectSession(try OpenedProject.new(folders: WorkFolders(root: folder, fileExtension: "project"), language: "en", ids: &fresh))
        try session.change("Sample") { project, ids in
            project = try InventedText.cast()
            for hole in holes {
                let id = project.outline.all[hole.chapter], section = project.sections[id]!
                let first = ProjectScene(header: section.scenes[0].header, blocks: section.scenes[0].blocks + [TextBlock(id: ids.make(), text: ExactString(hole.line))])
                try project.setSection(ProjectSection(header: section.header, scenes: [first] + section.scenes.dropFirst()))
            }
            return nil
        }
        desk = PinboardDesk(session, clipboard: "test.fragment")
        page = AskMeController(desk, [HoleQuestions(session), wondering], dice: Dice(7))
        desk.guide = self
        if asks {
            let id = session.project.outline.all[0], block = session.project.sections[id]!.scenes[0].blocks[3], text = block.plainText as NSString
            let range = Range(text.range(of: "Tobin"))!
            wondering.all = [OwnQuestion(
                id: "more \(tobin)", "Tell me more about Tobin", raisedBy: session.project.passage(in: block.id, range)!, in: id, about: .item(tobin), who: "Tobin"
            )]
        }
        page.view.appearance = NSAppearance(named: appearance)
        page.view.frame = CGRect(origin: .zero, size: size)
        page.view.layoutSubtreeIfNeeded()
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    var pins: [Pin] { session.project.board?.pins ?? [] }
    var undos: [String] { session.history.past.dropFirst().map(\.name) }
    func jot(_ words: String) throws {
        let paper = try #require(page.note.page)
        paper.insertText(words, replacementRange: paper.selectedRange())
    }

    var choices: [SubjectChoice] {
        let kind = SubjectLook(found: "Tobin", .item(tobin), .person, in: session.project)
        return [SubjectChoice(.item(tobin), kind)]
    }
    func confirm(_ subject: Subject) throws {
        guard subject == .item(tobin), session.project.item(tobin) == nil else { return }
        try session.change("Add person") { project, _ in
            try project.addItem("Tobin", id: self.tobin, foundAs: .person)
            return nil
        }
    }
    func open(_ subject: Subject) {}
}

@Suite("Ask me something") @MainActor
struct AskMeTests {
    static let holes = [
        (0, "The yard smelled of [what does the yard smell like?] and of rain."), (0, "[Who taught her to swim]"), (1, "They came to [name of the village] at noon."),
    ]

    private func some(_ names: String...) throws -> [OwnQuestion] {
        let project = try InventedText.cast(), id = project.outline.all[0], block = project.sections[id]!.scenes[0].blocks[0].id
        return names.map { OwnQuestion(id: $0, $0, raisedBy: project.passage(in: block, 0..<4)!, in: id, about: .section(id)) }
    }

    @Test("Never the same twice in a row, all of them before one comes again, and not always the first")
    func choosing() throws {
        var dice = Dice(1), asked: [String] = [], firsts: Set<String> = []
        let sources = [try some("a", "b", "c", "d"), try some("x")]
        for _ in 0..<30 {
            let next = try #require(NextQuestion.choose(among: sources, asked: asked, current: asked.last, &dice)).id
            #expect(!asked.suffix(4).contains(next))
            asked = asked.filter { $0 != next } + [next]
        }
        for seed in 0..<40 {
            var dice = Dice(UInt64(seed))
            firsts.insert(try #require(NextQuestion.choose(among: sources, asked: [], &dice)).id)
        }
        #expect(firsts == ["a", "b", "c", "d", "x"])
        // The only one there is can come back another evening, and is never "another" one.
        #expect(NextQuestion.choose(among: [try some("a")], asked: ["a"], &dice)?.id == "a")
        #expect(NextQuestion.choose(among: [try some("a")], asked: ["a"], current: "a", &dice) == nil)
        #expect(NextQuestion.choose(among: [[], []], asked: [], &dice) == nil)
    }

    @Test("A hole asks in the author's own words, with its exact place, and belongs to its scene")
    func holes() throws {
        let evening = try Evening(holes: Self.holes), source = HoleQuestions(evening.session), all = source.questions()
        #expect(all.map(\.words) == ["What does the yard smell like?", "Who taught her to swim", "Name of the village"], "With a capital, and otherwise as it was written")
        #expect(all[0].raisedBy.quote == "[what does the yard smell like?]" && all.allSatisfy { $0.who == nil && evening.session.project.stillReads($0.raisedBy) })
        let chapters = evening.session.project.outline.all.map { evening.session.project.sections[$0]! }
        #expect(all.map(\.about) == [.scene(chapters[0].scenes[0].id), .scene(chapters[0].scenes[0].id), .scene(chapters[1].scenes[0].id)])
    }

    @Test("A question begins with a capital and is never rephrased", arguments: [
        ("the ferryman’s name", "The ferryman’s name"), ("they argue, she leaves without the letter", "They argue, she leaves without the letter"),
        ("“who” says that?", "“Who” says that?"), ("élan?", "Élan?"), ("3 boats or 4", "3 boats or 4"), ("…", "…"),
    ])
    func capital(_ words: String, _ shown: String) { #expect(HoleQuestions.withCapital(words) == shown) }

    @Test("In the sentence the hole is an empty gap, and one that is nothing else gives way to the sentence before it", arguments: [
        (["It smelled of [what?], and of the rain that was coming."], 0, "It smelled of a hole, and of the rain that was coming."),
        // Another sentence, and another hole in the same one.
        (["Rain. She met [who? where?] in [the town]. He left."], 0, "She met a hole in a hole."), (["She met [who] in [the town]."], 1, "She met a hole in a hole."),
        (["The boat was late. [They argue, she leaves without the letter]"], 0, "The boat was late."),
        (["He slept. The boat was late.", "[They argue]"], 0, "The boat was late."), (["The [colour] boat was late.", "“[They argue]”"], 1, "The a hole boat was late."),
        (["[They argue]", "[She leaves]"], 1, nil), (["[They argue]"], 0, nil),
    ] as [([String], Int, String?)])
    func sentence(_ lines: [String], _ number: Int, _ spoken: String?) throws {
        var project = Project(id: ProjectID(UUID()), title: "Boats"), ids = IdentityMaker()
        let id = try project.addSection(role: .chapter, title: "One", ids: &ids), header = project.sections[id]!.header
        func scene(_ lines: [String]) -> ProjectScene { ProjectScene(id: ids.make(), blocks: lines.map { TextBlock(id: ids.make(), text: ExactString($0)) }) }
        try project.setSection(ProjectSection(header: header, scenes: [scene(["Another scene."]), scene(lines)]))
        let hole = project.holes[number], words = project.sections[id]!.passage(in: hole.block, hole.range)!
        let sentence = QuotedSentence(for: OwnQuestion(id: "a", hole.words, raisedBy: words, in: id, about: .section(id)), in: project)
        #expect(sentence?.spoken == spoken)
        #expect(sentence?.pieces.contains { if case .raised = $0 { true } else { false } } != true)
    }

    @Test("What is jotted down is a yellow note that belongs to the scene, in one undo, and the hole stays open")
    func jotting() throws {
        let evening = try Evening(holes: [Self.holes[0]])
        evening.page.appear()
        #expect(evening.page.question?.words == "What does the yard smell like?" && evening.pins.isEmpty && evening.page.column.another.isHidden && evening.page.column.never.isHidden)
        let before = evening.session.project.sections
        for letter in "Tar, and wet dog" { try evening.jot(String(letter)) }
        let note = try #require(evening.pins.first)
        #expect(evening.pins.count == 1 && note.shows == .note("Tar, and wet dog"))
        let scene = try #require(evening.page.question).about
        #expect(evening.session.project.belongings.owners(of: note) == [scene])
        #expect(evening.session.project.sections == before && evening.session.project.holes.count == 1 && evening.undos == ["Note"])
        // Half written, and kept.
        evening.page.closed()
        #expect(evening.pins == [note])
        // Undo takes it away while it is written, and the next letter makes a new one.
        evening.page.appear()
        try evening.jot("Oil")
        #expect(evening.pins.count == 2)
        evening.session.undo()
        #expect(evening.pins == [note] && evening.page.note.words.isEmpty)
        try evening.jot("Rope")
        #expect(evening.pins.map(\.shows) == [note.shows, .note("Rope")])
    }

    @Test("The keyboard belongs in the note, and with nothing to ask on the page, never anywhere behind it")
    func keyboard() throws {
        let evening = try Evening(holes: [Self.holes[0]])
        evening.page.appear()
        #expect(evening.page.placeForKeyboard is any PlaceToType)
        #expect(evening.page.placeForKeyboard?.isDescendant(of: evening.page.note) == true)
        let nothing = try Evening()
        nothing.page.appear()
        #expect(nothing.page.question == nil && nothing.page.placeForKeyboard === nothing.page.column)
        #expect(nothing.page.column.acceptsFirstResponder)
        var left = 0
        nothing.page.onLeave = { left += 1 }
        let escape = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1B}",
            charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53
        )
        nothing.page.column.keyDown(with: try #require(escape))
        #expect(left == 1)
    }

    @Test("Closed without a letter, or with nothing left of it, there is nothing behind")
    func empty() throws {
        let evening = try Evening(holes: [Self.holes[0]])
        evening.page.appear()
        evening.page.disappear()
        #expect(evening.pins.isEmpty && evening.undos.isEmpty)
        evening.page.appear()
        try evening.jot(" ")
        evening.page.disappear()
        #expect(evening.pins.isEmpty)
    }

    @Test("Another question keeps what was written about the one before, and can't be the same")
    func another() throws {
        let evening = try Evening(holes: Self.holes)
        evening.page.appear()
        let first = try #require(evening.page.question)
        try evening.jot("Something")
        evening.page.askAnother()
        #expect(evening.page.question != nil && evening.page.question?.id != first.id && evening.pins.count == 1 && evening.page.note.words.isEmpty)
        #expect(evening.session.memory.asked.count == 2 && evening.session.project.holes.count == 3)
    }

    @Test("Somebody comes into the book with the first letter about them, and is never asked about again if the author says so")
    func somebody() throws {
        let evening = try Evening(tobin: true)
        evening.page.appear()
        #expect(evening.page.question?.words == "Tell me more about Tobin" && !evening.page.column.never.isHidden && evening.page.column.never.words == "Don’t ask about Tobin")
        for letter in "He can’t swim" { try evening.jot(String(letter)) }
        #expect(evening.session.project.item(evening.tobin) != nil && evening.undos == ["Note"])
        evening.page.neverAgain()
        #expect(evening.wondering.refused.count == 1 && evening.pins.count == 1 && evening.page.question == nil && !evening.page.column.nothing.isHidden)
    }

    @Test("Who goes to look something up finds the same question and their note when they come back")
    func lookingUp() throws {
        let evening = try Evening(holes: Self.holes)
        var gone: [Passage] = []
        evening.page.onGo = { [weak page = evening.page] passage, _ in
            gone.append(passage)
            page?.closed()
        }
        evening.page.appear()
        let first = try #require(evening.page.question)
        try evening.jot("Half a th")
        evening.page.column.place.performClick(nil)
        evening.page.appear()
        #expect(gone == [first.raisedBy] && evening.page.question?.id == first.id && evening.page.note.words == "Half a th")
        try evening.jot("ought")
        #expect(evening.pins.map(\.shows) == [.note("Half a thought")])
        evening.page.closed()
        evening.page.appear()
        #expect(evening.page.question?.id != first.id, "Closed, it is over")
    }

    @Test("Something else has the window for a while, such as older versions, and the question doesn't change meanwhile")
    func outOfSight() throws {
        let evening = try Evening(holes: Self.holes)
        evening.page.appear()
        let first = try #require(evening.page.question)
        try evening.jot("Half a th")
        evening.page.disappear()
        evening.page.appear()
        #expect(evening.page.question?.id == first.id && evening.page.note.words == "Half a th" && evening.session.memory.asked.count == 1)
        // Without a letter as well.
        evening.page.askAnother()
        let second = evening.page.question?.id
        evening.page.disappear()
        evening.page.appear()
        #expect(evening.page.question?.id == second && evening.pins.count == 1)
    }

    @Test("A new book has nothing to ask, says so, and makes nothing up")
    func nothing() throws {
        let evening = try Evening()
        evening.page.appear()
        #expect(evening.page.question == nil && !evening.page.column.nothing.isHidden && evening.page.note.isHidden && evening.session.memory.asked.isEmpty)
        // The reading comes to an end while the author is there.
        evening.wondering.all = try some("a")
        evening.page.readingChanged()
        #expect(evening.page.question?.id == "a")
        evening.wondering.all = try some("b")
        evening.page.readingChanged()
        #expect(evening.page.question?.id == "a", "It never changes under their eyes")
    }

    @Test("Nothing lies on anything else or outside, in any window and with any letters", arguments: [CGSize(width: 380, height: 420), CGSize(width: 860, height: 620), CGSize(width: 1800, height: 1100)])
    func layout(_ size: CGSize) throws {
        for (evening, scale) in [(try Evening(holes: Self.holes, tobin: true, size: size), 1.0), (try Evening(tobin: true, size: size), 1.5), (try Evening(holes: [(0, "A [\(String(repeating: "long and longer ", count: 30))].")], size: size), 1)] {
            evening.page.textSize *= scale
            evening.page.appear()
            evening.page.view.layoutSubtreeIfNeeded()
            let column = evening.page.column, parts = column.subviews.filter { !$0.isHidden }
            for (index, part) in parts.enumerated() {
                #expect(column.bounds.contains(part.frame), "\(type(of: part)) \(part.frame)")
                for other in parts[..<index] { #expect(!part.frame.intersects(other.frame), "\(type(of: part)) and \(type(of: other))") }
            }
            #expect(evening.page.note.frame.height >= 80)
        }
    }
}

/// Pictures for looking at, only when a folder for them is named. No window is needed.
@Suite("Pictures of Ask me something", .enabled(if: ProcessInfo.processInfo.environment["BOARD_PICTURES"] != nil)) @MainActor
struct Pictures {
    private func write(_ evening: Evening, _ name: String) throws {
        let view = evening.page.view
        view.layoutSubtreeIfNeeded()
        let map = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds)), ground = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            view.cacheDisplay(in: view.bounds, to: map)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: ground)
            NSColor.textBackgroundColor.setFill()
            view.bounds.fill()
            map.draw(in: view.bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        }
        let folder = try #require(ProcessInfo.processInfo.environment["BOARD_PICTURES"])
        try ground.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "ask-me-\(name).png"))
    }

    @Test(arguments: [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)])
    func pictures(_ name: String, _ appearance: NSAppearance.Name) throws {
        let hole = (0, "The yard lay open to the east. It smelled of [What does the yard smell like?], and of the rain that was coming.")
        // Two holes, so that there is another question.
        let one = try Evening(holes: [hole], appearance: appearance)
        one.wondering.all = [OwnQuestion(id: "z", "z", raisedBy: HoleQuestions(one.session).questions()[0].raisedBy, in: one.session.project.outline.all[0], about: .section(one.session.project.outline.all[0]))]
        one.session.memory.wasAsked("z")
        one.page.appear()
        try write(one, "hole-\(name)")
        try one.jot("Tar first, because of the boats. Then the bakery, but only in the morning. By noon it is wet rope and somebody’s fish")
        try write(one, "jotting-\(name)")
        let person = try Evening(holes: [hole], tobin: true, appearance: appearance)
        person.session.memory.wasAsked(HoleQuestions(person.session).questions()[0].id)
        person.page.appear()
        try write(person, "person-\(name)")
        let alone = try Evening(holes: [(0, "The boat was late, and nobody said why."), (0, "[they argue, she leaves without the letter]")], tobin: true, appearance: appearance)
        alone.session.memory.wasAsked("more \(alone.tobin)")
        alone.page.appear()
        try write(alone, "alone-\(name)")
        let new = try Evening(appearance: appearance)
        new.page.appear()
        try write(new, "nothing-\(name)")
        let narrow = try Evening(holes: [hole], tobin: true, size: CGSize(width: 380, height: 520), appearance: appearance)
        narrow.session.memory.wasAsked(HoleQuestions(narrow.session).questions()[0].id)
        narrow.page.appear()
        try write(narrow, "narrow-\(name)")
    }
}
