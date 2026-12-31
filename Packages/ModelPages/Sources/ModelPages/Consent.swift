import AppleReading
import Foundation
import LanguageModels
import Observation
import OnlineModels
import ProjectModel
import StoryReading
import Synchronization

/// What the author is asked before a book goes to a service for the first time.
public struct Consent: Hashable, Sendable, Identifiable {
    public var book: Book
    public var model: AddedModel
    public var jobs: [Job]
    public var amount: ReadingAmount
    /// There was a yes, and twice as much went as it was for.
    public var isAgain: Bool
    /// The author may remember that they said yes.
    var reason: Reason?

    enum Reason: Hashable, Sendable {
        /// They did, and the note of it is gone.
        case lostNote
        /// They did for another file of this book.
        case anotherFile
    }

    public init(_ book: Book, to model: AddedModel, for jobs: [Job], _ amount: ReadingAmount, isAgain: Bool = false) {
        (self.book, self.model, self.jobs, self.amount, self.isAgain) = (book, model, jobs, amount, isAgain)
    }

    public var id: String { book.id + " " + model.service.address.description }
    var service: Service { model.service }

    var title: String { isAgain ? "Go on sending “\(book.title)” to \(service.name)?" : "Send “\(book.title)” to \(service.name)?" }

    var why: String? {
        switch reason {
        case nil: nil
        case .lostNote: "You said yes to this before, but the note of it can’t be found on this Mac. So you are asked again."
        case .anotherFile: "You said yes to another file of this book. This one is a copy or an earlier version, or was changed outside the app, so it needs a yes of its own."
        }
    }

    var purpose: String {
        let what = switch (jobs.contains(.names), jobs.contains(.ties)) {
        case (true, true): "who and where is in the book, and who is what to whom"
        case (true, false): "who and where is in the book"
        default: "who is what to whom"
        }
        return "\(model.name) would look for \(what), where plain rules miss something."
    }

    var goes: String {
        let chapters = "The text of \(book.counted(amount.chapters))"
        let start = jobs.contains(.ties) ? "\(chapters), with the names of the people in it." : "\(chapters)."
        return "\(start) Later only what you change, and only when you say so."
    }

    var words: String { "About \(Self.about(amount.words)) words" }

    /// It is far more than the words are, so it says why. Most chapters go more than once, and instructions go with every question.
    var tokens: String {
        let often = switch (jobs.contains(.names), jobs.contains(.ties)) {
        case (true, true): "Most of the text goes three times, twice for names and once for ties. "
        case (true, false): "Most of the text goes twice, so that no name is missed. "
        default: ""
        }
        return "\(often)With the app’s instructions for each question, the model reads roughly \(Self.about(amount.tokens)) tokens, or pieces of words. You pay \(service.name) for them, and for the answers. Reading stops by itself at twice as many words."
    }

    /// So that nobody takes a guess for a count.
    static func about(_ number: Int) -> String {
        let step = number < 1_000 ? 10 : number < 10_000 ? 100 : 1_000
        return (max((number + step / 2) / step, 1) * step).formatted()
    }

    /// When somebody last read the pages behind `privacyPage`. Whoever changes the words below changes this.
    private static let lookedUp = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 12))!

    /// What the service says it does with a text, in our words, from the page behind `privacyPage`.
    var promise: (text: String, page: URL?) {
        let said = switch service.address {
        case Service.known[0].address: "Doesn’t train on it unless you allow that. Deletes it within 30 days, with exceptions."
        case Service.known[1].address: "Doesn’t train on it unless you allow that. Keeps it for up to 30 days to look for misuse."
        default: ""
        }
        if said.isEmpty { return ("We don’t know what this service does with your text. Look on its site before you go on.", nil) }
        return ("\(said) Looked up on \(Self.lookedUp.formatted(date: .long, time: .omitted)).", service.privacyPage)
    }
}

extension Consent {
    /// The question once more, about what is left: twice the amount went, or the yes was taken back.
    /// - Parameter hadYes: it still stands, and only the amount is new.
    @MainActor public init?(again book: Book, to model: AddedModel, hadYes: Bool, _ left: ReadingAmounts?, _ models: Models) {
        guard let part = left.flatMap({ left in models.amounts(left).first { $0.model.service.address == model.service.address } }) else { return nil }
        self.init(book, to: part.model, for: part.jobs, part.amount, isAgain: hadYes)
        if !hadYes { reason = models.reason(book, model.service.address) }
    }

    /// One question of this book exactly as it would go to this service.
    @MainActor public func example(from reader: BookReader) async -> ModelQuestion? {
        let looking = Looking(model)
        await reader.showNextQuestion(to: looking.reading, aboutTies: jobs.contains(.ties))
        return looking.question
    }
}

/// Before reading starts: which services have no yes for this book yet, and what each would get.
extension Models {
    /// Everything that would go to a service, together.
    func amounts(_ waiting: ReadingAmounts) -> [(model: AddedModel, jobs: [Job], amount: ReadingAmount)] {
        var all: [(model: AddedModel, jobs: [Job], amount: ReadingAmount)] = []
        for (job, amount) in [(Job.names, waiting.names), (.ties, waiting.ties)] {
            guard let amount, case .added(let id) = choices.doing(job), let model = choices.model(id) else { continue }
            if let index = all.firstIndex(where: { $0.model.service.address == model.service.address }) {
                let before = all[index].amount
                all[index].jobs.append(job)
                all[index].amount = ReadingAmount(
                    chapters: max(before.chapters, amount.chapters), words: before.words + amount.words, questions: before.questions + amount.questions,
                    tokens: before.tokens + amount.tokens
                )
            } else { all.append((model, [job], amount)) }
        }
        return all
    }
}

/// Stands in for a model, and only writes down what it was asked. So the author sees one question exactly as it would go.
final class Looking: LanguageModel {
    private let seen = Mutex<ModelQuestion?>(nil)
    let card: ModelCard

    /// - Parameter model: the one that would be asked, because it decides how much goes at once.
    init(_ model: AddedModel) {
        let holds = model.card.holds
        card = holds.map { ModelCard(name: model.name, version: "looking", holds: $0) } ?? ModelCard(name: model.name, version: "looking")
    }

    var question: ModelQuestion? { seen.withLock { $0 } }
    var reading: ReadingModel { ReadingModel(SharedModel(self), asksForTies: true) }
    func problem(in language: LanguageTag?) -> ModelProblem? { nil }
    func answer(_ question: ModelQuestion) async throws -> String {
        seen.withLock { $0 = question }
        throw ModelProblem.notAsked
    }
}
