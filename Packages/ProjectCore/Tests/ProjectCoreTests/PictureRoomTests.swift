import Foundation
@testable import ProjectFile
import ProjectModel
import Testing

/// Pictures leave a file only when it is certain that nothing needs them, or because the author chose to.
@Suite("Room for pictures")
struct PictureRoomTests {
    struct Interruption: Error {}
    static let start = Date(timeIntervalSince1970: 1_900_000_000), day: TimeInterval = 24 * 60 * 60

    /// A book with a picture in its first chapter, one inside a footnote, and one that only a version still has.
    struct Book {
        let folder: TemporaryFolder
        let file: URL
        var package: ProjectPackage
        var ids = IdentityMaker.repeatable(71)
        let chapter: SectionID
        let shown: AssetName, inNote: AssetName, older: AssetName
        let version: ProjectVersion

        init() throws {
            folder = try TemporaryFolder()
            file = folder.file("The Salt Ferry")
            var project = Project(id: ids.make(), title: "The Salt Ferry"), ids = self.ids
            chapter = try project.addSection(role: .chapter, title: "The chart", ids: &ids)
            var package = ProjectPackage(project: project)
            shown = try package.addPicture(smallPicture(1), fileExtension: "png")
            inNote = try package.addPicture(smallPicture(2), fileExtension: "png")
            older = try package.addPicture(smallPicture(3) + Data(count: 100), fileExtension: "png")
            func picture(_ name: AssetName, _ caption: ExactString) -> Inline {
                .picture(Picture(id: ids.make(), asset: name, caption: [TextBlock(id: ids.make(), text: caption)]))
            }
            let blocks = [
                TextBlock(id: ids.make(), text: "The harbour kept two ledgers."),
                TextBlock(header: BlockHeader(id: ids.make()), inlines: [picture(shown, "The crossing")]),
                TextBlock(header: BlockHeader(id: ids.make()), inlines: [
                    .text("One was true.", .none),
                    .footnote(Footnote(id: ids.make(), content: [TextBlock(header: BlockHeader(id: ids.make()), inlines: [picture(inNote, "The stove")])])),
                ]),
                TextBlock(header: BlockHeader(id: ids.make()), inlines: [picture(older, "The lighthouse")]),
            ]
            try package.project.setSection(ProjectSection(header: try #require(package.project.sections[chapter]).header, opening: blocks))
            version = package.keepVersion(named: "First draft", at: PictureRoomTests.start, ids: &ids)
            try package.project.removePicture(older, ids: &ids)
            self.ids = ids
            self.package = package
            try save()
        }

        func has(_ name: AssetName) -> Bool { FileManager.default.fileExists(atPath: file.appending(path: "assets/\(name)").path) }

        var manifest: String { String(decoding: (try? Data(contentsOf: file.appending(path: "manifest.json"))) ?? Data(), as: UTF8.self) }

        static func options(day: Double = 0, needs: PictureNeeds = PictureNeeds()) -> SaveOptions {
            var options = SaveOptions(pictureNeeds: { needs })
            options.now = PictureRoomTests.start + day * PictureRoomTests.day
            return options
        }

        /// Saves like an author who writes a little every time.
        mutating func save(day: Double = 0, needs: PictureNeeds = PictureNeeds()) throws {
            package.project.title = ExactString("The Salt Ferry, day \(day)")
            try package.save(to: file, options: Self.options(day: day, needs: needs))
        }

        /// A picture that is in the file and that nothing uses.
        mutating func addUnused() throws -> AssetName {
            let name = try package.addPicture(smallPicture(9), fileExtension: "png")
            try save()
            return name
        }

        mutating func reopen() throws { package = try ProjectPackage.open(file) }
    }

    // MARK: By itself

    @Test("A picture that nothing uses stays for 30 days, and then goes by itself")
    func goesByItself() throws {
        var book = try Book()
        let unused = try book.addUnused()
        for day in stride(from: 1.0, through: 29, by: 4) { try book.save(day: day) }
        #expect(book.has(unused), "It went too early")
        try book.save(day: 30)
        #expect(!book.has(unused))
        #expect([book.shown, book.inNote, book.older].allSatisfy(book.has))
        try book.reopen()
        #expect(book.package.notices == [] && book.package.isRemoved(unused))
    }

    @Test("The days that are left are those until the save that takes it")
    func daysLeft() throws {
        var book = try Book()
        let unused = try book.addUnused()
        func left(_ day: Double) throws -> Int? {
            try book.package.sparePictures(needs: PictureNeeds(), now: Self.start + day * Self.day).first { $0.name == unused }?.daysLeft
        }
        #expect(try left(0) == 30 && left(2.5) == 28)
        for day in stride(from: 6.0, through: 18, by: 6) { try book.save(day: day) }
        #expect(try left(18) == 12)
        #expect(try left(25) == 5 && left(60) == 5, "No more than a week counts at once")
        #expect(try left(-10) == 30, "The clock went back")
        try book.save(day: 24)
        #expect(try left(29.5) == 1 && left(30) == 0)
        #expect(try book.package.sparePictures(needs: PictureNeeds(own: [unused.fingerprint])).first { $0.name == unused }?.daysLeft == .some(nil))
        #expect(try book.package.sparePictures(needs: PictureNeeds()).first { $0.name == book.older }?.daysLeft == .some(nil))
        try book.save(day: 30)
        #expect(!book.has(unused))
    }

    @Test("Saving again on the same day writes the same file")
    func sameBytes() throws {
        var book = try Book()
        _ = try book.addUnused()
        let before = book.manifest
        try book.package.save(options: Book.options(day: 0.4))
        #expect(book.manifest == before && before.contains("unusedPictures"))
    }

    @Test("Undo, a journal and nobody to ask each keep a picture, and its time begins again")
    func whoNeedsIt() throws {
        for way in ["undo", "journal", "nobody", "error"] {
            var book = try Book()
            let unused = try book.addUnused()
            for day in stride(from: 5.0, through: 25, by: 5) { try book.save(day: day) }
            var options = Book.options(day: 31)
            options.pictureNeeds = switch way {
            case "undo": { PictureNeeds(own: [unused.fingerprint]) }
            case "journal": { PictureNeeds(waiting: [unused.fingerprint]) }
            case "nobody": nil
            default: { throw Interruption() }
            }
            try book.package.save(options: options)
            #expect(book.has(unused), "\(way)")
            for day in stride(from: 32.0, through: 60, by: 4) { try book.save(day: day) }
            #expect(book.has(unused), "\(way) did not begin again")
            try book.save(day: 63)
            #expect(!book.has(unused), "\(way) kept it for ever")
        }
    }

    @Test("A picture that comes back into the book begins again when it is deleted again")
    func usedAgain() throws {
        var book = try Book()
        let unused = try book.addUnused()
        for day in stride(from: 5.0, through: 25, by: 5) { try book.save(day: day) }
        let without = book.package.project, section = try #require(without.sections[book.chapter])
        let block = TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [.picture(Picture(id: book.ids.make(), asset: unused))])
        try book.package.project.setSection(ProjectSection(header: section.header, opening: section.opening + [block]))
        try book.save(day: 31)
        book.package.project = without
        for day in stride(from: 32.0, through: 60, by: 4) { try book.save(day: day) }
        #expect(book.has(unused))
        try book.save(day: 63)
        #expect(!book.has(unused))
    }

