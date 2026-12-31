import AppKit
import EBook
import PagePrinting
import PrintedPages
import ProjectFile
import ProjectModel
import ProjectSession
import UniformTypeIdentifiers

/// A book on its way into a file or to a printer. The author writes on meanwhile, and hears of it only if it takes
/// longer than a moment.
@MainActor final class PageWork {
    enum Kind { case laying, saving(BookFile), printing }
    enum BookFile {
        case pdf, eBook

        /// In the middle of a sentence, after "a" or "the".
        var name: String {
            switch self {
            case .pdf: "PDF"
            case .eBook: "e-book"
            }
        }
    }

    let kind: Kind, name: String
    fileprivate(set) var isSlow = false
    fileprivate let stop: () -> Void

    fileprivate init(_ kind: Kind, _ name: String, stop: @escaping () -> Void) { (self.kind, self.name, self.stop) = (kind, name, stop) }

    var message: Message { .pagesUnderWay(kind, name) }
    /// The File menu has this while there is something to stop, also when the bar above the page has gone.
    var stopTitle: String {
        switch kind {
        case .laying, .printing: "Stop printing"
        case .saving(let file): "Stop making the \(file.name)"
        }
    }
}

extension ProjectSession {
    /// Which pages the author wants. The next time it is the same, for paper, PDFs and reading alike.
    func remember(_ choice: PageChoice) {
        guard isEditable, project.pages == nil || PageChoice(project) != choice else { return }
        _ = try? change("Pages for printing") { project, _ in
            choice.save(in: &project)
            return nil
        }
    }
}

/// Printing a project, and saving it as a PDF or an e-book.
extension ProjectWindowController {
    /// One at a time.
    var canMakePages: Bool { isWriting && pageWork == nil }

    @objc func exportPDF(_ sender: Any?) { beforePages("Export") { $0.choosePDF(on: $1) } }
    @objc func exportEBook(_ sender: Any?) { beforePages("Export") { $0.chooseEBook(on: $1) } }
    @objc func printPages(_ sender: Any?) { beforePages("Print") { $0.preparePrinting(on: $1) } }
    @objc func stopPages(_ sender: Any?) { pageWork?.stop() }

    private func beforePages(_ verb: String, _ work: @escaping (ProjectWindowController, NSWindow) -> Void) {
        guard let window, window.attachedSheet == nil, canMakePages else { return }
        split.editor?.finishTyping()
        split.afterHoles(verb) { [weak self] in
            if let self { work(self, window) }
        }
    }

    private func begin(_ kind: PageWork.Kind, _ name: String, stop: @escaping () -> Void) -> PageWork {
        let work = PageWork(kind, name, stop: stop)
        pageWork = work
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard pageWork === work else { return }
            work.isSlow = true
            tell(work.message)
        }
        return work
    }

    /// - Parameter result: what there is to say about it, until the author puts it away or makes pages again.
    private func end(_ work: PageWork, _ result: Message? = nil) {
        guard pageWork === work else { return }
        pageWork = nil
        tell(result)
    }

    private func tell(_ message: Message?) {
        pageMessage = message
        renew(message)
    }

    // MARK: A PDF

    private func choosePDF(on window: NSWindow) {
        let panel = NSSavePanel(), form = PageChoiceView(PageChoice(session.project), .saving)
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = window.title
        panel.prompt = "Export"
        panel.message = "Save the book as a PDF. Your project stays as it is."
        panel.accessoryView = form
        panel.isExtensionHidden = false
        panel.beginSheetModal(for: window) { [weak self] answer in
            guard answer == .OK, let url = panel.url else { return }
            self?.session.remember(form.choice)
            self?.makePDF(at: url, form.choice)
        }
    }

    private func makePDF(at url: URL, _ choice: PageChoice) {
        save(.pdf, at: url) { package in
            let pages = try await PageMaker.shared.pages(of: package.project, design: choice.design, pictures: package.picture)
            try await PageMaker.shared.write(pages, to: url)
            return pages.report
        }
    }

    // MARK: An e-book

    /// There is nothing to choose: its look belongs to whoever reads it.
    private func chooseEBook(on window: NSWindow) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.epub]
        panel.nameFieldStringValue = window.title
        panel.prompt = "Export"
        panel.message = "Save the book as an e-book. Your project stays as it is."
        panel.isExtensionHidden = false
        panel.beginSheetModal(for: window) { [weak self] answer in
            guard answer == .OK, let url = panel.url else { return }
            self?.save(.eBook, at: url) { try await PageMaker.shared.writeEBook(of: $0.project, pictures: $0.picture, to: url) }
        }
    }

    // MARK: Files

    /// - Parameter make: writes the file and says what is missing in it.
    private func save(_ file: PageWork.BookFile, at url: URL, _ make: @escaping @Sendable (ProjectPackage) async throws -> PageReport) {
        let name = url.deletingPathExtension().lastPathComponent, session = session
        let making = Task { try await make(session.snapshot()).losses }
        let work = begin(.saving(file), name) { making.cancel() }
        Task {
            switch await making.result {
            case .success(let losses?): end(work, .savedWithLosses(name, file.name, losses, url))
            case .success(nil):
                end(work)
                say(.exported(name, file.name, url))
            case .failure(is CancellationError): end(work)
            // Not a window over the page: the author may be writing again.
            case .failure(let error): end(work, .notExported(MessageError(saving: error, name: name)))
            }
        }
    }

    // MARK: Paper

    /// The pages are there before macOS's window is, so that it has something to show at once.
    private func preparePrinting(on window: NSWindow) {
        let session = session, name = window.title
        let making = Task {
            let package = await session.snapshot()
            return try await BookPrinting(package.project, pictures: package.picture)
        }
        let work = begin(.laying, name) { making.cancel() }
        Task {
            let made = try? await making.value
            end(work)
            guard let made, !making.isCancelled, isWriting, window.isVisible, window.attachedSheet == nil else { return }
            var sending: PageWork?
            made.onStart = {
                if sending == nil { sending = self.begin(.printing, name) { made.stop() } }
            }
            var file: URL?
            #if DEBUG
            // No rehearsal ever shows the print window or reaches a printer.
            file = Rehearsal.printedPages
            #endif
            let isDone = await made.print(on: window, into: file)
            // It holds the book, with everything in it.
            made.onStart = {}
            if let sending { end(sending) }
            if isDone { session.remember(made.choice) }
            #if DEBUG
            if let file { say(Rehearsal.printed(file)) }
            #endif
        }
    }
}
