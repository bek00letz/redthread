import Foundation
import InventedText
@testable import ProjectFile
import ProjectModel
import Testing
@testable import ProjectSession

/// Months in the life of a book, at random: writing, saving, saves that are killed at any step, full disks, renames,
/// another Mac whose files arrive one by one and in any order, files that can't be read for a while, copies made in
/// the Finder, refused quits and closed windows.
///
/// After every launch each word that was safe has to be where the author can open it: in the book it was written in,
/// or in a project without a name that came from that book. Never in the other copy, and never nowhere.
/// More of them: BOOK_LIVES=<number>, and BOOK_LIFE=<seed> for one with its log.
@Suite("A book's life") @MainActor
struct BookLifeTests {
    private nonisolated static let setting = ProcessInfo.processInfo.environment
    nonisolated static var seeds: [UInt64] {
        if let one = setting["BOOK_LIFE"].flatMap({ UInt64($0) }) { return [one] }
        return Array(0..<(setting["BOOK_LIVES"].flatMap { UInt64($0) } ?? 24))
    }

    // One after the other, so that the tests beside them get their turn on the main thread.
    @Test("Everything that was safe stays within reach, in the right book", .serialized, arguments: seeds)
    func life(_ seed: UInt64) async throws {
        let life = try BookLife(seed)
        for _ in 0..<45 { try await life.step() }
        try await life.end()
        if Self.setting["BOOK_LIFE"] != nil { print(life.log.joined(separator: "\n")) }
    }
}

@MainActor
private final class BookLife {
    private struct Stop: Error {}
    private let seed: UInt64, desk: Desk
    private var dice: InventedText.Dice
    private var folders: WorkFolders { desk.folders }
    private(set) var log: [String] = []
    /// Two files can be one book: a copy made in the Finder.
    private var files: [URL]
    private var open: [Int: ProjectSession] = [:]
    /// What is only in memory so far, and what is on a disk, for each book.
    private var loose: [Int: Set<String>] = [:], safe: [Int: Set<String>] = [:]
    /// Files of the other Mac that have not arrived.
    private var onTheWay: [Int: [(path: String, from: URL?)]] = [:]
    private var hidden: [URL] = []
    private var number = 0

    init(_ seed: UInt64) throws {
        self.seed = seed
        dice = InventedText.Dice(seed &* 7919 &+ 3)
        desk = try Desk()
        files = [try desk.save(InventedText.novel(), as: "Novel")]
        if seed % 2 == 1 {
            files.append(desk.file("Novel copy"))
            try FileManager.default.copyItem(at: files[0], to: files[1])
        }
    }

    private func word(_ book: Int) -> String {
        number += 1
        return "Q\(number)B\(book)Q"
    }

    private func wrote(_ book: Int, _ what: String) { log.append("\(what) \(book)") }

    private func makeSafe(_ book: Int) {
        safe[book, default: []].formUnion(loose[book] ?? [])
        loose[book] = []
    }