    @Test("A clock that goes back or far ahead takes no picture away")
    func clock() throws {
        var book = try Book()
        let unused = try book.addUnused()
        try book.save(day: 5)
        try book.save(day: 4000)
        #expect(book.has(unused), "A clock that jumped ahead took it")
        // Put right again, so nobody knows how long it has been.
        try book.save(day: 6)
        for day in stride(from: 10.0, through: 34, by: 4) { try book.save(day: day) }
        #expect(book.has(unused), "The time before the jump counted")
        try book.save(day: 36)
        #expect(!book.has(unused))
    }

    @Test("Any part that has not arrived or can’t be read keeps every picture from going by itself, and the time begins again")
    func notAllHere() throws {
        func damage(_ path: String, _ book: Book) throws { try Data("{".utf8).write(to: book.file.appending(path: path)) }
        func remove(_ path: String, _ book: Book) throws { try FileManager.default.removeItem(at: book.file.appending(path: path)) }
        let ways: [(String, (Book) throws -> Void)] = [
            ("a version is away", { try remove("versions/\($0.version.id).json", $0) }),
            ("a version is damaged", { try damage("versions/\($0.version.id).json", $0) }),
            ("a part of a version is away", { book in
                let mark = try #require(book.version.parts["sections/\(book.chapter).json"])
                try remove("versions/parts/\(mark).json", book)
            }),
            ("a part of a version is damaged", { book in
                let mark = try #require(book.version.parts["sections/\(book.chapter).json"])
                try damage("versions/parts/\(mark).json", book)
            }),
            ("the chapter is away", { try remove("sections/\($0.chapter).json", $0) }),
            ("the chapter is damaged", { try damage("sections/\($0.chapter).json", $0) }),
            ("the story is away", { try remove("story.json", $0) }),
        ]
        for (name, happen) in ways {
            var book = try Book()
            let unused = try book.addUnused()
            for day in stride(from: 5.0, through: 25, by: 5) { try book.save(day: day) }
            try happen(book)
            try book.reopen()
            try book.save(day: 31)
            #expect([unused, book.shown, book.inNote, book.older].allSatisfy(book.has), "\(name)")
            #expect(!book.manifest.contains("unusedPictures"), "\(name): the time did not begin again")
            // The author can choose to, unless something is there that can't be read.
            var copy = book.package
            copy.removePictures([book.older])
            if name.hasSuffix("damaged") {
                #expect(throws: PictureDoubt.unreadable, "\(name)") { try copy.save(options: Book.options(day: 31)) }
                #expect(book.has(book.older), "\(name)")
            } else {
                #expect(try copy.sparePictures(needs: PictureNeeds()).contains { $0.name == book.older && $0.mayBeInLatePart }, "\(name)")
                try copy.save(options: Book.options(day: 31))
                #expect(!book.has(book.older) && book.has(unused), "\(name)")
            }
        }
    }

