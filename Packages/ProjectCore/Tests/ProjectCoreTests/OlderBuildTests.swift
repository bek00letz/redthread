import Foundation
@testable import ProjectFile
@testable import ProjectModel
import Testing

private let olderBuild = ProcessInfo.processInfo.environment["OLDER_BUILD"].map { URL(filePath: $0) }

/// Since 1.3 a build knows the board, and treats it as this one does. One from before leaves it alone.
private let knowsTheBoard = olderBuild != nil && (try? ask(["knows"])) != ["1.2"]

private struct Failure: Error, CustomStringConvertible { let description: String }

/// What the older build says, line by line.
private func ask(_ arguments: [String]) throws -> [String] {
    let process = Process(), output = Pipe(), errors = Pipe()
    process.executableURL = try #require(olderBuild)
    process.arguments = arguments
    process.standardOutput = output
    process.standardError = errors
    try process.run()
    let said = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    let error = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw Failure(description: "\(arguments.prefix(1)) failed: \(error)") }
    return said.split(separator: "\n").map(String.init)
}

/// Books written by this code, in the hands of a build that people have. That build is a program of its own, made from
/// its own code by `Tools/OlderBuild/run.py`, which runs these tests. Without it they are skipped.
@Suite("With the builds people have", .enabled(if: olderBuild != nil, "Run Tools/OlderBuild/run.py"))
struct OlderBuildTests {
    @discardableResult
    private func older(_ arguments: String...) throws -> [String] { try ask(arguments) }

    private func contents(_ url: URL) throws -> [String: Data] {
        try FileManager.default.subpathsOfDirectory(atPath: url.path).reduce(into: [:]) { found, path in
            found[path] = FileManager.default.contents(atPath: url.appending(path: path).path)
        }
    }

    private func format(_ file: URL) throws -> FormatVersion {
        try Manifest(json: JSON(data: Data(contentsOf: file.appending(path: "manifest.json")))).format
    }

    private static let options = PictureRoomTests.Book.options()

    /// A book with a PDF and a picture on its board, both also in a version.
    private struct Pinned {
        var book: PictureRoomTests.Book
        let pdf: AssetName, scan: AssetName
        var path: String { book.file.path }

        init() throws {
            book = try PictureRoomTests.Book()
            pdf = try book.package.addPicture(Data("%PDF-1.7 invented".utf8), fileExtension: "pdf")
            scan = try book.package.addPicture(smallPicture(40), fileExtension: "png")
            let one = book.package.project.addPin(.pdf(pdf, page: 2, name: "Tide tables"), at: PinPlace(x: 10.25, y: 20), belongingTo: [.section(book.chapter)], ids: &book.ids)
            let two = book.package.project.addPin(.picture(scan), at: PinPlace(x: 300, y: 20), size: PinSize(width: 200, height: 150), ids: &book.ids)
            book.package.project.addPin(.card(.section(book.chapter)), at: PinPlace(x: 600, y: 20), ids: &book.ids)
            try book.package.project.tiePins(one, two, label: "Same day?", ids: &book.ids)
            book.package.keepVersion(named: "With a board", at: PictureRoomTests.start, ids: &book.ids)
            try book.save()
        }

        var board: Data? { try? Data(contentsOf: book.file.appending(path: "board.json")) }
    }

    @Test("A book without pins is the same file for both, byte for byte, whoever saves it")
    func withoutPins() throws {
        let book = try PictureRoomTests.Book(), before = try contents(book.file)
        #expect(try format(book.file) == FormatVersion(major: 1, minor: 2) && !before.keys.contains("board.json"))
        try older("resave", book.file.path)
        #expect(try contents(book.file) == before)
        // The older one writes in it, and this one saves what that made without changing a byte.
        try older("write", book.file.path, "There", "0")
        let theirs = try contents(book.file)
        var opened = try ProjectPackage.open(book.file)
        #expect(theirs != before && opened.notices == [])
        try opened.save(options: Self.options)
        #expect(try contents(book.file) == theirs)
    }

