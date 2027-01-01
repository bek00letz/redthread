import Foundation
import LanguageModels
import Observation
import OnlineModels
import ProjectModel
import ProjectSession
import Wording

/// Help with words the author selected, from their click to the version they take. Whoever shows it only draws `state`.
///
/// Nothing here begins by itself, and `ask` is only called where the author chose it. So this is the one place that lets a few
/// more words go to a service that has a yes (Tools/PackageChecks/one_place.py).
@MainActor @Observable
public final class WordingHelp {
    public enum State: Sendable {
        /// These words get no help, and nothing was asked.
        case unsuited(SelectedWords.Unsuited)
        /// Nobody does it: none is chosen, or the one that is can't be asked on this Mac.
        case noModel(String)
        /// The question before words of this book go there for the first time.
        case needsYes(Consent)
        /// The author said yes to sending the book, before they ever asked about words. They are told once.
        case isNew(AddedModel)
        case asking(by: String)
        case nothingWrong(by: String)
        /// What gets in the way, and at least one version.
        case help(String, [WordingVersion], by: String)
        /// It said something, and none of its versions kept to the words. Poor ones aren't shown.
        case tooWeak(String, by: String)
        /// - Parameter model: the one the steps are about. Nil for Apple's.
        case problem(String, [OnlineProblem.Step], model: AddedModel?)
        /// The words were changed meanwhile, so an answer about them is about something else.
        case changed
    }

    public private(set) var state: State? { didSet { onState() } }
    /// For whoever has to do more than draw it.
    @ObservationIgnored public var onState: () -> Void = {}
    /// What it is about, also while the author clicks elsewhere.
    public private(set) var words: SelectedWords?
    /// The version the author looked at last. It stays their place among them while their own words are shown.
    public private(set) var chosen: Int?
    /// Whether that version stands on the page. If not, their own words do.
    public private(set) var isOnPage = false
    /// Puts a version in its place on the page, or the author's own words there again, only to look at.
    /// - Returns: false if the page can't, because its words are others by now.
    @ObservationIgnored public var onShow: (TriedWords, _ isAsItWas: Bool) -> Bool = { _, _ in true }
    /// The help is over, and the page is to have the author's own words.
    @ObservationIgnored public var onClose: () -> Void = {}
    /// A version is part of the book now, and the cursor goes there.
    @ObservationIgnored public var onTaken: (ProjectSession.Place?) -> Void = { _ in }
    @ObservationIgnored private var isTaking = false
    private var asked = ModelChoice.nobody
    @ObservationIgnored private let models: Models
    @ObservationIgnored private let session: ProjectSession
    /// Every way people and places of the book are written.
    @ObservationIgnored private let names: () -> Set<String>
    @ObservationIgnored private var place: ProjectSession.Place?
    @ObservationIgnored private var work: Task<Void, Never>?

    public init(_ models: Models, _ session: ProjectSession, names: @escaping () -> Set<String>) {
        (self.models, self.session, self.names) = (models, session, names)
        session.observe(self) { [weak self] _ in self?.projectDidChange() }
    }

    isolated deinit { work?.cancel() }

    /// The file and not the project, as for reading.
    private var book: Book { Book(id: session.bookFile.id, title: session.project.title.string, form: session.project.form) }

    // MARK: What the author does

    /// The author asks about what they selected.
    public func ask(about range: Range<Int>, in section: SectionID) {
        work?.cancel()
        (words, chosen, isOnPage) = (nil, nil, false)
        place = ProjectSession.Place(section: section, range: range)
        do { words = try SelectedWords(range, in: section, of: session.project, names: names()) } catch {
            state = .unsuited(error as? SelectedWords.Unsuited ?? .nothing)
            return
        }
        begin(knowsIt: false)
    }

    /// Once more, after a problem, or after the line that says where the words go.
    public func goOn() { begin(knowsIt: true) }

    /// The same words once more, by whoever does it now. Somebody new says first where the words go.
    public func askAgain() { begin(knowsIt: false) }

    /// The author chose somebody else for it since they asked, in Settings for example.
    public var hasAnotherModel: Bool { ![asked, .nobody].contains(models.choices.doing(.wording)) }