    @Test("Two states of the file in iCloud keep every picture")
    func conflict() throws {
        var book = try Book()
        let unused = try book.addUnused()
        for day in stride(from: 5.0, through: 25, by: 5) { try book.save(day: day) }
        var options = Book.options(day: 31)
        options.isInConflict = { _ in true }
        try book.package.save(options: options)
        #expect(book.has(unused))
        book.package.removePictures([book.older])
        #expect(throws: PictureDoubt.inConflict) { try book.package.save(options: options) }
        #expect(book.has(book.older))
    }

    @Test("What this version doesn’t know, and what was set aside, can use a picture too")
    func unknownUses() throws {
        for path in ["board.json", "damaged/notes.txt", "versions/later/board.json"] {
            var book = try Book()
            let unused = try book.addUnused(), place = book.file.appending(path: path)
            try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("pin: assets/\(unused)".utf8).write(to: place)
            for day in stride(from: 5.0, through: 60, by: 5) { try book.save(day: day) }
            #expect(book.has(unused), "\(path)")
        }
        // An element of a newer version in the text.
        var book = try Book()
        let unused = try book.addUnused()
        var element = JSONObject()
        element["type"] = "gallery"
        element["id"] = "6f1f0a52-3f0e-4f7e-9a53-0d6f0d1c7a11"
        element["shows"] = .array([.string(ExactString("\(unused)"))])
        let section = try #require(book.package.project.sections[book.chapter])
        let block = TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [.unknown(element)])
        try book.package.project.setSection(ProjectSection(header: section.header, opening: section.opening + [block]))
        for day in stride(from: 5.0, through: 60, by: 5) { try book.save(day: day) }
        #expect(book.has(unused), "An element of a newer version")
    }

    enum Damage: CaseIterable { case cutBefore, cutAfter, zeros, empty }

    @Test("A chapter that was set aside damaged may have shown any picture, so none goes by itself. The author can still choose to", arguments: Damage.allCases)
    func damagedChapter(_ damage: Damage) throws {
        var book = try Book()
        let unused = try book.addUnused(), file = book.file.appending(path: "sections/\(book.chapter).json")
        var without = book.package.project
        for name in without.pictures { try without.removePicture(name, ids: &book.ids) }
        let whole = try Data(contentsOf: file), mark = try #require(whole.range(of: Data(book.shown.fingerprint.utf8)))
        let data = switch damage {
        case .cutBefore: whole.prefix(mark.lowerBound - 5)
        case .cutAfter: whole.prefix(mark.upperBound + 30)
        case .zeros: Data(count: whole.count)
        case .empty: Data()
        }
        try data.write(to: file)
        try book.reopen()
        // It is brought back without its picture.
        let before = book.package.project
        try book.package.project.restoreSection(book.chapter, from: without, ids: &book.ids)
        book.package.keepWhatIsHere(broughtBackIn: before)
        for day in stride(from: 5.0, through: 80, by: 5) {
            try book.save(day: day)
            try book.reopen()
        }
        #expect(book.has(unused) && book.has(book.shown))
        let spare = try book.package.sparePictures(needs: PictureNeeds())
        #expect(spare.contains { $0.name == unused && $0.mayBeInDamaged && $0.daysLeft == nil })
        book.package.removePictures([unused])
        try book.save(day: 81)
        #expect(!book.has(unused) && book.has(book.shown))
    }