    func step() async throws {
        let book = Int.random(in: 0..<files.count, using: &dice), url = files[book]
        switch Int.random(in: 0..<27, using: &dice) {
        case 0..<6:
            guard let session = open[book], session.isEditable, let chapter = session.chapters.randomElement(using: &dice) else { return }
            let new = word(book)
            try session.type(" " + new, in: chapter)
            loose[book, default: []].insert(new)
            wrote(book, "type \(new) in \(chapter)")
        case 6, 7:
            guard let session = open[book] else { return }
            await session.flush()
            if session.isSafe { makeSafe(book) }
            wrote(book, "flush, safe \(session.isSafe)")
        case 8, 9:
            guard let session = open[book], session.isEditable else { return }
            await save(session, book, to: url)
        case 10:
            try await killWhileSaving(book)
        case 11:
            kill("killed")
        case 12, 13:
            guard let session = open[book] else { return }
            // Quitting saves first, and only closes what is safe.
            if session.isEditable { await save(session, book, to: url) }
            await session.flush()
            guard session.isSafe else { return wrote(book, "quit refused") }
            makeSafe(book)
            await session.close(isQuitting: Bool.random(using: &dice))
            open[book] = nil
            wrote(book, "closed")
        case 14: try elsewhere(book)
        case 15, 16: arrive(book, all: false)
        case 17:
            let new = desk.file("Name \(number)")
            number += 1
            guard (try? FileManager.default.moveItem(at: url, to: new)) != nil else { return }
            files[book] = new
            // The Finder doesn't always say so at once.
            if let session = open[book] { session.fileMoved(to: new) }
            wrote(book, "renamed to \(new.lastPathComponent)")
        case 18:
            // Something keeps a file from being read for a while.
            guard let path = (FileManager.default.subpaths(atPath: url.path) ?? []).filter({ $0.hasPrefix("sections/") }).randomElement(using: &dice)
            else { return }
            hide(url.appending(path: path))
            wrote(book, "can't read \(path)")
        case 19:
            let journal = folders.journals.appending(path: "\(desk.journals.randomElement(using: &dice) ?? "none")/journal")
            hide(journal)
            log.append("can't read \(journal.path.suffix(50))")
        case 20:
            // No room for a moment: nothing can be written among the app's own files.
            block()
            if let session = open[book] {
                await session.flush()
                if session.isSafe { makeSafe(book) }
            } else {
                openBook(book)
            }
            unblock()
            wrote(book, "no room")
        case 21, 22, 23:
            // The document notices that the file changed, however much of it is there.
            guard let session = open[book], let fresh = try? ProjectPackage.open(url) else { return }
            let isShown = session.reload(fresh)
            wrote(book, "read again \(isShown), \(session.package.notices.count { $0.kind == .stillOnItsWay }) on their way")
        default:
            if open[book] == nil { openBook(book) }
        }
    }

    private func openBook(_ book: Int) {
        do {
            open[book] = try desk.open(files[book])
            wrote(book, "opened: \(short(open[book]!.recovery))")
        } catch {
            wrote(book, "can't be opened: \(error)")
        }
    }

    private func short(_ recovery: OpenedProject.Recovery) -> String {
        switch recovery {
        case .nothing: "nothing"
        case .broughtBack: "brought back"
        case .keptApart(let id): "kept apart \(id)"
        }
    }

    private func save(_ session: ProjectSession, _ book: Int, to url: URL) async {
        do {
            try await session.save(to: url)
            makeSafe(book)
            wrote(book, "saved")
        } catch {
            wrote(book, "not saved: \(error)")
        }
    }

    private func killWhileSaving(_ book: Int) async throws {
        guard let session = open[book], session.isEditable else { return }
        var copy = await session.snapshot(), left = Int.random(in: 0..<40, using: &dice)
        if session.isSafe { makeSafe(book) }
        var options = SaveOptions(safeFolder: folders.arriving)
        options.usesSwap = Bool.random(using: &dice)
        var last = "none"
        do {
            try copy.save(options: options) { step in
                last = "\(step)"
                left -= 1
                if left < 0 { throw Stop() }
            }
        } catch {
            last += ", \(error)"
        }
        wrote(book, "stopped at \(last)")
        kill("and killed")
    }

    private func kill(_ how: String) {
        desk.letGo()
        open = [:]
        loose = [:]
        log.append(how)
    }