    @Test("A book with a board opens without a word and can be written in for months. The board and its files stay byte for byte")
    func withPins() throws {
        var pinned = try Pinned()
        let board = try #require(pinned.board), kept = pinned.book.package.project.board
        #expect(try format(pinned.book.file).minor == 3)
        #expect(try older("look", pinned.path) == ["editable"])
        try older("write", pinned.path, "There", "90")
        #expect(pinned.board == board && pinned.book.has(pinned.pdf) && pinned.book.has(pinned.scan))
        try pinned.book.reopen()
        #expect(pinned.book.package.notices == [] && pinned.book.package.project.board == kept)
        #expect(pinned.book.package.project.sections[pinned.book.chapter]?.plainText.contains("There") == true)
        #expect(try pinned.book.package.picture(pinned.pdf) == Data("%PDF-1.7 invented".utf8))
        // A copy takes all of it along.
        let copy = pinned.book.folder.file("Copy")
        try older("copy", pinned.path, copy.path)
        let there = try ProjectPackage.open(copy)
        #expect(there.project.board == kept && there.notices == [] && there.access == .editable)
    }

    @Test("Storylines: several labels on a scene, which labels are one and where they come out are all still there")
    func withStorylines() throws {
        var book = try PictureRoomTests.Book()
        try book.package.project.type("The lamp went out. Nobody came.", replacing: 0..<0, in: book.chapter, ids: &book.ids)
        let scene = try book.package.project.splitScene(at: 19, in: book.chapter, ids: &book.ids)
        let boat = book.package.project.addLabel(name: "The boat", color: .palette("sky"), ids: &book.ids)
        let letter = book.package.project.addLabel(name: "The letter", color: .palette("rose"), ids: &book.ids)
        try book.package.project.setLabel(book.package.project.labels[0].id, of: .scene(scene))
        try book.package.project.setStoryline(boat, true, of: .scene(scene))
        try book.package.project.setEnd(of: letter, .scene(scene))
        book.package.keepVersion(named: "With storylines", at: PictureRoomTests.start, ids: &book.ids)
        try book.save()
        let before = book.package.project, path = book.file.path, bytes = try contents(book.file)
        #expect(try format(book.file).minor == 2 && older("look", path) == ["editable"])
        try older("resave", path)
        #expect(try contents(book.file) == bytes, "Saved by it with nothing changed, not a byte is different")
        try older("write", path, "There", "36")
        try older("version", path, "Made there")
        try older("write", path, "Later", "0")
        try older("back", path, "Made there")
        let copy = book.folder.file("Copy")
        try older("copy", path, copy.path)
        for file in [book.file, copy] {
            let opened = try ProjectPackage.open(file)
            #expect(opened.notices == [] && opened.project.labels == before.labels)
            #expect(opened.project.sections[book.chapter]?.scenes.map(\.header) == before.sections[book.chapter]?.scenes.map(\.header))
            #expect(opened.project.end(of: letter) == .scene(scene) && opened.project.storylines.map(\.id) == [boat, letter])
        }
    }

