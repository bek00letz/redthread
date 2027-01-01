#if DEBUG
import AppKit
import InventedText
import LanguageModels
import ProjectFile
import ProjectModel
import ProjectSession
import WordFiles
import WordOpening
import os

/// Lets tests start the app with invented text and in a chosen look, away from the real projects.
/// Not in the app people get.
enum Rehearsal {
    private nonisolated static func value(_ key: String) -> String? { UserDefaults.standard.string(forKey: key) }

    /// A folder of its own inside the sandbox.
    nonisolated static var folderName: String? { value("RehearsalFolder").map { "Rehearsal/\($0)" } }

    /// Something a check can read when it fails. It never holds any of the text.
    static func note(_ line: String) { Logger(subsystem: "Rehearsal", category: "window").notice("\(line, privacy: .public)") }

    /// All the words of the book as the name of its window, for a test that wants to know that no letter went astray. A page
    /// shows only one chapter. The text is invented, and nobody else asks for this.
    static func tell(_ project: Project, to window: NSWindow?) {
        guard value("RehearsalBook") != nil else { return }
        window?.setAccessibilityIdentifier(project.outline.all.compactMap { project.sections[$0] }.map { "\($0.title)\n\($0.plainText)" }.joined(separator: "\n\n"))
    }

    /// How many seconds a side of the window takes to come, so that it can be looked at on its way.
    static var slowness: Double? { value("RehearsalSlowly").flatMap(Double.init) }

    /// Whether models can be added, from a service that is made up (`RehearsedService`).
    static var wantsModels: Bool { value("RehearsalModels") != nil }

    /// What helps with reading. Nobody, so that every Mac finds the same.
    static var model: SharedModel?

    /// Where printed pages go instead of a printer.
    static var printedPages: URL? { folderName == nil ? nil : Product.folders.root.appending(path: "Printed.pdf") }
    static func printed(_ file: URL) -> Message {
        Message(kind: .news, symbol: "printer", text: "Printed \(CGPDFDocument(file as CFURL)?.numberOfPages ?? 0) pages")
    }

    /// "1080x760"
    static var windowSize: NSSize? {
        guard let parts = value("RehearsalSize")?.split(separator: "x").compactMap({ Double($0) }), parts.count == 2 else { return nil }
        return NSSize(width: parts[0], height: parts[1])
    }

    /// What stands in for Pages, so that no rehearsal starts the real one. Only App/Checks/pages-trial.sh asks for that.
    static var pages: (any PagesApp)? {
        let way = value("RehearsalPages")
        return folderName == nil || way == "real" ? nil : PretendPages(way: way)
    }

    /// Hands over any document as if it were a Word file already, which is what the checks put in it.
    private nonisolated struct PretendPages: PagesApp {
        /// "missing", "refused", "silent", or nothing for one that does what it is asked.
        let way: String?

        func find() async -> URL? { way == "missing" ? nil : URL(filePath: "/") }
        func start(_ app: URL) async throws -> Bool { false }
        func needsPermission() async throws -> Bool { if way == "refused" { throw PagesFailure.notAllowed } else { false } }
        func askPermission() async throws {}
        func open(_ file: URL) async throws { if way == "silent" { try await Task.sleep(for: .seconds(600)) } }
        func words(of file: URL) async -> OriginalWords { OriginalWords(boxes: ["A lamp in every window."]) }
        func export(_ file: URL, to target: URL) async throws { try Data(contentsOf: file).write(to: target) }
        func close(_ file: URL) async {}
        func quitIfUnused() async {}
        @MainActor func show() { Rehearsal.note("Pages would come to the front") }
    }

