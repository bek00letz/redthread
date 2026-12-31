import Foundation
import WordFiles

/// What Pages can be asked. `PagesLink` has the real one, and tests a stand-in.
///
/// Documents are named by their file. One that isn't open is never touched, so nothing here can reach a document of the
/// author's own.
public protocol PagesApp: Sendable {
    /// Where the newest Pages on this Mac is.
    func find() async -> URL?
    /// Has it run, out of sight. Returns at once, and what is asked next waits until it is there.
    /// - Returns: true if it had to be started.
    func start(_ app: URL) async throws -> Bool
    /// Whether macOS will ask the author before anything can be asked of Pages. It does that only once.
    func needsPermission() async throws -> Bool
    /// Has macOS ask, and returns once the author has said yes.
    func askPermission() async throws
    func open(_ file: URL) async throws
    func words(of file: URL) async -> OriginalWords
    func export(_ file: URL, to target: URL) async throws
    /// Closes it without saving. Does nothing if it isn't open.
    func close(_ file: URL) async
    /// Quits it, unless there are documents in it or it is in front.
    func quitIfUnused() async
    /// Brings it to the front, for when it has a question.
    @MainActor func show()
}

/// Has Pages make a Word copy of a document, and leaves nothing behind: no copy on the disk, no document open in Pages, and
/// no Pages running that didn't run before.
///
/// Pages works on a copy of the document. So the document is never changed, and one the author has open in Pages stays
/// exactly as it is.
public actor PagesDesk {
    /// Where it is, for whoever waits.
    public enum Stage: Hashable, Sendable {
        case fetching, asking, working
        /// Pages has been silent for so long that it may be showing something.
        case silent

        public func words(for name: String) -> String {
            switch self {
            case .fetching: "Getting \(name) from iCloud…"
            case .asking: "Waiting until you allow Pages…"
            case .working: "Pages is handing over \(name)…"
            case .silent: "Pages may be waiting for an answer from you…"
            }
        }
    }

    /// The Word file Pages made, and what it says is in the document.
    public struct Copy: Sendable {
        public let word: Data
        public let original: OriginalWords

        public init(word: Data, original: OriginalWords) {
            self.word = word
            self.original = original
        }
    }

    private let pages: any PagesApp
    private let folder: URL
    private let app: String
    private let fetching: Fetching
    /// How many copies are being made or tidied up after.
    private var uses = 0
    private var number = 0
    /// It was started here, so it is quit here.
    private var isOurs = false
    private var quitting: Task<Void, Never>?

    /// - Parameters:
    ///   - folder: only for this. Whatever is in it is deleted.
    ///   - app: what this app is called. The copies carry it, in case somebody sees one in Pages.
    public init(_ pages: any PagesApp, folder: URL, app: String) { self.init(pages, folder: folder, app: app, fetching: Fetching()) }

    init(_ pages: any PagesApp, folder: URL, app: String, fetching: Fetching) {
        self.pages = pages
        self.folder = folder
        self.app = app
        self.fetching = fetching
    }

    /// What was left when the app was stopped in the middle. Only for the moment it starts.
    public nonisolated func clearLeftovers() { try? FileManager.default.removeItem(at: folder) }

    /// Returns once nothing is left: no copy, and no Pages that was started here.
    public func untilTidy() async {
        while uses > 0 || quitting != nil {
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
        }
    }

    /// Whoever cancels need not wait for the answer. Pages may be in the middle of something, and is tidied up after later.
    public func copy(of file: URL, _ tell: @escaping @Sendable (Stage) -> Void = { _ in }) async throws -> Copy {
        // Nothing is fetched or asked for in vain.
        guard let app = await pages.find() else { throw PagesFailure.notInstalled }
        uses += 1
        number += 1
        let place = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let mine = place.appending(path: Self.name(for: file, app: self.app, number)), word = place.appending(path: "Copy.docx")
        var isAsked = false
        let result: Result<Copy, any Error>
        do {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            try await fetching.copy(file, to: mine) { tell(.fetching) }
            try Task.checkCancellation()
            // Pages would ask for the password in a window nobody sees.
            if PagesFile.isLocked(mine) { throw PagesFailure.locked }
            tell(.working)
            // It would be gone in the middle of the next question.
            await quitting?.value
            isAsked = true
            result = .success(try await ask(app, for: mine, as: word, tell))
        } catch {
            result = .failure(error)
        }
        // A task of its own: the author need not wait for it, and it happens also when they have changed their mind.
        Task { [isAsked] in await tidy(place, isAsked ? mine : nil) }
        do { return try result.get() } catch {
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            throw PagesFailure(error)
        }
    }

    private func ask(_ app: URL, for mine: URL, as word: URL, _ tell: @Sendable (Stage) -> Void) async throws -> Copy {
        if try await pages.start(app) { isOurs = true }
        if try await pages.needsPermission() {
            tell(.asking)
            try await pages.askPermission()
            tell(.working)
        }
        try Task.checkCancellation()
        try await pages.open(mine)
        try Task.checkCancellation()
        let original = await pages.words(of: mine)
        try Task.checkCancellation()
        do { try await pages.export(mine, to: word) } catch PagesFailure.notExported {
            // Pages may only write where it was given a file. So there is one, for it to replace.
            try Task.checkCancellation()
            try Data().write(to: word)
            try await pages.export(mine, to: word)
        }
        guard let data = try? Data(contentsOf: word), !data.isEmpty else { throw PagesFailure.notExported }
        return Copy(word: data, original: original)
    }

    private func tidy(_ place: URL, _ asked: URL?) async {
        if let asked { await pages.close(asked) }
        try? FileManager.default.removeItem(at: place)
        uses -= 1
        guard uses == 0, isOurs else { return }
        isOurs = false
        let pages = pages, quitting = Task { await pages.quitIfUnused() }
        self.quitting = quitting
        await quitting.value
        self.quitting = nil
    }

    /// "The Late Boat (for Name 2).pages". No document of the author's own is called that, and no other copy.
    static func name(for file: URL, app: String, _ number: Int) -> String {
        var name = file.deletingPathExtension().lastPathComponent
        // The disk takes 255 bytes.
        while name.utf8.count > 160 { name.removeLast() }
        return "\(name) (for \(app) \(number)).\(PagesFile.ending)"
    }
}
