import AppleReading
import Foundation
import LanguageModels
import Observation
import OnlineClient
import OnlineModels
import StoryReading

/// All models of the app, and who does what. There is one of these for all open books, so that one model gets one question at
/// a time, and a key that stopped working is known everywhere at once.
@MainActor @Observable
public final class Models {
    /// What the author chose. Every change is kept at once.
    public private(set) var choices: ModelChoices
    /// What books are called that were sent somewhere, for the list in Settings. The helper knows them by identity only.
    private(set) var titles: [String: String]

    @ObservationIgnored let helper: any OnlineHelping
    @ObservationIgnored let keys: any KeyStore
    @ObservationIgnored public let state: OnlineState
    @ObservationIgnored private let apple: ReadingModel?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var lines: [AddedModel.ID: ModelLine] = [:]
    @ObservationIgnored private var observers: [(owner: () -> AnyObject?, tell: (Change) -> Void)] = []

    public enum Change: Sendable {
        /// Another model does a job.
        case choices
        /// Something that stood in the way may be gone, such as a key.
        case access
        /// A service stopped or answers again.
        case trouble
    }

    private enum Key { static let choices = "Models", titles = "ModelsSentBooks" }

    /// - Parameter apple: the model on this Mac.
    public init(helper: any OnlineHelping, keys: any KeyStore, apple: ReadingModel?, defaults: UserDefaults = .standard, state: OnlineState = OnlineState()) {
        (self.helper, self.keys, self.apple, self.defaults, self.state) = (helper, keys, apple, defaults, state)
        choices = defaults.data(forKey: Key.choices).flatMap { try? JSONDecoder().decode(ModelChoices.self, from: $0) } ?? ModelChoices()
        titles = defaults.dictionary(forKey: Key.titles) as? [String: String] ?? [:]
        state.observe { [weak self] in Task { @MainActor in self?.tell(.trouble) } }
    }

    /// Calls back after every change for as long as the owner lives.
    public func observe(_ owner: AnyObject, _ tell: @escaping (Change) -> Void) { observers.append(({ [weak owner] in owner }, tell)) }

    private func tell(_ change: Change) {
        observers.removeAll { $0.owner() == nil }
        for observer in observers { observer.tell(change) }
    }

    /// Whether the author has added any. Until then nobody sees that they could, except in Settings.
    public var hasAdded: Bool { !choices.added.isEmpty }

    var hasApple: Bool { apple != nil }

    // MARK: Choosing

    func change(_ body: (inout ModelChoices) -> Void) {
        var new = choices
        body(&new)
        guard new != choices else { return }
        choices = new
        if let data = try? JSONEncoder().encode(new) { defaults.set(data, forKey: Key.choices) }
        tell(.choices)
    }

    public func choose(_ choice: ModelChoice?, for job: Job) { change { $0.choose(choice, for: job) } }
    public func chooseForEverything(_ choice: ModelChoice) { change { $0.everything = choice } }

    /// Its key goes as well, unless another model needs it. False if the keychain kept it.
    @discardableResult public func remove(_ model: AddedModel) async -> Bool {
        change { $0.remove(model.id) }
        guard !choices.added.contains(where: { $0.service.address == model.service.address }) else { return true }
        do { try await keys.forget(model.service.address) } catch { return false }
        return true
    }

    /// The author did something about a service, so it is asked again.
    public func goOn(_ address: ServiceAddress) {
        state.goOn(address)
        tell(.access)
    }

    func remember(_ book: Book) {
        guard titles[book.id] != book.title else { return }
        titles[book.id] = book.title
        defaults.set(titles, forKey: Key.titles)
    }

    /// The name of a book the author renamed since. Books that were never sent aren't written down.
    public func isCalled(_ book: Book) { if titles[book.id] != nil { remember(book) } }

    // MARK: Reading

    /// Who reads this book now.
    public func readingModel(for book: String) -> ReadingModel { ReadingModel(names: part(.names, book), ties: part(.ties, book)) }

    private func part(_ job: Job, _ book: String) -> ReadingModel? {
        switch choices.doing(job) {
        case .apple: return apple
        case .nobody: return nil
        case .added(let id):
            guard let added = choices.model(id) else { return nil }
            let model = OnlineModel(added.card, at: added.service, for: Errand(book: book, job: job.rawValue), helper: helper, keys: keys, state: state)
            let line = lines[id] ?? ModelLine()
            lines[id] = line
            return ReadingModel(SharedModel(model, line: line), asksForTies: job == .ties, waitsForAuthor: true)
        }
    }

    /// Why an online model isn't asked for this book now, and what helps.
    public func trouble(in book: String) -> ModelTrouble? {
        for model in choices.working {
            guard let halt = state.halt(model.service.address, model: model.card.id, book: book) else { continue }
            return ModelTrouble(halt.problem, model, gaveUp: halt.until == nil)
        }
        return nil
    }
}

/// A book, as far as a model's page has to know it.
public struct Book: Hashable, Sendable {
    /// Its identity in the project.
    public var id: String
    public var title: String
    public init(id: String, title: String) { (self.id, self.title) = (id, title.isEmpty ? "Untitled" : title) }
}

/// Why nothing is asked, where the reading is.
public struct ModelTrouble: Hashable, Sendable {
    public var text: String
    public var steps: [OnlineProblem.Step]
    public var model: AddedModel
    /// There is a yes, and as much went as it was for.
    public var hasYes: Bool

    init(_ problem: OnlineProblem, _ model: AddedModel, gaveUp: Bool) {
        (text, steps) = problem.words(model.service, model: model.name, gaveUp: gaveUp)
        (self.model, hasYes) = (model, problem == .amountReached)
    }
}
