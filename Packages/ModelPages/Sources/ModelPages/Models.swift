import AppleReading
import Foundation
import LanguageModels
import Observation
import OnlineClient
import OnlineModels
import ProjectModel
import ProjectSession
import StoryReading

/// All models of the app, and who does what. There is one of these for all open books, so that one model gets one question at
/// a time, and a key that stopped working is known everywhere at once.
@MainActor @Observable
public final class Models {
    /// What the author chose. Every change is kept at once.
    public private(set) var choices: ModelChoices
    /// The books the author said yes to, for the list in Settings. The helper knows them by identity only.
    private(set) var books: [Book.ID: KnownBook]

    @ObservationIgnored let helper: any OnlineHelping
    @ObservationIgnored let keys: any KeyStore
    @ObservationIgnored public let state: OnlineState
    @ObservationIgnored private let apple: SharedModel?
    @ObservationIgnored let programs: Programs?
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

    /// What there is to choose a model for. Help with wording stands there once the app shows it somewhere.
    @ObservationIgnored let jobs: [Job]

    private enum Key { static let choices = "Models", books = "ModelsBooks" }

    /// - Parameter apple: the model that comes with macOS.
    /// - Parameter programs: others on this Mac. Nil if nobody is to look for them.
    /// - Parameter offersWording: whether the author can ask for help with wording anywhere.
    public init(
        helper: any OnlineHelping, keys: any KeyStore, apple: SharedModel?, programs: Programs? = nil, defaults: UserDefaults = .standard, state: OnlineState = OnlineState(),
        offersWording: Bool = false
    ) {
        jobs = offersWording ? Job.allCases : Job.reading
        (self.helper, self.keys, self.apple, self.programs, self.defaults, self.state) = (helper, keys, apple, programs, defaults, state)
        choices = defaults.data(forKey: Key.choices).flatMap { try? JSONDecoder().decode(ModelChoices.self, from: $0) } ?? ModelChoices()
        books = defaults.data(forKey: Key.books).flatMap { try? JSONDecoder().decode([Book.ID: KnownBook].self, from: $0) } ?? [:]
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

    /// What couldn't be taken away with a model.
    struct Leftovers: OptionSet {
        let rawValue: Int
        static let key = Leftovers(rawValue: 1), yeses = Leftovers(rawValue: 2)
    }

    /// Its key and every yes for its service go as well, unless another model needs them.
    @discardableResult func remove(_ model: AddedModel) async -> Leftovers {
        change { $0.remove(model.id) }
        let address = model.service.address
        guard !choices.added.contains(where: { $0.service.address == address }) else { return [] }
        var left: Leftovers = []
        // A program on this Mac has none, and the keychain is left alone.
        if model.service.program == nil { do { try await keys.forget(address) } catch { left.insert(.key) } }
        if await !takeBack(nil, address) { left.insert(.yeses) }
        return left
    }

    /// No more of a book goes to a service, or of any book. False if that couldn't be noted.
    func takeBack(_ book: Book.ID?, _ address: ServiceAddress) async -> Bool {
        guard (try? await helper.send(.takeBack(book: book, address))) == .done else { return false }
        changeBooks { books in for id in books.keys where book == nil || id == book {
            books[id]?.yeses.remove(address)
            books[id]?.jobs?[address] = nil
            books[id]?.wording?.remove(address)
        } }
        return true
    }

    /// The author did something about a service, so it is asked again.
    public func goOn(_ address: ServiceAddress) {
        state.goOn(address)
        tell(.access)
    }

    /// The author wants the program open that has their model. It is asked again once it had time to start.
    public func open(_ service: Service) async {
        // One that isn't an app, such as Ollama from the command line, the author opens themselves. Then it is asked at once.
        if let programs, let program = service.program, await programs.open(program) { try? await Task.sleep(for: programs.start) }
        goOn(service.address)
    }

    // MARK: Books

    /// The yes itself stands with the helper. This only knows that there was one, so that the author can be told if it got lost.
    /// - Parameter jobs: what they know that it is for.
    func remember(_ book: Book, _ address: ServiceAddress, for jobs: [Job]) {
        changeBooks { books in
            var known = books[book.id] ?? KnownBook(title: book.title, form: book.form.name.string, yeses: [])
            (known.title, known.form) = (book.title, book.form.name.string)
            let reading = jobs.compactMap(\.reading)
            if !reading.isEmpty {
                known.jobs = (known.jobs ?? [:]).merging([address: known.agreed(address).union(reading)]) { $1 }
                known.yeses.insert(address)
            }
            if jobs.contains(.wording) { known.wording = (known.wording ?? []).union([address]) }
            books[book.id] = known
        }
    }

    /// Jobs that came after the yes. It said what the text goes for, so the author is told.
    func new(_ jobs: [Job], _ book: Book, _ address: ServiceAddress) -> [Job] {
        let known = books[book.id], agreed = known?.agreed(address) ?? KnownBook.first
        return jobs.filter { job in job.reading.map { !agreed.contains($0) } ?? (known?.wording?.contains(address) != true) }
    }

    /// The name of a book the author renamed since. Books that were never sent aren't written down.
    public func isCalled(_ book: Book) { changeBooks { if $0[book.id] != nil { ($0[book.id]!.title, $0[book.id]!.form) = (book.title, book.form.name.string) } } }

    private func changeBooks(_ body: (inout [Book.ID: KnownBook]) -> Void) {
        var new = books
        body(&new)
        guard new != books else { return }
        books = new
        if let data = try? JSONEncoder().encode(new) { defaults.set(data, forKey: Key.books) }
    }

    /// Why the author is asked about a book they may remember a yes for.
    func reason(_ book: Book, _ address: ServiceAddress, for jobs: [Job]) -> Consent.Reason? {
        // One for a few words is nothing they would remember where chapters go.
        func had(_ known: KnownBook) -> Bool { known.yeses.contains(address) || jobs == [.wording] && known.wording?.contains(address) == true }
        if let known = books[book.id], had(known) { return .lostNote }
        return books.contains { $0.key != book.id && Book.project($0.key) == Book.project(book.id) && had($0.value) } ? .anotherFile : nil
    }

    // MARK: Reading

    /// Who reads this book now.
    /// - Parameter book: its identity, asked before every question. An open book can become another one, such as by "Save as".
    public func readingModel(for book: @escaping @Sendable () -> Book.ID) -> ReadingModel {
        ReadingModel(Dictionary(uniqueKeysWithValues: ReadingJob.allCases.compactMap { job in
            guard let job = Job(rawValue: job.rawValue), let reading = job.reading, let (model, added) = doing(job, book) else { return nil }
            return (reading, ReadingModel(model, for: [reading], waitsForAuthor: added.map { !$0.isOnThisMac } ?? false, extraTime: added?.extraTime ?? .zero))
        }))
    }

    /// Who does a job, and the model the author added for that. Every job of one model waits in the same line.
    func doing(_ job: Job, _ book: @escaping @Sendable () -> Book.ID) -> (SharedModel, AddedModel?)? {
        switch choices.doing(job) {
        case .apple: return apple.map { ($0, nil) }
        case .nobody: return nil
        case .added(let id):
            guard let added = choices.model(id) else { return nil }
            let model = OnlineModel(added.card, at: added.service, for: job.rawValue, of: book, helper: helper, keys: keys, state: state, isForAuthor: job.reading == nil)
            let line = lines[id] ?? ModelLine()
            lines[id] = line
            return (SharedModel(model, line: line), added)
        }
    }

    /// Why an online model isn't asked for this book now, and what helps.
    public func trouble(in book: String) -> ModelTrouble? {
        for model in choices.reading {
            guard let halt = state.halt(model.service.address, model: model.card.id, book: book) else { continue }
            return ModelTrouble(halt.problem, model, gaveUp: halt.until == nil)
        }
        return nil
    }
}

/// A book, as far as a model's page has to know it.
public struct Book: Hashable, Sendable {
    public typealias ID = String
    /// Which file of which project it is (`BookFile`). A yes is for this one, and a copy asks for its own.
    public var id: ID
    public var title: String
    /// Decides whether it is made of chapters, acts or something else.
    public var form: FormID
    public init(id: ID, title: String, form: FormID = .novel) { (self.id, self.title, self.form) = (id, title.isEmpty ? "Untitled" : title, form) }

    /// The part of the identity that all files of a project share.
    static func project(_ id: ID) -> Substring { id.prefix { $0 != " " } }

    /// "41 chapters"
    func counted(_ count: Int) -> String { SectionNames.counted(count, ProjectForm.named(form).usualSection.role) }
}

/// What the app keeps of a book the author said yes to.
struct KnownBook: Codable, Equatable {
    var title: String
    var form: String
    var yeses: Set<ServiceAddress>
    /// What each yes was for, as the author was told. Nil in notes of builds that had only the first two.
    var jobs: [ServiceAddress: Set<ReadingJob>]?
    /// Where they were told that words they ask about go. Apart from the others, because a build that doesn't know it couldn't read them.
    var wording: Set<ServiceAddress>?

    var hasYes: Bool { !yeses.isEmpty || wording?.isEmpty == false }

    static let first: Set<ReadingJob> = [.names, .ties]
    /// Nobody had to be told of these two apart, and one yes was for both.
    func agreed(_ address: ServiceAddress) -> Set<ReadingJob> { Self.first.union(yeses.contains(address) ? jobs?[address] ?? [] : []) }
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