    /// Another Mac opens the book as it is there, writes in it and saves. Its files then arrive here one by one.
    private func elsewhere(_ book: Int) throws {
        arrive(book, all: true)
        reveal()
        let there = desk.url.appending(path: "Other Mac \(number)", directoryHint: .isDirectory)
        guard FileManager.default.fileExists(atPath: files[book].path) else { return }
        try FileManager.default.copyItem(at: files[book], to: there)
        guard var other = try? ProjectPackage.open(there), other.access == .editable else { return }
        let new = word(book)
        var ids = IdentityMaker()
        guard let chapter = other.project.outline.all.filter({ (other.project.sections[$0]?.length ?? 0) > 20 }).randomElement(using: &dice)
        else { return }
        try other.project.type(new + " ", replacing: 0..<0, in: chapter, ids: &ids)
        if Bool.random(using: &dice) {
            let added = try other.project.addSection(role: .chapter, ids: &ids), also = word(book)
            try other.project.type("A new chapter there, with \(also).", replacing: 0..<0, in: added, ids: &ids)
        }
        try other.save()
        let theirs = Set(FileManager.default.subpaths(atPath: there.path) ?? []), ours = Set(FileManager.default.subpaths(atPath: files[book].path) ?? [])
        func data(_ url: URL) -> Data? { try? Data(contentsOf: url) }
        onTheWay[book] = theirs.union(ours).sorted().compactMap { path in
            let from = there.appending(path: path)
            if (try? from.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { return nil }
            if data(from) == data(files[book].appending(path: path)) { return nil }
            return (path, theirs.contains(path) ? from : nil)
        }.shuffled(using: &dice)
        wrote(book, "elsewhere \(new) in \(chapter)")
    }

    /// iCloud puts one file, or all that are left, where it belongs. If the file here was saved meanwhile it makes no
    /// mixture of the two: the later save wins, and the other one never comes.
    private func arrive(_ book: Int, all: Bool) {
        guard var waiting = onTheWay[book], !waiting.isEmpty else { return }
        reveal()
        for _ in 0..<(all ? waiting.count : 1) {
            let (path, from) = waiting.removeFirst(), to = files[book].appending(path: path)
            let words = [from, to].map { url in url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "" }.map(tokens)
            // What the other Mac replaces it had read, and what this one wrote since is not iCloud's to keep.
            let lost = words[1].subtracting(words[0])
            if !lost.isEmpty {
                waiting = []
                wrote(book, "the rest never comes")
                break
            }
            try? FileManager.default.removeItem(at: to)
            if let from {
                try? FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? FileManager.default.copyItem(at: from, to: to)
                safe[book, default: []].formUnion(words[0])
            }
            wrote(book, "arrived \(path)")
        }
        onTheWay[book] = waiting
    }

    private func tokens(_ text: String) -> Set<String> { Set(text.matches(of: /Q\d+B\d+Q/).map { String($0.output) }) }

    private func hide(_ url: URL) {
        try? FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        hidden.append(url)
    }

    private func reveal() {
        hidden = []
        // A save may have carried the file somewhere else in the package.
        for path in FileManager.default.subpaths(atPath: desk.url.path) ?? [] {
            let url = desk.url.appending(path: path)
            let mode = (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions]) as? Int
            if mode == 0 { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path) }
        }
    }

    private var places: [URL] {
        [folders.drafts, folders.journals] + desk.journals.map { folders.journals.appending(path: $0) }
    }
    private func block() { for url in places { try? FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: url.path) } }
    private func unblock() { for url in places { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path) } }

    /// The last launch: everything can be read again, and the author opens all there is.
    func end() async throws {
        for (book, session) in open {
            await session.flush()
            if session.isSafe { makeSafe(book) }
        }
        kill("the last launch")
        reveal()
        for book in files.indices { arrive(book, all: true) }
        var texts: [Int: String] = [:], apart = ""
        for (book, url) in files.enumerated() {
            let session = try #require(try? desk.open(url), "\(url.lastPathComponent) can't be opened, seed \(seed)")
            texts[book] = session.wholeText
            // Going on writes over whatever is written over.
            if session.isEditable {
                try session.type(" on")
                do { try await session.save(to: url) } catch { Issue.record("The last save failed: \(error), seed \(seed)") }
                #expect(try tokens(ProjectSession(OpenedProject.open(url, folders: folders)).wholeText) == tokens(texts[book]!))
            }
        }
        for id in folders.unnamedProjects() {
            do {
                if let opened = try OpenedProject.openUnnamed(id, folders: folders) { apart += ProjectSession(opened).wholeText }
            } catch { Issue.record("\(id) can't be opened: \(error), seed \(seed)") }
        }
        let away = tokens(apart)
        for book in files.indices {
            let here = tokens(texts[book] ?? ""), lost = (safe[book] ?? []).subtracting(here).subtracting(away)
            if !lost.isEmpty {
                let stranded = lost.sorted().map { "\($0): \(desk.files(with: $0).map { String($0.suffix(70)) })" }
                Issue.record("Out of reach, book \(book), seed \(seed): \(stranded)\n\(log.joined(separator: "\n"))")
            }
            let strange = here.filter { !$0.hasSuffix("B\(book)Q") }
            #expect(strange.isEmpty, "In the wrong book \(book), seed \(seed)")
        }
    }
}