    /// A book says 1.3 only for what it uses of that. Whatever it uses, the older build opens it and loses nothing.
    @Test("With pins, with chosen pages, with both or with neither", arguments: [false, true], [false, true])
    func whatIsNew(_ hasPins: Bool, _ hasPages: Bool) throws {
        var book = hasPins ? try Pinned().book : try PictureRoomTests.Book()
        if hasPages {
            // With something in it that not even this build knows.
            let plan = try JSON(data: Data(#"{"design": "book", "size": "a5", "ribbon": [1, 2]}"#.utf8))
            book.package.project.pages = PagePlan(json: plan)
            book.package.keepVersion(named: "With pages", at: PictureRoomTests.start, ids: &book.ids)
            try book.save()
        }
        let before = book.package.project, path = book.file.path, bytes = try contents(book.file)
        #expect(try format(book.file) == FormatVersion(major: 1, minor: hasPins || hasPages ? 3 : 2))
        #expect(bytes.keys.contains("board.json") == hasPins)
        #expect(String(decoding: bytes["project.json"] ?? Data(), as: UTF8.self).contains("\"pages\"") == hasPages)
        #expect(try older("look", path) == ["editable"])
        try older("resave", path)
        #expect(try contents(book.file) == bytes, "Saved by it with nothing changed, not a byte is different")

        try older("write", path, "There", "36")
        try older("version", path, "Made there")
        try older("write", path, "Later", "0")
        try older("back", path, "Made there")
        let copy = book.folder.file("Copy")
        try older("copy", path, copy.path)
        for file in [book.file, copy] {
            let opened = try ProjectPackage.open(file)
            #expect(opened.notices == [] && opened.access == .editable)
            #expect(opened.project.pages == before.pages && opened.project.board == before.board)
            #expect(opened.project.sections[book.chapter]?.plainText.contains("There") == true)
            #expect(try format(file).minor == (hasPins || hasPages ? 3 : 2))
        }
        try book.reopen()
        let versions = book.package.versions().versions
        #expect(versions.contains { $0.name == "Made there" } && versions.contains { $0.name == "With pages" } == hasPages)
        for version in versions where ["Made there", "With pages"].contains(version.name.string) {
            #expect(book.package.project(in: version).project.pages == before.pages, "\(version.name)")
        }
        // And this build saves what that made without changing a byte.
        let theirs = try contents(book.file)
        try book.package.save(options: Self.options)
        #expect(try contents(book.file) == theirs)
    }

    /// It shows the names as they were typed and has its own order for Return. The words and what they are stay.
    @Test("A screenplay, a play and a novel with a page of script are the same file for both, and can be written in", arguments: [FormID.screenplay, .stagePlay, .novel])
    func scripts(_ form: FormID) throws {
        var book = try PictureRoomTests.Book()
        try book.package.project.setForm(form, ids: &book.ids)
        let section = try #require(book.package.project.sections[book.chapter])
        let lines: [(BlockKind, ExactString)] = [
            (.sceneHeading, "int. ferry - night"), (.action, "Fog."), (.cue, "Ansgar"), (.parenthetical, "quietly"), (.dialogue, "Stand."),
            (.stageDirection, "[He stands.]"), (.transition, "cut to:"),
        ]
        let scenes = (0..<2).map { _ in ProjectScene(id: book.ids.make(), blocks: lines.map { TextBlock(id: book.ids.make(), kind: $0.0, text: $0.1) }) }
        try book.package.project.setSection(ProjectSection(header: section.header, opening: section.opening, scenes: section.scenes + scenes))
        try book.save()
        let before = book.package.project, bytes = try contents(book.file), path = book.file.path
        #expect(try format(book.file) == FormatVersion(major: 1, minor: 2))
        #expect(try older("look", path) == ["editable"])
        try older("resave", path)
        #expect(try contents(book.file) == bytes, "Saved by it with nothing changed, not a byte is different")
        try older("write", path, "There", "36")
        try book.reopen()
        let after = book.package.project
        #expect(book.package.notices == [] && book.package.access == .editable && after.form == form)
        #expect(after.sections[book.chapter]?.plainText.contains("There") == true)
        #expect(after.sections[book.chapter]?.scenes.suffix(2) == before.sections[book.chapter]?.scenes.suffix(2))
    }

    @Test("What a book was before it became a screenplay is carried along, and it still goes back")
    func formerForm() throws {
        var book = try PictureRoomTests.Book()
        let section = try #require(book.package.project.sections[book.chapter])
        let lines: [(BlockKind, ExactString)] = [(.paragraph, "Fog."), (.sceneHeading, "int. ferry"), (.stageDirection, "He stands."), (.sceneHeading, "ext. quay"), (.action, "Gulls.")]
        let scene = ProjectScene(id: book.ids.make(), blocks: lines.map { TextBlock(id: book.ids.make(), kind: $0.0, text: $0.1) })
        try book.package.project.setSection(ProjectSection(header: section.header, opening: section.opening, scenes: section.scenes + [scene]))
        try book.package.project.setForm(.screenplay, ids: &book.ids)
        try book.save()
        let path = book.file.path, bytes = try contents(book.file)
        #expect(book.package.project.formerForm != nil)
        #expect(try format(book.file) == FormatVersion(major: 1, minor: 2))
        try older("resave", path)
        #expect(try contents(book.file) == bytes, "Saved by it with nothing changed, not a byte is different")
        try older("write", path, "There", "36")
        try book.reopen()
        try book.package.project.setForm(.novel, ids: &book.ids)
        let back = try #require(book.package.project.sections[book.chapter])
        #expect(back.plainText.contains("There") && back.scenes.last == scene && back.scenes.count == section.scenes.count + 1)
    }

    @Test("A book in which somebody got another name everywhere is as good there as any other")
    func renamed() throws {
        var pinned = try Pinned()
        try pinned.book.package.project.type("Mara mends boats. ", replacing: 0..<0, in: pinned.book.chapter, ids: &pinned.book.ids)
        (pinned.book.package.project.title, pinned.book.package.project.author) = ("The boats of Mara", "Mara")
        pinned.book.package.project.pages = PagePlan(kind: .book, size: .a5)
        pinned.book.package.project.addPin(.note("What does Mara fear?"), at: PinPlace(x: 0, y: 400), ids: &pinned.book.ids)
        try pinned.book.package.project.labelThread(#require(pinned.book.package.project.board?.threads.first).id, "Mara, same day?")
        try pinned.book.package.save(to: pinned.book.file, options: Self.options)
        pinned.book.package.keepVersion(named: "Before renaming", at: PictureRoomTests.start, ids: &pinned.book.ids)
        let before = pinned.book.package.project.board
        try pinned.book.package.project.rename(pinned.book.package.project.texts.compactMap { text in
            let range = (text.text.string as NSString).range(of: "Mara")
            return range.location == NSNotFound ? nil : .init(text.place, was: text.text, parts: [.init(range.location..<range.location + range.length, "Ondine")])
        })
        try pinned.book.package.save(to: pinned.book.file, options: Self.options)
        let kept = pinned.book.package.project, bytes = try contents(pinned.book.file)
        #expect(kept.title == "The boats of Ondine")
        #expect(kept.author == "Ondine")
        #expect(kept.board?.threads.first?.label == "Ondine, same day?")
        #expect(!kept.texts.contains { $0.text.string.contains("Mara") })

        #expect(try older("look", pinned.path) == ["editable"])
        try older("resave", pinned.path)
        #expect(try contents(pinned.book.file) == bytes)
        try older("write", pinned.path, "There", "12")
        try pinned.book.reopen()
        let now = pinned.book.package.project
        #expect(now.board == kept.board && now.pages == kept.pages && now.title == kept.title && now.author == kept.author && pinned.book.package.notices == [])
        #expect(now.sections[pinned.book.chapter]?.plainText.contains("Ondine mends boats.") == true)
        // Going back there brings the old name back in the text. The board goes back with it, or is of today where it isn't known.
        try older("back", pinned.path, "Before renaming")
        try pinned.book.reopen()
        #expect(pinned.book.package.project.sections[pinned.book.chapter]?.plainText.contains("Mara mends boats.") == true)
        #expect(pinned.book.package.project.board == (knowsTheBoard ? before : kept.board) && pinned.book.package.notices == [])
    }

    /// `related` and `not-related` came to 1.2 without a new number, and so may others.
    @Test("Answers it doesn't know stay as they are while it edits, and it reads them as nothing at all")
    func unknownAnswers() throws {
        let kinds: [(Decision.Kind, ExactString)] = [
            (.related, "married"), (.related, "parent"), (.notRelated, "siblings"), (.neverAsk, "related"),
            (.died, ""), (.standsAt, "people 120.5 64"), (.standsAt, "people -12 8 mother"),
            // Nothing writes these. They stand for whatever comes next.
            ("came-later", "same-thing"), (.neverAsk, "came-later"),
        ]
        func book(_ answers: [(Decision.Kind, ExactString)]) throws -> PictureRoomTests.Book {
            var book = try PictureRoomTests.Book()
            let world = try #require(book.package.project.worlds.first).id, before = book.package.project.decisions
            try book.package.project.type(
                "Tobias Hale opened the door. Mrs. Hale was already asleep, and Tobias did not wake her. Ada Hale had a brother. ",
                replacing: 0..<0, in: book.chapter, ids: &book.ids
            )
            #expect(before.isEmpty)
            for (kind, answer) in answers {
                for names in [["Tobias Hale", "Mrs. Hale"], ["Mrs. Hale", "Tobias Hale"], ["Tobias", "Tobias Hale"]] as [[ExactString]] {
                    book.package.project.addDecision(kind, answer: answer, names: names, in: world, ids: &book.ids)
                }
            }
            // A word the spelling check ignores belongs to no world.
            if !answers.isEmpty { book.package.project.setSpelledRight("asleep", ids: &book.ids) }
            try book.save()
            return book
        }
        func read(_ book: PictureRoomTests.Book) throws -> [String] { try older("read", book.file.path, book.folder.file("Work").path) }

        var answered = try book(kinds)
        let kept = answered.package.project.decisions, file = answered.file.appending(path: "decisions.json"), before = try Data(contentsOf: file)
        #expect(try kept.count == kinds.count * 3 + 1 && format(answered.file) == FormatVersion(major: 1, minor: 2))
        // The same people and the same questions as without them. An answer it does know makes a difference.
        let plain = try read(book([]))
        #expect(plain.contains { $0.hasPrefix("asks who") }, "\(plain)")
        #expect(try read(answered) == plain)
        #expect(try read(book([(.neverAsk, "same-thing"), (.differentThings, "")])) != plain)

        #expect(try older("look", answered.file.path) == ["editable"])
        try older("write", answered.file.path, "There", "90")
        try older("version", answered.file.path, "Made there")
        try older("write", answered.file.path, "Later", "0")
        #expect(try Data(contentsOf: file) == before)
        try older("back", answered.file.path, "Made there")
        try answered.reopen()
        #expect(answered.package.notices == [] && answered.package.project.decisions == kept)
        #expect(answered.package.project.sections[answered.chapter]?.plainText.contains("There") == true)
    }

    /// What two people are to each other, with who they are and the words that say it. That came later still.
    @Test("What the author said of two people keeps its people and its words while it writes before them")
    func ties() throws {
        var book = try PictureRoomTests.Book()
        let world = try #require(book.package.project.worlds.first).id
        try book.package.project.type("Tobias Hale stood godfather to Ada Voss. ", replacing: 0..<0, in: book.chapter, ids: &book.ids)
        let block = try #require(book.package.project.sections[book.chapter]?.blocks.first).id
        let words = try #require(book.package.project.passage(in: block, 12..<30)), one = Subject.item(book.ids.make()), two = Subject.item(book.ids.make())
        #expect(words.quote == "stood godfather to")
        let answers: [(Decision.Kind, ExactString)] = [
            (.related, "uncle"), (.related, "friends"), (.related, "godfather"), (.notRelated, "engaged"), (.notRelated, "works-for"), (.notRelated, "mother-in-law"),
        ]
        for (kind, answer) in answers {
            book.package.project.addDecision(kind, about: [one, two], passages: [words], answer: answer, names: ["Tobias Hale", "Ada Voss"], in: world, ids: &book.ids)
        }
        try book.save()
        let kept = book.package.project.decisions

        #expect(try older("look", book.file.path) == ["editable"])
        // It reads them as nothing, and asks and finds what it did.
        #expect(try older("read", book.file.path, book.folder.file("Work").path).last == "lost 0")
        try older("write", book.file.path, "There", "90")
        try older("version", book.file.path, "Made there")
        try older("write", book.file.path, "Later", "0")
        try older("back", book.file.path, "Made there")
        try book.reopen()
        let project = book.package.project, now = project.decisions
        #expect(book.package.notices == [] && now.map(\.id) == kept.map(\.id))
        for (old, new) in zip(kept, now) {
            #expect(new.kind == old.kind && new.answer == old.answer && new.names == old.names && new.subjects == old.subjects && new.world == old.world)
            // The same words, further on by what it wrote before them.
            #expect(new.passages.map(\.quote) == [words.quote] && new.passages.allSatisfy { project.stillReads($0) && $0.range.lowerBound > 12 })
        }
    }

    /// Who tells a chapter by "I" hangs on chapters and scenes and not on words. To it that is a kind it doesn't know.
    @Test("What the author said of who tells the book is there again when it has saved, kept a version and gone back to it")
    func tellers() throws {
        func book(_ isSaid: Bool) throws -> PictureRoomTests.Book {
            var book = try PictureRoomTests.Book()
            let world = try #require(book.package.project.worlds.first).id, ada = Subject.item(book.ids.make())
            try book.package.project.type("I rowed until the bells. Nobody saw Ada Hale but me. I, Ada Hale, tell it. ", replacing: 0..<0, in: book.chapter, ids: &book.ids)
            let end = try #require(book.package.project.sections[book.chapter]).plainText.utf16.count
            let scene = Subject.scene(try book.package.project.splitScene(at: end, in: book.chapter, ids: &book.ids))
            if isSaid {
                book.package.project.addDecision(.toldBy, about: [.section(book.chapter), ada], names: ["Ada Hale"], in: world, ids: &book.ids)
                book.package.project.addDecision(.toldApart, about: [scene, .section(book.chapter)], ids: &book.ids)
                book.package.project.addDecision(.toldBy, about: [scene, ada], ids: &book.ids)
            }
            try book.save()
            return book
        }
        func read(_ book: PictureRoomTests.Book) throws -> [String] { try older("read", book.file.path, book.folder.file("Work").path) }
        var said = try book(true)
        let kept = said.package.project.decisions, path = said.file.path, bytes = try contents(said.file)
        #expect(try kept.count == 3 && format(said.file) == FormatVersion(major: 1, minor: 2))
        #expect(try older("look", path) == ["editable"] && read(said) == read(book(false)), "It reads them as nothing at all")
        try older("resave", path)
        #expect(try contents(said.file) == bytes)
        try older("write", path, "There", "90")
        try older("version", path, "Made there")
        try older("write", path, "Later", "0")
        try older("back", path, "Made there")
        try said.reopen()
        #expect(said.package.notices == [] && said.package.project.decisions == kept)
        #expect(said.package.project.sections[said.chapter]?.plainText.contains("There") == true)
    }

    @Test("Every awkward board leaves the book open to it, and it leaves every awkward board as it was", arguments: try! ["odd", "broken"].flatMap { folder in
        try PinboardFileTests.names(folder).map { "\(folder)/\($0)" }
    })
    func awkward(_ name: String) throws {
        let book = try PictureRoomTests.Book(), url = book.file.appending(path: "board.json")
        try Data(contentsOf: PinboardFileTests.boards.appending(path: name)).write(to: url)
        // Saved by this code first, as it would be.
        var opened = try ProjectPackage.open(book.file)
        opened.project.title = "Saved"
        try opened.save(options: Self.options)
        let board = try Data(contentsOf: url), look = try older("look", book.file.path)
        // Whoever knows the board says what is wrong with it. The book is open all the same.
        #expect(knowsTheBoard ? look.first == "editable" : look == ["editable"])
        try older("write", book.file.path, "There", "36")
        #expect(try Data(contentsOf: url) == board)
        // A broken one that was set aside for a new pin.
        opened = try ProjectPackage.open(book.file)
        var ids = IdentityMaker.repeatable(3)
        opened.project.addPin(.note("New"), at: PinPlace(x: 0, y: 0), ids: &ids)
        try opened.save(options: Self.options)
        #expect(try older("look", book.file.path).first == "editable")
    }

    @Test("Its versions have the board if it knows it, and going back to one without, here or there, leaves the board alone")
    func versions() throws {
        var pinned = try Pinned()
        let board = pinned.board, kept = pinned.book.package.project.board
        try older("version", pinned.path, "Made there")
        try older("write", pinned.path, "Later", "0")
        // Also to one of ours that lists a board.
        for name in ["Made there", "With a board", "First draft"] {
            try older("back", pinned.path, name)
            #expect(pinned.board == board, "\(name)")
            #expect(try older("look", pinned.path) == ["editable"], "\(name)")
        }
        try pinned.book.reopen()
        let versions = pinned.book.package.versions().versions
        let theirs = try #require(versions.first { $0.name == "Made there" }), ours = try #require(versions.first { $0.name == "With a board" })
        #expect((theirs.parts["board.json"] != nil) == knowsTheBoard && ours.parts["board.json"] != nil)
        try pinned.book.package.project.removePins(Set(try #require(kept).pins.map(\.id)))
        let empty = pinned.book.package.project
        pinned.book.package.project.goBack(to: pinned.book.package.project(in: theirs).project, asIn: theirs)
        #expect(pinned.book.package.project.board == (knowsTheBoard ? kept : empty.board))
        pinned.book.package.project.goBack(to: pinned.book.package.project(in: ours).project, asIn: ours)
        #expect(pinned.book.package.project.board == kept)
    }

    @Test("It takes no picture out of a book with a board, because it can't know what the board needs", .enabled(if: !knowsTheBoard, "It knows the board"))
    func pictures() throws {
        let pinned = try Pinned(), before = try contents(pinned.book.file)
        for name in [pinned.pdf, pinned.scan, pinned.book.older] {
            #expect(try older("free", pinned.path, "\(name)") == ["newerFormat"])
        }
        #expect(try contents(pinned.book.file) == before)
    }

    @Test("Unsaved writing goes from one to the other after a crash, and the board stays")
    func journals() throws {
        var pinned = try Pinned()
        let board = pinned.board, folder = pinned.book.folder.file("Journal")
        try older("record", pinned.path, folder.path, "Unsaved there")
        try pinned.book.reopen()
        guard case .unsavedChanges(let recovered) = try RecoveryJournal(folder: folder).recover(for: pinned.book.package) else {
            Issue.record("Its writing was not brought back")
            return
        }
        #expect(recovered.project.board == pinned.book.package.project.board)
        #expect(recovered.project.sections[pinned.book.chapter]?.plainText.contains("Unsaved there") == true)

        // The other way: this build is gone with a pin and words that were not saved, and the author opens the older one.
        let ours = pinned.book.folder.file("Our journal")
        var journal = try RecoveryJournal(folder: ours)
        try journal.reset(to: pinned.book.package)
        try pinned.book.package.project.type("Unsaved here. ", replacing: 0..<0, in: pinned.book.chapter, ids: &pinned.book.ids)
        try journal.record(pinned.book.package)
        let how = try older("recover", pinned.path, ours.path)
        #expect(pinned.board == board && how != ["nothing"], "\(how)")
        let place = how == ["separate copy"] ? ours.appending(path: "copy", directoryHint: .isDirectory) : pinned.book.file
        #expect(try ProjectPackage.open(place).project.sections[pinned.book.chapter]?.plainText.contains("Unsaved here.") == true)
        print("OLDER BUILD, a journal of this one: \(how)")
    }

    /// The list of files is here, and the board it announces isn't yet. The older build doesn't know that a board is a
    /// part, so it doesn't wait for it.
    @Test("A board that was still coming when it saved is shown when it arrives")
    func late() throws {
        var pinned = try Pinned()
        let old = try #require(pinned.board), url = pinned.book.file.appending(path: "board.json")
        pinned.book.package.project.addPin(.note("From another Mac"), at: PinPlace(x: 0, y: 0), ids: &pinned.book.ids)
        try pinned.book.save()
        let new = try #require(pinned.board), whole = pinned.book.package.project.board
        for isOldThere in [true, false] {
            if isOldThere { try old.write(to: url) } else { try FileManager.default.removeItem(at: url) }
            #expect(try older("look", pinned.path).first == "editable")
            try older("write", pinned.path, "Meanwhile", "0")
            #expect(pinned.board == (isOldThere ? old : nil))
            // iCloud brings it after that.
            try new.write(to: url)
            let opened = try ProjectPackage.open(pinned.book.file)
            #expect(opened.project.board == whole && opened.access == .editable, "\(isOldThere), \(opened.notices)")
            var saved = opened
            saved.project.title = "Gone on"
            try saved.save(options: Self.options)
            #expect(try ProjectPackage.open(pinned.book.file).project.board == whole)
        }
    }

    @Test("Taking turns at random, neither loses anything of the other", arguments: 0..<24 as Range<UInt64>)
    func turns(_ seed: UInt64) throws {
        let folder = try TemporaryFolder(), file = folder.file("Book")
        var session = try RandomSession(seed: 700_000 + seed), package = ProjectPackage(project: session.project)
        // A file keeps the number once it has needed it.
        var isNew = false
        for round in 0..<4 {
            for _ in 0..<25 { try session.advance() }
            isNew = isNew || session.project.board != nil || session.project.pages != nil
            package.project = session.project
            package.writing = session.writing
            for data in session.pictures { _ = try package.addPicture(data, fileExtension: "png") }
            for data in session.pages { _ = try package.addPicture(data, fileExtension: "pdf") }
            if round == 1 { package.keepVersion(named: "Ours", at: PictureRoomTests.start, ids: &session.ids) }
            try package.save(to: file, options: Self.options)
            #expect(try older("look", file.path) == ["editable"], "seed \(seed)")
            let words = "Turn \(round)."
            try older("write", file.path, words, "12")
            if round == 2 { try older("version", file.path, "Theirs") }
            let opened = try ProjectPackage.open(file)
            #expect(opened.notices == [] && opened.project.board == session.project.board && opened.project.pages == session.project.pages, "seed \(seed), round \(round)")
            #expect(opened.project.sections.values.contains { $0.plainText.contains(words) }, "seed \(seed), round \(round)")
            #expect(opened.project.items == session.project.items && opened.project.decisions.count == session.project.decisions.count)
            #expect(try format(file).minor == (isNew ? 3 : 2))
            session.project = opened.project
            session.history = ProjectHistory()
            session.writing = opened.writing
            session.writingBefore = []
            package = opened
        }
    }
}
