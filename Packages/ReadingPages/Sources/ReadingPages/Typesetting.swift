import Foundation
import PrintedPages
import ProjectModel
import ProjectSession

/// The pages of a project for the screen. It lays them out in the background, and keeps them for as long as they are what the
/// project says, so that whoever comes back finds them at once.
@MainActor
final class Typesetting {
    private let session: ProjectSession
    private var made: (book: PrintedPages, source: BookSource)?
    private var laying: (source: BookSource, design: PageDesign, work: Task<Void, Never>)?

    init(_ session: ProjectSession) { self.session = session }
    deinit { laying?.work.cancel() }

    var isBusy: Bool { laying != nil }
    var isKept: Bool { made != nil }

    /// The pages as they should be now, if they are there.
    func ready(_ design: PageDesign) -> PrintedPages? {
        guard let made, made.book.design == design, made.source == BookSource(session.project) else { return nil }
        return made.book
    }

    /// Lays them out, unless that is going on already.
    func make(_ design: PageDesign, _ done: @escaping (Result<PrintedPages, any Error>) -> Void) {
        let source = BookSource(session.project)
        if let laying, laying.source == source, laying.design == design { return }
        stop()
        laying = (source, design, Task { [session] in
            do {
                let package = await session.snapshot()
                try Task.checkCancellation()
                let book = try await PageMaker.shared.pages(of: package.project, design: design, pictures: package.picture)
                try Task.checkCancellation()
                laying = nil
                forget()
                made = (book, BookSource(package.project))
                done(.success(book))
            } catch {
                // Somebody else is at it by now, or nobody wants it any more.
                if Task.isCancelled { return }
                laying = nil
                done(.failure(error))
            }
        })
    }

    func stop() {
        laying?.work.cancel()
        laying = nil
    }

    /// The project changed. Pages that nobody looks at and that are no longer right only take room.
    func forgetIfChanged() {
        if let made, made.source != BookSource(session.project) { forget() }
    }

    /// A long book has a million pieces, and letting go of them takes a moment, which must not be the author's next letter.
    func forget() {
        guard let old = made else { return }
        made = nil
        Self.letGo(old.book)
    }

    static func letGo(_ book: PrintedPages, _ ink: PageInk? = nil) {
        Task.detached(priority: .utility) {
            await ink?.close()
            withExtendedLifetime(book) {}
        }
    }
}