    /// What the page with the question says when it is done. The yes itself was noted there.
    public func answered(_ outcome: ReadOutcome) {
        // There is more to say yes to by now than they were shown.
        if case .ask(let consent) = outcome { return state = .needsYes(consent) }
        // They said yes to this file, so it has to be known again the next time it is opened.
        if case .read = outcome { session.bookFile.keep() }
        begin(knowsIt: true)
    }

    /// Exactly what goes, for whoever wants to see it before they say yes.
    public var question: ModelQuestion? { words.map { WordingAsker.question(about: $0) } }

    // MARK: Looking and taking

    /// None unless there is something to choose.
    public var versions: [WordingVersion] { if case .help(_, let versions, _) = state { versions } else { [] } }

    /// Shows a version on the page. The one that stands there already makes way for the author's own words, so the same click or
    /// key goes back and forth between both.
    public func choose(_ index: Int) {
        guard versions.indices.contains(index) else { return }
        show(index, isAsItWas: chosen == index && isOnPage)
    }

    /// With the arrow keys: from the author's own words through the versions, and back.
    public func step(_ step: Int) {
        let now = isOnPage || chosen != nil ? chosen ?? -1 : -1, next = now + step
        if next < 0 { return asItWas() }
        if versions.indices.contains(next) { show(next, isAsItWas: false) }
    }

    /// The author's own words, or from them the version they looked at last.
    public func flip() { if let chosen { choose(chosen) } else { choose(0) } }

    private func asItWas() {
        guard let chosen else { return }
        if isOnPage { show(chosen, isAsItWas: true) }
        // Before the first one, so that the next step down leads to it.
        self.chosen = nil
    }

    private func show(_ index: Int, isAsItWas: Bool) {
        guard let tried = versions[index].tried(in: session.project), onShow(tried, isAsItWas) else { return state = .changed }
        (chosen, isOnPage) = (index, !isAsItWas)
    }

    /// The page has the author's own words again, because they went on with it. What they were offered stays.
    public func pageWentOn() { (chosen, isOnPage) = (nil, false) }

    /// Puts the version that stands on the page into the book. What the author can't see there can't be taken.
    public func use() { if isOnPage, let chosen, versions.indices.contains(chosen) { take(versions[chosen]) } }

    /// Puts a version in the place of the words, as one change.
    /// - Returns: false if the words read otherwise by now. Then nothing is changed, and `state` says it.
    @discardableResult
    public func take(_ version: WordingVersion) -> Bool {
        let after: ProjectSession.Place?
        isTaking = true
        defer { isTaking = false }
        do { after = try session.take(version, at: place) } catch {
            state = .changed
            return false
        }
        onTaken(after)
        close()
        return true
    }

    /// The author looked, and goes on writing. A question that is under way is given up.
    public func close() {
        work?.cancel()
        let wasOpen = state != nil
        (work, state, words, place, chosen, isOnPage) = (nil, nil, nil, nil, nil, false)
        if wasOpen { onClose() }
    }

    private func projectDidChange() {
        guard !isTaking, state != nil, let words, !words.isStill(in: session.project) else { return }
        work?.cancel()
        (state, chosen, isOnPage) = (.changed, nil, false)
    }

    // MARK: Asking

    private func begin(knowsIt: Bool) {
        work?.cancel()
        (chosen, isOnPage) = (nil, false)
        guard let words else { return }
        guard words.isStill(in: session.project) else { return state = .changed }
        asked = models.choices.doing(.wording)
        guard let (shared, added) = models.doing(.wording, { [file = session.bookFile] in file.id }) else {
            return state = .noModel("Help with wording needs a model. It can run on this Mac, or online with a key of your own.")
        }
        let name = added?.name ?? models.choices.name(.apple)
        if added == nil, let problem = shared.model.problem(in: words.language) { return state = Self.without(problem, words.language) }
        state = .asking(by: name)
        work = Task { [weak self] in
            let state: State?
            do {
                // Nothing leaves this Mac without a yes, and a model here needs none.
                if let self, let added, !added.isOnThisMac, let stop = try await self.stop(added, knowsIt: knowsIt) { state = stop } else {
                    let asker = WordingAsker(shared.model), limit = Self.limit(added)
                    state = Self.shown(try await shared.line.turn(.author, within: limit) { try await asker.ask(about: words) }, by: name)
                }
            } catch { state = self?.stopped(by: error, name, added, words.language) }
            // Whoever closed it or asked about something else has no use for it.
            guard let self, !Task.isCancelled, let state else { return }
            self.state = words.isStill(in: self.session.project) ? state : .changed
        }
    }