    @Test("What was set aside whole still says what it shows, and keeps nothing else")
    func wholeSetAside() throws {
        var book = try Book()
        let unused = try book.addUnused(), aside = book.file.appending(path: "damaged", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
        try FileManager.default.copyItem(
            at: book.file.appending(path: "sections/\(book.chapter).json"), to: aside.appending(path: "0123456789ab-sections-\(book.chapter).json")
        )
        try book.package.project.removePicture(book.inNote, ids: &book.ids)
        for day in stride(from: 5.0, through: 60, by: 5) { try book.save(day: day) }
        #expect(!book.has(unused) && book.has(book.inNote))
    }

    // MARK: Because the author chose to

    @Test("The list has the pictures that only older versions show, with their sizes, largest first")
    func list() throws {
        var book = try Book()
        try book.package.project.removePicture(book.shown, ids: &book.ids)
        try book.save()
        let spare = try book.package.sparePictures(needs: PictureNeeds())
        #expect(spare.map(\.name) == [book.older, book.shown])
        #expect(spare.map(\.bytes) == [smallPicture(3).count + 100, smallPicture(1).count])
        #expect(spare.allSatisfy { $0.versions.map(\.name) == ["First draft"] })
        #expect(try book.package.sparePictures(needs: PictureNeeds(waiting: [book.older.fingerprint])).map(\.name) == [book.shown])
        #expect(try book.package.versions(showing: book.older).versions.count == 1)
    }

    @Test("A removed picture is gone at once, its versions stay whole, and going back keeps its place and caption")
    func goingBack() throws {
        var book = try Book()
        book.package.removePictures([book.older])
        try book.save()
        #expect(!book.has(book.older) && book.has(book.shown) && book.has(book.inNote))
        try book.reopen()
        #expect(book.package.notices == [] && book.package.isRemoved(book.older))
        #expect(try book.package.sparePictures(needs: PictureNeeds()).isEmpty)

        #expect(try book.package.restore(book.version, named: "Before going back", at: Self.start, ids: &book.ids) == [])
        #expect(book.package.project == book.package.project(in: book.version).project)
        #expect(book.package.project.count(of: book.older) == 1)
        try book.package.save(options: Book.options())
        try book.reopen()
        // Not missing: the author knows.
        #expect(book.package.notices == [])
        #expect(throws: PackageError.pictureWasRemoved) { try book.package.picture(book.older) }
        #expect(try book.package.picture(book.shown) == smallPicture(1))
    }

    @Test("The same picture added again is a new one")
    func addedAgain() throws {
        var book = try Book()
        book.package.removePictures([book.older])
        try book.save()
        #expect(book.manifest.contains("removedPictures"))
        #expect(try book.package.addPicture(smallPicture(3) + Data(count: 100), fileExtension: "png") == book.older)
        #expect(!book.package.isRemoved(book.older))
        try book.save()
        #expect(book.has(book.older) && !book.manifest.contains("removedPictures"))
        // If its file is lost now, that is a loss and not a decision.
        _ = try book.package.restore(book.version, named: "Before going back", at: Self.start, ids: &book.ids)
        try book.package.save(options: Book.options())
        try FileManager.default.removeItem(at: book.file.appending(path: "assets/\(book.older)"))
        try book.reopen()
        #expect(book.package.notices.map(\.kind) == [.missing])
    }

    @Test("A picture pasted while a save takes it out is not lost, also with another save before it", arguments: [false, true])
    func pastedMeanwhile(isSecond: Bool) throws {
        var book = try Book()
        let bytes = try book.package.picture(book.older), old = book.package.project(in: book.version).project
        var open = book.package, first = open, removal = open
        removal.removePictures([book.older])
        // Pasted after both copies were made.
        #expect(try open.addPicture(bytes, fileExtension: "png") == book.older)
        open.project = old
        if isSecond {
            first.project.title = "The first save"
            try first.save(to: book.file, options: Book.options())
            removal.adoptFile(of: first)
        }
        try removal.save(to: book.file, options: Book.options())
        #expect(!book.has(book.older))
        if isSecond { open.adoptFile(of: first) }
        open.adoptFile(of: removal)
        #expect(try open.picture(book.older) == bytes)
        #expect(!open.isRemoved(book.older) && open.missingPictures() == [])

        try open.save(to: book.file, options: Book.options())
        #expect(open.unsavedPictures.isEmpty)
        try book.reopen()
        #expect(book.package.project == old && book.package.notices == [])
        #expect(try book.package.picture(book.older) == bytes)
        #expect(!book.package.isRemoved(book.older))
    }

    @Test("A picture named only in a chapter that has not arrived counts as used", arguments: [false, true])
    func onlyInMissingChapter(wasOpen: Bool) throws {
        var book = try Book()
        let only = try book.package.addPicture(smallPicture(9), fileExtension: "png")
        let late = try book.package.project.addSection(role: .chapter, title: "Slack water", ids: &book.ids)
        let section = try #require(book.package.project.sections[late])
        let picture = Inline.picture(Picture(id: book.ids.make(), asset: only))
        try book.package.project.setSection(ProjectSection(header: section.header, opening: [
            TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [picture]),
        ]))
        try book.save()
        let before = book.package, path = book.file.appending(path: "sections/\(late).json"), chapter = try Data(contentsOf: path)
        try FileManager.default.removeItem(at: path)
        try book.reopen()
        // What was open here can stand in for it.
        if wasOpen { book.package.keepOpenParts(of: before) }
        for day in stride(from: 1.0, through: 90, by: 6) { try book.save(day: day) }
        #expect(book.has(only))
        if wasOpen {
            // This Mac had read the very chapter that the list announces, so nothing is to come and it is in the file again.
            #expect(try Data(contentsOf: path) == chapter)
            #expect(try book.package.sparePictures(needs: PictureNeeds()).map(\.name) == [book.older])
            var copy = book.package
            copy.removePictures([only])
            #expect(throws: PictureDoubt.isShown) { try copy.save(options: Book.options(day: 90)) }
        } else {
            // On offer, because the author decides. None goes by itself.
            let spare = try book.package.sparePictures(needs: PictureNeeds())
            #expect(Set(spare.map(\.name)) == [only, book.older] && spare.allSatisfy { $0.mayBeInLatePart && $0.daysLeft == nil })
        }
        #expect(book.has(only))
        // It arrives.
        try chapter.write(to: path)
        try book.reopen()
        #expect(book.package.project.pictures.contains(only))
        try book.save(day: 91)
        #expect(book.has(only))
    }

