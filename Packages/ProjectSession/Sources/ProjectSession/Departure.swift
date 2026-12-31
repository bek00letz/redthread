import ProjectFile
import ProjectModel

/// Leaving the app, or one window. Nothing is closed, and nothing is said to be safe, before it is.
@MainActor
public enum Departure {
    /// An open project, and how it is saved.
    public struct Book {
        public let session: ProjectSession
        let save: () async throws -> Void

        public init(_ session: ProjectSession, save: @escaping () async throws -> Void) {
            self.session = session
            self.save = save
        }
    }

    /// Makes everything safe before the app quits. Nothing is closed, whatever happens. While this runs nothing can be
    /// written, so what is safe stays so until `close`.
    /// - Returns: the projects whose latest writing is only in memory. If there is any, the app has to stay, and all of
    ///   them are as they were.
    public static func prepare(_ books: [Book]) async -> [ProjectSession] {
        for book in books { book.session.hold(true) }
        for book in books {
            // The journal first, because it is quick and enough.
            await book.session.flush()
            await book.session.lookForFile()
            if book.session.needsSaving, !(book.session.isUnnamed && book.session.isBlank) { try? await book.save() }
            await book.session.flush()
        }
        let unsafe = books.map(\.session).filter { !$0.isSafe }
        if !unsafe.isEmpty { stay(books) }
        return unsafe
    }

    /// The app doesn't quit after all, so writing goes on.
    public static func stay(_ books: [Book]) { for book in books { book.session.hold(false) } }

    /// The second half of quitting, once `prepare` found nothing that could be lost.
    public static func close(_ books: [Book]) async {
        // Side by side, so many projects take no longer than the slowest.
        let closing = books.map { book in Task { _ = await book.session.close(isQuitting: true) } }
        for one in closing { await one.value }
    }

    /// Whether a window may close now. The latest writing has to be in the file or in the journal, unless the author
    /// has just said that they do not want it.
    public static func mayClose(_ session: ProjectSession, isUnwanted: Bool) async -> Bool {
        if isUnwanted { return true }
        session.finishComposing()
        await session.flush()
        await session.lookForFile()
        return session.isSafe
    }
}