    /// What has to be said before words go to a service, or nil if they may go.
    private func stop(_ added: AddedModel, knowsIt: Bool) async throws -> State? {
        guard let question else { return .changed }
        let book = book, address = added.service.address
        switch try await models.helper.send(.yeses(book: book.id)) {
        case .yeses(let yeses, _):
            guard yeses.contains(where: { $0.address == address && $0.holds(for: Job.wording.rawValue) }) else {
                return .needsYes(consent(question, added))
            }
        case .problem(let problem): throw problem
        default: throw OnlineProblem.noHelper
        }
        if !knowsIt, !models.new([.wording], book, address).isEmpty { return .isNew(added) }
        switch try await models.helper.send(.alsoThese(book: book.id, address, words: OnlineQuestion.words(in: question.text))) {
        case .done: models.remember(book, address, for: [.wording])
        case .problem(let problem): throw problem
        default: throw OnlineProblem.noHelper
        }
        return nil
    }

    private func consent(_ question: ModelQuestion, _ added: AddedModel) -> Consent {
        var consent = Consent(words: question, of: book, to: added)
        consent.reason = models.reason(book, added.service.address, for: [.wording])
        return consent
    }

    /// The author waits for it. Online the connection has its own limit.
    private static func limit(_ added: AddedModel?) -> Duration? {
        added.map { $0.service.program == nil ? nil : .seconds(60) + $0.extraTime } ?? .seconds(60)
    }

    // MARK: What it says

    private static func shown(_ answer: WordingAnswer, by name: String) -> State {
        switch answer {
        case .nothingWrong: .nothingWrong(by: name)
        case .help(let remark, let versions): versions.isEmpty ? .tooWeak(remark, by: name) : .help(remark, versions, by: name)
        }
    }

    private func stopped(by error: any Error, _ name: String, _ added: AddedModel?, _ language: LanguageTag) -> State? {
        if let problem = error as? OnlineProblem, let added {
            // It was taken back while the question stood in line.
            if problem == .noYes, let question { return .needsYes(consent(question, added)) }
            let words = problem.words(added.service, model: added.name, isAsked: true)
            return .problem(words.text, words.steps, model: added)
        }
        let problem = ModelProblem(error)
        if problem == .notAsked { return nil }
        if added == nil, problem.isWithoutModel || problem == .unsupportedLanguage { return Self.without(problem, language) }
        let text = switch problem {
        case .refused: "\(name) wouldn’t help with these words."
        case .tooSlow: "\(name) took too long."
        case .tooLong: "This is more than \(name) can take at once."
        case .unreadable: "\(name) gave an answer the app can’t use."
        default: "\(name) didn’t answer."
        }
        return .problem(text, [.goOn, .anotherModel], model: added)
    }

    /// Why Apple's model can't be asked.
    private static func without(_ problem: ModelProblem, _ language: LanguageTag) -> State {
        switch problem {
        case .switchedOff: .noModel("Apple’s model is switched off. You can turn on Apple Intelligence in System Settings, or choose another model.")
        case .downloading: .noModel("macOS is still fetching Apple’s model. Try again later, or choose another model.")
        case .unsupportedLanguage: .noModel("Apple’s model doesn’t know \(Locale.current.localizedString(forIdentifier: language.description) ?? "this language"). Another model may.")
        case .notThisMac, .noModel: .noModel("Apple’s model doesn’t run on this Mac. Another model can help, here or online.")
        default: .problem("Apple’s model can’t be asked just now.", [.goOn, .anotherModel], model: nil)
        }
    }
}