    static func prepare() {
        // Before anything clears them away.
        if value("RehearsalTask") == "report" { say("copies \((try? FileManager.default.contentsOfDirectory(atPath: WordOpener.copies.path).count) ?? 0)") }
        if value("RehearsalStart") == "fresh", folderName != nil {
            try? FileManager.default.removeItem(at: Product.folders.root)
            // What was chosen in an earlier rehearsal as well, such as a hidden sidebar. This is a first launch.
            if let name = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: name) }
        }
        // What the Mac's other apps look for is none of a rehearsal's business, and the other way round.
        FindController.board = NSPasteboard(name: .init("Rehearsal"))
        FindController.board.clearContents()
        let appearance: NSAppearance.Name? = switch value("RehearsalLook") {
        case "light": .aqua
        case "dark": .darkAqua
        default: nil
        }
        // Control, Option, Command and a digit make the window that many hundred points wide. 0 stands for 1300, which holds
        // the sidebar and two pages.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.isSuperset(of: [.control, .option, .command]) else { return event }
            // With T, somebody puts the file in the Trash in Finder.
            if event.charactersIgnoringModifiers?.lowercased() == "t" {
                if let file = (event.window?.windowController?.document as? NSDocument)?.fileURL { try? FileManager.default.trashItem(at: file, resultingItemURL: nil) }
                return nil
            }
            guard let digit = event.charactersIgnoringModifiers.flatMap({ Double($0) }), let window = event.window
            else { return event }
            var frame = window.frame
            frame.size.width = max(window.minSize.width, digit == 0 ? 1300 : digit * 100)
            window.setFrame(frame, display: true)
            return nil
        }
        if let appearance { NSApp.appearance = NSAppearance(named: appearance) }
    }

    /// - Returns: true if this launch does not open the usual projects.
    static func start() -> Bool {
        if startLibrary() { return true }
        if let file = value("RehearsalFile"), let data = Data(base64Encoded: file) {
            // Opened like any file, by its address.
            let url = Product.folders.root.appending(path: value("RehearsalName") ?? "The Late Boat.docx")
            do {
                try FileManager.default.createDirectory(at: Product.folders.root, withIntermediateDirectories: true)
                try data.write(to: url)
            } catch { fatalError("The file can't be made: \(error)") }
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
            return true
        }
        if let sample = value("RehearsalSample") {
            do { try open(sample) } catch { fatalError("The sample can't be made: \(error)") }
            return true
        }
        switch value("RehearsalTask") {
        case "type": DispatchQueue.main.asyncAfter(deadline: .now() + 1) { typeForever() }
        case "report": DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { report() }
        default: break
        }
        return false
    }

    private static func open(_ sample: String) throws {
        var project: Project, pictures: [Data] = []
        switch sample {
        case "long": project = try InventedText.long(chapters: 6, wordsPerChapter: 20_000)
        case "no chapters":
            var ids = IdentityMaker()
            project = Project(id: ids.make())
        case "styles": project = try InventedText.styles()
        case "play": project = try InventedText.play()
        case "quotes": project = try InventedText.quotes()
        case "notes and pictures":
            let illustrated = try InventedText.notesAndPictures()
            (project, pictures) = (illustrated.project, illustrated.pictures)
        case "tides":
            let illustrated = try InventedText.tides()
            (project, pictures) = (illustrated.project, illustrated.pictures)
        case "cast": project = try InventedText.cast()
        case "narrator": project = try InventedText.castWithNarrator()
        case "labels": project = try InventedText.labelled()
        case "many chapters": project = try InventedText.manyChapters()
        case "nothing aside": project = try InventedText.novelWithNothingAside()
        default:
            project = try InventedText.novel()
            if sample == "long title", let id = section("The crossing", in: project) {
                try project.updateSection(id) { $0.title = InventedText.longTitle }
            }
        }
        var package = switch sample {
        case "versions": try InventedText.novelWithVersions()
        case "older pictures": try InventedText.bookWithOlderPictures()
        case "history", "long history": try InventedText.novelWithHistory()
        default: ProjectPackage(project: project)
        }
        if sample == "long history" { package.writing = InventedText.longHistory(in: package.project) }
        for data in pictures { _ = try package.addPicture(data, fileExtension: "png") }
        let url = try file(package, named: value("RehearsalName") ?? "The Salt Ferry", in: Product.folders.root)
        if sample == "away" { return leave(url) }
        if ["newer to come", "damaged and newer to come"].contains(sample) { try announce(url) }
        if sample == "damaged and newer to come", let id = section("Three bells for the door", in: package.project) {
            // Cut short, as by a bad drive.
            try Data("{".utf8).write(to: url.appending(path: "sections/\(id).json"))
        }
        show(url)
    }

    /// Somebody wrote in it with this app, on this Mac, and has not been back since.
    private static func leave(_ url: URL) {
        Task {
            do {
                let session = ProjectSession(try OpenedProject.open(url, folders: Product.folders))
                try InventedText.workAndLeave(session)
                session.saved(try session.file.write(await session.snapshot(), to: url, isNewPlace: false), isNamed: true)
                await session.close()
            } catch { fatalError("The sample can't be made: \(error)") }
            show(url)
        }
    }

    /// Another Mac wrote in a chapter and saved. Its list is here, and the chapter itself isn't yet.
    private static func announce(_ url: URL) throws {
        var package = try ProjectPackage.open(url), ids = IdentityMaker()
        guard let id = section("The crossing", in: package.project) else { return }
        let part = url.appending(path: "sections/\(id).json"), older = try Data(contentsOf: part)
        try package.project.type("Later: ", replacing: 0..<0, in: id, ids: &ids)
        try package.save()
        try older.write(to: part)
    }

    private static func show(_ url: URL) {
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error { fatalError("\(error)") }
        }
    }

    /// A real file, as the save panel leaves it, with its extension hidden.
    static func file(_ package: ProjectPackage, named name: String, in folder: URL) throws -> URL {
        var url = folder.appending(path: "\(name).\(Product.fileExtension)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var package = package, values = URLResourceValues()
        try package.save(to: url)
        values.hasHiddenExtension = true
        try url.setResourceValues(values)
        return url
    }

    private static func section(_ title: ExactString, in project: Project) -> SectionID? {
        project.sections.values.first { $0.title == title }?.id
    }

    // MARK: Writing until the app is killed

    /// Types numbered words with real key events, and says on standard output when each one was typed.
    private static func typeForever() {
        guard let window = NSApp.windows.first(where: { $0.windowController is ProjectWindowController }) else {
            fatalError("There is no window to type in")
        }
        var number = 0
        if value("RehearsalNamed") != nil, let document = NSDocumentController.shared.documents.first {
            let url = Product.folders.root.appending(path: "Named.\(Product.fileExtension)", directoryHint: .isDirectory)
            document.save(to: url, ofType: Product.projectType, for: .saveAsOperation) { error in
                if let error { fatalError("\(error)") }
            }
        }
        func key(_ character: Character) {
            let text = String(character)
            guard let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                isARepeat: false, keyCode: character == "\r" ? 36 : 0
            ) else { return }
            window.sendEvent(event)
        }
        Task {
            while true {
                number += 1
                for character in "w\(number)" { key(character) }
                key(number % 25 == 0 ? "\r" : " ")
                say("typed \(number) \(Date().timeIntervalSince1970)")
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
    }

    /// Says what came back, then stops.
    private static func report() {
        let documents = NSDocumentController.shared.documents.compactMap { $0 as? ProjectDocument }
        say("projects \(documents.count)")
        for document in documents {
            guard let project = document.session?.project else { continue }
            say("named \(document.fileURL != nil)")
            say("text " + project.outline.all.compactMap { project.sections[$0]?.plainText }
                .joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " "))
            if let arrival = Arrival.of(project.id, in: Product.folders) {
                say("report " + arrival.report.plainText.split(whereSeparator: \.isWhitespace).joined(separator: " "))
            }
        }
        say("done")
        exit(0)
    }

    private static func say(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }
}
#endif