    /// Every file of a book, to see that nothing changed.
    private func files(_ url: URL) throws -> [String: Data] {
        let listing = try Listing(url)
        return try Dictionary(uniqueKeysWithValues: listing.files.map { ($0, try listing.data($0)) })
    }

    @Test("While the file still has the older chapter and its list announces a newer one, no picture is unused or removed")
    func newerChapterToCome() throws {
        var book = try Book()
        let only = try book.addUnused(), path = book.file.appending(path: "sections/\(book.chapter).json")
        let older = try Data(contentsOf: path)
        // The other Mac shows the picture in the chapter. Its list is here, and the chapter isn't yet.
        try paste(only, removed: false, &book)
        try book.save()
        let newer = try Data(contentsOf: path)
        try older.write(to: path)
        try book.reopen()
        #expect(!book.package.project.pictures.contains(only))
        for day in stride(from: 1.0, through: 90, by: 6) { try book.save(day: day) }
        #expect(book.has(only) && !book.manifest.contains("unusedPictures"))
        #expect(try book.package.sparePictures(needs: PictureNeeds()).allSatisfy { $0.mayBeInLatePart && $0.daysLeft == nil })
        #expect(try book.package.versions(showing: only).mayBeInLatePart)
        let before = try files(book.file)
        // Out of the text as well, which writes in the chapter that is awaited.
        var copy = book.package
        copy.removePictures([book.shown])
        try copy.project.removePicture(book.shown, ids: &book.ids)
        #expect(throws: PictureDoubt.heldUp) { try copy.save(options: Book.options(day: 91)) }
        #expect(try files(book.file) == before, "A refused removal changes nothing")
        try newer.write(to: path)
        try book.reopen()
        #expect(book.package.project.pictures.contains(only))
        try book.save(day: 92)
        #expect(try book.package.sparePictures(needs: PictureNeeds()).map(\.name) == [book.older])
    }

    enum Ending: CaseIterable { case none, chapterComes, fileComes, fileComesWhileOpen }

    @Test("A chapter the author stopped waiting for can still come. No picture goes by itself until then, and one they removed says so in it", arguments: Ending.allCases)
    func chapterPassedOver(_ removal: Ending) throws {
        var book = try Book()
        // The other Mac puts a picture in that nothing here uses, and only the chapter is late.
        let only = try book.addUnused(), path = book.file.appending(path: "sections/\(book.chapter).json"), older = try Data(contentsOf: path)
        try paste(only, removed: false, &book)
        try book.save()
        let newer = try Data(contentsOf: path), theirs = try files(book.file)
        try older.write(to: path)
        try book.reopen()
        #expect(book.package.isWaiting)
        book.package.keepWhatIsHere()
        try book.save()
        #expect(!book.package.isWaiting && book.package.passedOver.count == 1)
        for day in stride(from: 1.0, through: 90, by: 6) { try book.save(day: day) }
        #expect(book.has(only) && !book.manifest.contains("unusedPictures"))
        #expect(try book.package.sparePictures(needs: PictureNeeds()).contains { $0.name == only && $0.mayBeInLatePart && $0.daysLeft == nil })
        let passed = book.package.passedOver
        if removal != .none {
            book.package.removePictures([only])
            try book.save(day: 91)
            #expect(!book.has(only) && book.package.passedOver == passed)
            let open = book.package
            if removal == .chapterComes { try newer.write(to: path) } else {
                // The other Mac's own list, which knows nothing of the removal, and everything but the picture.
                for (name, data) in theirs where name != "assets/\(only)" { try data.write(to: book.file.appending(path: name)) }
            }
            try book.reopen()
            if removal == .fileComesWhileOpen {
                book.package.keepOpenParts(of: open)
            } else {
                book.package.passOver(passed)
                book.package.takeRemovals(open.removalsToRemember)
            }
            #expect(book.package.project.pictures.contains(only) && book.package.isRemoved(only))
            #expect(book.package.missingPictures().isEmpty && book.package.notices == [], "\(book.package.notices)")
            try book.save(day: 92)
            try book.reopen()
            #expect(book.package.project.pictures.contains(only) && book.package.isRemoved(only) && book.package.notices == [])
            return
        }
        // It comes after all, and shows its picture.
        try newer.write(to: path)
        try book.reopen()
        book.package.passOver(passed)
        try book.save(day: 92)
        #expect(book.package.project.pictures.contains(only) && book.has(only) && book.package.passedOver.isEmpty)
        #expect(try book.package.sparePictures(needs: PictureNeeds()).contains { $0.name == book.older })
    }

