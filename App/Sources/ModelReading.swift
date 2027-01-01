import AppKit
import ModelPages
import OnlineModels
import ProjectEditor
import ProjectModel
import ProjectSession
import StoryCards
import StoryReading
import SwiftUI

/// Who reads this book, where the reading is: the strip above the list of people, and the sheets it leads to. Whoever never
/// added a model has none of it.
final class ModelReading {
    let models = OnlineParts.models
    private let session: ProjectSession
    /// Nil in a project that can only be looked at.
    private let reader: BookReader?
    /// Shows a sheet over the book.
    var present: (NSViewController) -> Void = { _ in }
    /// The panel is to come up to date.
    var onChange: () -> Void = {}
    private weak var sheet: NSViewController?

    init(_ session: ProjectSession) {
        self.session = session
        reader = session.isEditable ? BookReader(session, model: Self.model(of: session, models)) : nil
        models.observe(self) { [weak self] in self?.modelsChanged($0) }
    }

    /// The reader is made with the right models from the start, so it is made here.
    var bookReader: BookReader? { reader }
    /// The file and not the project: a yes is for the one the author saw, and a copy of it asks for its own.
    private var book: Book { Book(id: session.bookFile.id, title: session.project.title.string, form: session.project.form) }
    private static func model(of session: ProjectSession, _ models: Models) -> ReadingModel { models.readingModel(for: { [file = session.bookFile] in file.id }) }

    private func modelsChanged(_ change: Models.Change) {
        switch change {
        case .choices: reader?.use(Self.model(of: session, models))
        case .access: reader?.tryAgain()
        case .trouble: break
        }
        onChange()
    }

    // MARK: What the panel shows

    var namesBy: ReadingWords.NamesBy {
        switch models.choices.doing(.names) {
        case .apple: .theMac
        case .nobody: .nobody
        case .added: .another
        }
    }

    /// Nil if there is nothing to say about models, which is how it is until one is added.
    var strip: ModelStrip.Content? {
        guard let reader, models.hasAdded else { return nil }
        models.isCalled(book)
        return ModelStrip.Content(models, book, reader.waitingForAuthor)
    }

    func fill(_ view: ModelStripView, _ content: ModelStrip.Content, scale: CGFloat) {
        view.show(content, book, models, scale: scale) { [weak self] in self?.pressed($0) }
    }

    // MARK: What the author does there

    private func pressed(_ press: ModelStrip.Press) {
        session.attention.turned()
        switch press {
        case .read(let outcome): go(on: outcome)
        case .goOn(let model): models.goOn(model.service.address)
        case .open(let model): Task { await models.open(model.service) }
        case .settings: AppDelegate.shared?.showModels()
        case .anotherKey(let model):
            show { [models] close in AddModelPage(Adding(models, newKeyFor: model, onDone: close)) }
        case .askAgain(let model, let hadYes):
            Task {
                guard let left = await reader?.leftForAuthor(), let consent = Consent(again: book, to: model, hadYes: hadYes, left, models) else {
                    // Nothing is left to read there, so nothing is in the way either.
                    return models.goOn(model.service.address)
                }
                ask(consent, left)
            }
        }
    }

    private func go(on outcome: ReadOutcome) {
        switch outcome {
        case .read: reader?.readNow()
        case .ask(let consent): if let waiting = reader?.waitingForAuthor { ask(consent, waiting) }
        // The strip says what it is and what helps.
        case .problem: break
        }
        onChange()
    }

    private func ask(_ consent: Consent, _ waiting: ReadingAmounts) {
        guard let reader else { return }
        show { [models] close in
            ConsentPage(consent, waiting, models, example: { await consent.example(from: reader) }, onDone: { [weak self] outcome in
                close()
                // They said yes to this file, so it has to be known again the next time it is opened.
                self?.session.bookFile.keep()
                // With two services there are two questions, one after the other.
                self?.go(on: outcome)
            }, onCancel: close)
        }
    }

    private func show(_ page: (@escaping () -> Void) -> some View) {
        if let sheet { sheet.presentingViewController?.dismiss(sheet) }
        var close: () -> Void = {}
        let new = PageSheet(page { close() })
        close = { [weak new] in new.map { $0.presentingViewController?.dismiss($0) } }
        sheet = new
        present(new)
    }
}

/// A page about models over a window, with the author's text size.
final class PageSheet: NSHostingController<AnyView> {
    init(_ page: some View) {
        super.init(rootView: AnyView(page.modifier(ModelPageSize())))
        sizingOptions = .preferredContentSize
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// The pages about models know neither the app's text size nor the screen.
struct ModelPageSize: ViewModifier {
    func body(content: Content) -> some View {
        content
            .environment(\.wordScale, (AppDelegate.shared?.textSize ?? PageLook.usualSize) / PageLook.usualSize)
            // A sheet hangs below the title bar, and the Dock and some air are below it.
            .environment(\.mostHeight, max(((NSApp.mainWindow?.screen ?? .main)?.visibleFrame.height ?? 800) - 140, 360))
    }
}
