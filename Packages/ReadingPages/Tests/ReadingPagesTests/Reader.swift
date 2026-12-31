import AppKit
import InventedText
import PrintedPages
import ProjectEditor
import ProjectFile
import ProjectModel
import ProjectSession
import Testing
@testable import ReadingPages

/// An open book and somebody who reads it, without a window. Every word is invented.
@MainActor
final class Reader {
    let session: ProjectSession, page: ReadingController
    var wrote: [BookPlace] = [], left = 0, turns = 0
    /// Where the author was writing.
    var caret: WritingPlace?
    private let folder: URL

    init(size: CGSize = CGSize(width: 960, height: 728), dark: Bool = false, _ make: (inout Project, inout IdentityMaker) throws -> Void) throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "reading-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var fresh = IdentityMaker()
        session = ProjectSession(try OpenedProject.new(folders: WorkFolders(root: folder, fileExtension: "project"), language: "en", ids: &fresh))
        page = ReadingController(session)
        try session.change("Sample") { project, ids in
            try make(&project, &ids)
            return nil
        }
        page.whereTheyWrote = { [weak self] in self?.caret }
        page.onWrite = { [weak self] in self?.wrote.append($0) }
        page.onLeave = { [weak self] in self?.left += 1 }
        page.onTurn = { [weak self] in self?.turns += 1 }
        page.onChoose = { [weak self] choice in
            _ = try? self?.session.change("Pages for printing") { project, _ in
                choice.save(in: &project)
                return nil
            }
        }
        page.view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        resize(size)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func resize(_ size: CGSize) {
        page.view.frame = CGRect(origin: .zero, size: size)
        page.view.layoutSubtreeIfNeeded()
        page.open.layout()
    }

    var project: Project { session.project }
    var sections: [SectionID] { project.outline.all }

    func until(_ isTrue: () -> Bool) async {
        for _ in 0..<2000 where !isTrue() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    /// Opens the pages and waits until they are there.
    func come() async {
        page.appear()
        await until { !page.typesetting.isBusy }
    }

    var place: String {
        page.strip.layout()
        return page.strip.place.words
    }

    func press(_ key: NSEvent.SpecialKey?, _ letters: String? = nil, _ held: NSEvent.ModifierFlags = [], code: UInt16 = 0) {
        let words = letters ?? key.map { String(Character($0.unicodeScalar)) } ?? ""
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: held, timestamp: 0, windowNumber: 0, context: nil,
            characters: words, charactersIgnoringModifiers: words, isARepeat: false, keyCode: code
        )!
        page.placeForKeyboard?.keyDown(with: event)
    }

    var undoCount: Int { session.history.past.count - 1 }

    func write(_ words: String) throws { _ = try add(words, to: sections[0]) }

    /// A paragraph at the end of a chapter.
    func add(_ words: String, to id: SectionID) throws -> BlockID {
        let section = project.sections[id]!
        var made: BlockID!
        try session.change("Typing") { project, ids in
            made = ids.make()
            let last = section.scenes.last!, more = ProjectScene(header: last.header, blocks: last.blocks + [TextBlock(id: made, text: ExactString(words))])
            try project.setSection(ProjectSection(header: section.header, scenes: section.scenes.dropLast() + [more]))
            return nil
        }
        return made
    }
}

enum Invented {
    static let sentences = [
        "The ferry left the salt road an hour before the tide turned, and nobody stood on the pier to see it go.",
        "She counted the lamps along the breakwater twice, because the first time there had been one too many.",
        "“You could have sent a letter,” he said, and put the kettle back where it had been.",
        "Rain came in from the north and stayed, as guests do who have nowhere else to be.",
        "Under the stairs there was a box of keys that fitted nothing in the house any more.",
        "He had the look of a man who has been forgiven too early and knows it.",
    ]

    /// Chapters of paragraphs made of these sentences, the same each time.
    static func fill(_ project: inout Project, _ ids: inout IdentityMaker, chapters: Int, words: Int) throws {
        var turn = 0
        for number in 1...chapters {
            let id = try project.addSection(role: .chapter, title: ExactString("Crossing \(number)"), in: .body, ids: &ids)
            var scenes: [[TextBlock]] = [[]], count = 0
            while count < words {
                let text = (0..<(2 + turn % 4)).map { sentences[(turn * 5 + $0 * 7) % sentences.count] }.joined(separator: " ")
                turn += 1
                count += text.split(separator: " ").count
                if turn % 11 == 0 { scenes.append([]) }
                scenes[scenes.count - 1].append(TextBlock(id: ids.make(), text: ExactString(text)))
            }
            try project.setSection(ProjectSection(
                header: project.sections[id]!.header, scenes: scenes.filter { !$0.isEmpty }.map { ProjectScene(id: ids.make(), blocks: $0) }
            ))
        }
    }
}

extension ReadingController {
    func turnToFirst(_ section: SectionID) { #expect(turn(to: section)) }
}

extension OpenBookView {
    var spokenWords: [String] { (accessibilityChildren() as? [SpokenPage] ?? []).compactMap { $0.accessibilityValue() as? String } }
}