    @Test("A version that is still to come is waited for, however often the book is saved meanwhile")
    func versionToCome() throws {
        var book = try Book()
        let path = "versions/\(book.version.id).json", file = book.file.appending(path: path), record = try Data(contentsOf: file)
        // An older one of it.
        let text = String(decoding: record, as: UTF8.self)
        #expect(text.contains("First draft"))
        try Data(text.replacingOccurrences(of: "First draft", with: "Draft").utf8).write(to: file)
        try book.reopen()
        func isCareful() throws -> Bool {
            try book.package.sparePictures(needs: PictureNeeds()).contains { $0.name == book.older && $0.mayBeInLatePart && $0.daysLeft == nil }
        }
        #expect(try isCareful())
        // None of it, and not the chapter with the picture either.
        let mark = try #require(book.version.parts["sections/\(book.chapter).json"])
        let part = book.file.appending(path: "versions/parts/\(mark).json"), chapter = try Data(contentsOf: part)
        for away in [file, part] { try FileManager.default.removeItem(at: away) }
        for day in stride(from: 1.0, through: 90, by: 6) {
            try book.reopen()
            try book.save(day: day)
        }
        #expect(book.has(book.older) && !book.manifest.contains("unusedPictures"))
        #expect(book.package.filesListed[path] == sha256(record), "The list goes on announcing it")
        #expect(try isCareful())
        // A copy waits for nothing.
        var copy = book.package
        try copy.save(to: book.folder.file("Copy"), options: Book.options(day: 91))
        #expect(try copy.sparePictures(needs: PictureNeeds()).map(\.name) == [book.older])
        // It arrives.
        try record.write(to: file)
        try book.reopen()
        #expect(try isCareful())
        try chapter.write(to: part)
        try book.reopen()
        #expect(try book.package.versions(showing: book.older).versions == [book.version])
        try book.save(day: 92)
        book.package.removePictures([book.older])
        try book.save(day: 93)
        #expect(!book.has(book.older))
    }

    @Test("Removed while the version that shows it is still to come: once it comes, it says that the picture was removed")
    func removedBeforeItsVersion() throws {
        var book = try Book()
        let file = book.file.appending(path: "versions/\(book.version.id).json"), record = try Data(contentsOf: file)
        try FileManager.default.removeItem(at: file)
        try book.reopen()
        book.package.removePictures([book.older])
        try book.save()
        #expect(!book.has(book.older))
        try record.write(to: file)
        try book.reopen()
        let version = try #require(book.package.versions().versions.first)
        #expect(book.package.project(in: version).project.pictures.contains(book.older))
        #expect(book.package.isRemoved(book.older) && book.package.notices == [])
    }

    // MARK: Removed in another book

    /// Shows a picture at the end of the chapter, as a paste does.
    private func paste(_ name: AssetName, removed: Bool = true, _ book: inout Book) throws {
        if removed { book.package.noteRemovedElsewhere([name]) }
        let section = try #require(book.package.project.sections[book.chapter])
        let place = Inline.picture(Picture(id: book.ids.make(), asset: name, caption: [TextBlock(id: book.ids.make(), text: "The harbour")]))
        let block = TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [place])
        try book.package.project.setSection(ProjectSection(header: section.header, opening: section.opening + [block], scenes: section.scenes))
    }

    @Test("What another book removed is known here too, also in a copy and in a version", arguments: [false, true])
    func removedElsewhere(asCopy: Bool) throws {
        var book = try Book()
        let gone = try #require(AssetName(data: smallPicture(40), fileExtension: "png"))
        try paste(gone, &book)
        #expect(book.package.isRemoved(gone) && book.package.missingPictures() == [])
        let place = asCopy ? book.folder.file("Copy") : book.file
        try book.package.save(to: place, options: Book.options())
        var read = try ProjectPackage.open(place)
        #expect(read.isRemoved(gone) && read.notices == [])
        #expect(throws: PackageError.pictureWasRemoved) { try read.picture(gone) }

        // Only a version shows it now.
        _ = read.keepVersion(named: "With the harbour", at: Self.start, ids: &book.ids)
        try read.project.removePicture(gone, ids: &book.ids)
        try read.save(to: place, options: Book.options())
        #expect(try ProjectPackage.open(place).isRemoved(gone))
    }

    @Test("A paste that was undone leaves the file as it was, also if it was saved in between", arguments: [false, true])
    func undonePaste(isSaved: Bool) throws {
        var book = try Book()
        let gone = try #require(AssetName(data: smallPicture(40), fileExtension: "png"))
        let before = book.package.project, manifest = book.manifest
        try paste(gone, &book)
        let pasted = book.package.project
        if isSaved {
            try book.package.save(to: book.file, options: Book.options())
            #expect(book.manifest.contains("removedPictures"))
        }
        book.package.project = before
        try book.package.save(to: book.file, options: Book.options())
        #expect(book.manifest == manifest)
        // Redo.
        book.package.project = pasted
        try book.package.save(to: book.file, options: Book.options())
        #expect(try ProjectPackage.open(book.file).isRemoved(gone))
    }

    @Test("A book that has the picture shows it and writes nothing down")
    func hasItItself() throws {
        var book = try Book()
        let manifest = book.manifest
        for name in [book.older, book.shown] {
            let before = book.package.project
            try paste(name, &book)
            #expect(!book.package.isRemoved(name) && book.package.removedElsewhere.isEmpty)
            #expect(try book.package.picture(name).isEmpty == false)
            try book.package.save(to: book.file, options: Book.options())
            #expect(!book.manifest.contains("removedPictures"))
            book.package.project = before
            try book.package.save(to: book.file, options: Book.options())
        }
        #expect(book.manifest == manifest)
        // And one that comes with its file later is a picture like any other.
        let later = try book.package.addPicture(smallPicture(40), fileExtension: "png")
        try paste(later, &book)
        #expect(book.package.removedElsewhere.isEmpty, "It is here, only not saved yet")
        try book.package.save(to: book.file, options: Book.options())
        #expect(!book.manifest.contains("removedPictures") && book.has(later))
    }

    @Test("A picture this book lost stays a loss, whatever is pasted")
    func ownLoss() throws {
        var book = try Book()
        for name in [book.shown, book.older] { try FileManager.default.removeItem(at: book.file.appending(path: "assets/\(name)")) }
        try book.reopen()
        #expect(book.package.missingPictures() == [book.shown])
        for name in [book.shown, book.older] { try paste(name, &book) }
        #expect(!book.package.isRemoved(book.shown) && !book.package.isRemoved(book.older))
        try book.package.save(to: book.file, options: Book.options())
        #expect(!book.manifest.contains("removedPictures"))
    }

    @Test("After a crash the journal still knows what was removed elsewhere", arguments: [false, true])
    func removedElsewhereInJournal(isWholeFile: Bool) throws {
        var book = try Book()
        let gone = try #require(AssetName(data: smallPicture(40), fileExtension: "png")), place = book.folder.file("Journal")
        var journal = try RecoveryJournal(folder: place)
        try journal.reset(to: book.package)
        try paste(gone, &book)
        try journal.record(book.package)
        let found = try RecoveryJournal(folder: place)
        let back: ProjectPackage
        if isWholeFile {
            guard case .unsavedChanges(let recovered) = found.recover(for: try ProjectPackage.open(book.file)) else {
                return #expect(Bool(false), "The paste is unsaved")
            }
            back = recovered
        } else {
            back = try #require(found.recoverWithoutFile())
        }
        #expect(back.project.pictures.contains(gone) && back.isRemoved(gone))
        #expect(!back.missingPictures().contains(gone))
    }

    @Test("What the book shows is never removed, whoever asks")
    func shown() throws {
        var book = try Book()
        for name in [book.shown, book.inNote] {
            var copy = book.package
            copy.removePictures([name, book.older])
            #expect(throws: PictureDoubt.isShown) { try copy.save(options: Book.options()) }
        }
        #expect([book.shown, book.inNote, book.older].allSatisfy(book.has))
        book.package.removePictures([book.older])
        #expect(throws: PictureDoubt.isWaitedFor) {
            try book.package.save(options: Book.options(needs: PictureNeeds(waiting: [book.older.fingerprint])))
        }
        // The author's own undo steps don't stand in the way of what they choose.
        try book.package.save(options: Book.options(needs: PictureNeeds(own: [book.older.fingerprint])))
        #expect(!book.has(book.older))
    }

    @Test("An interrupted removal leaves the old file or the new one, whole", arguments: [true, false])
    func interrupted(swap: Bool) throws {
        func options() -> SaveOptions {
            var options = Book.options()
            options.usesSwap = swap
            return options
        }
        var steps: [SaveStep] = []
        var first = try Book()
        first.package.removePictures([first.older])
        try first.package.save(options: options()) { steps.append($0) }
        #expect(steps.count > 15)
        for (index, step) in steps.enumerated() {
            let book = try Book()
            var package = book.package, passed = 0
            package.removePictures([book.older])
            #expect(throws: Interruption.self) {
                try package.save(options: options()) { _ in
                    defer { passed += 1 }
                    if passed == index { throw Interruption() }
                }
            }
            let opened = try ProjectPackage.open(book.file)
            #expect(opened.notices == [], "\(step)")
            #expect(opened.checkPictures() == [], "\(step)")
            #expect(opened.project == book.package.project, "\(step)")
            #expect(opened.isRemoved(book.older) == !book.has(book.older), "\(step)")
            #expect(book.has(book.older) == (step != .replaced), "\(step)")
            #expect(book.has(book.shown) && book.has(book.inNote), "\(step)")
        }
    }

    @Test("Another Mac that saved meanwhile is not overwritten, and what it shows stays")
    func twoMacs() throws {
        var book = try Book()
        var other = try ProjectPackage.open(book.file)
        _ = try other.restore(book.version, named: "On the other Mac", at: Self.start, ids: &book.ids)
        try other.save(options: Book.options())
        // This one still knows the file from before.
        book.package.removePictures([book.older])
        #expect(throws: PackageError.changedOnDisk) { try book.package.save(options: Book.options()) }
        try book.reopen()
        #expect(book.has(book.older) && book.package.project.count(of: book.older) == 1)
        book.package.removePictures([book.older])
        #expect(throws: PictureDoubt.isShown) { try book.package.save(options: Book.options()) }
    }

    @Test("A Mac that never heard of the removal keeps its writing, and the place says what happened")
    func lateMac() throws {
        var book = try Book()
        let late = book.package
        book.package.removePictures([book.older])
        try book.save()
        // The late Mac wrote on with the picture in the book, and now goes to the file as it is.
        var writing = late
        writing.project = late.project(in: book.version).project
        var fresh = try ProjectPackage.open(book.file)
        fresh.keepVersion(ofOpen: writing, named: "From the other Mac", at: Self.start, ids: &book.ids)
        try fresh.save(options: Book.options())
        let read = try ProjectPackage.open(book.file)
        #expect(read.notices == [] && read.versions().notices == [] && read.isRemoved(book.older))
        #expect(read.versions().versions.count == 2)
    }

    @Test("Writing that comes back from a journal brings back the picture it holds")
    func journalBringsItBack() throws {
        var book = try Book()
        let place = book.folder.file("Journal"), bytes = smallPicture(12)
        // A picture that was added, and the app was gone before it was saved.
        var writing = book.package, journal = try RecoveryJournal(folder: place)
        try journal.reset(to: writing)
        let name = try writing.addPicture(bytes, fileExtension: "png")
        let section = try #require(writing.project.sections[book.chapter])
        let block = TextBlock(header: BlockHeader(id: book.ids.make()), inlines: [.picture(Picture(id: book.ids.make(), asset: name))])
        try writing.project.setSection(ProjectSection(header: section.header, opening: section.opening + [block]))
        try journal.record(writing)
        // The same picture was in the file once and was removed.
        _ = try book.package.addPicture(bytes, fileExtension: "png")
        try book.package.save(options: Book.options())
        book.package.removePictures([name])
        try book.package.save(options: Book.options())
        #expect(!book.has(name) && book.package.isRemoved(name))

        var back: ProjectPackage
        switch try RecoveryJournal(folder: place).recover(for: try ProjectPackage.open(book.file)) {
        case .unsavedChanges(let package), .separateCopy(let package): back = package
        case .nothing: throw Interruption()
        }
        #expect(back.project.count(of: name) == 1 && !back.isRemoved(name))
        #expect(try back.picture(name) == bytes)
        let there = back.location ?? book.folder.file("Copy")
        try back.save(to: there, options: Book.options())
        let read = try ProjectPackage.open(there)
        #expect(try read.picture(name) == bytes)
        #expect(read.notices == [] && !read.isRemoved(name))
    }

    @Test("A copy somewhere else keeps every picture, and an entry nobody can read stays")
    func copies() throws {
        var book = try Book()
        let unused = try book.addUnused(), copy = book.folder.file("Copy")
        for day in stride(from: 5.0, through: 25, by: 5) { try book.save(day: day) }
        let odd = #"{"asset":"tide","removed":"soon"}"#
        let text = book.manifest.replacingOccurrences(of: "\"format\"", with: "\"removedPictures\": [\(odd)], \"format\"")
        try Data(text.utf8).write(to: book.file.appending(path: "manifest.json"))
        try book.reopen()
        try book.save(day: 26)
        #expect(book.manifest.filter { !$0.isWhitespace }.contains(odd))
        try book.package.save(to: copy, options: Book.options(day: 40))
        #expect(FileManager.default.fileExists(atPath: copy.appending(path: "assets/\(unused)").path))
    }

    @Test("A fingerprint is found only where it stands whole")
    func mentions() {
        let mark = String(repeating: "0a", count: 32)
        #expect(PictureMentions.find(in: Data("x\(mark).png".utf8)) == [mark])
        #expect(PictureMentions.find(in: Data(mark.utf8)) == [mark])
        #expect(PictureMentions.find(in: Data("0\(mark)".utf8)).isEmpty && PictureMentions.find(in: Data(mark.dropLast().utf8)).isEmpty)
        #expect(PictureMentions.find(in: Data()).isEmpty)
    }
}
