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
    /// There is a yes, and more goes than it was for.
    public var isAgain: Bool
    /// The author may remember that they said yes.
    var reason: Reason?

    enum Reason: Hashable, Sendable {
        /// They did, and the note of it is gone.
        case lostNote
        /// They did for another file of this book.
        case anotherFile
        /// They did before the app asked for these, and more text goes for them than was agreed.
        case more([Job])
    }

    public init(_ book: Book, to model: AddedModel, for jobs: [Job], _ amount: ReadingAmount, isAgain: Bool = false) {
        (self.book, self.model, self.jobs, self.amount, self.isAgain) = (book, model, jobs, amount, isAgain)
    }

    public var id: String { book.id + " " + model.service.address.description }
    var service: Service { model.service }

    /// It is about words the author selected, and no chapter goes.
    var isForWords: Bool { jobs == [.wording] }

    /// Before the first words the author asks about go to a service.
    init(words question: ModelQuestion, of book: Book, to model: AddedModel) {
        self.init(book, to: model, for: [.wording], ReadingAmount(chapters: 1, words: OnlineQuestion.words(in: question.text), questions: 1, tokens: question.tokensToRead))
    }

    var title: String { isForWords ? "Send these words to \(service.name)?" : isAgain ? "Go on sending “\(book.title)” to \(service.name)?" : "Send “\(book.title)” to \(service.name)?" }

    var why: String? {
        switch reason {
        case nil: nil
        case .lostNote: "You said yes to this before, but the note of it can’t be found on this Mac. So you are asked again."
        case .anotherFile: "You said yes to another file of this book. This one is a copy or an earlier version, or was changed outside the app, so it needs a yes of its own."
        case .more(let jobs): "You said yes before the app could look for \(Self.list(jobs.map(\.looksFor))). More text goes for that than you agreed to."
        }
    }

    var purpose: String {
        isForWords ? "\(model.name) would say what gets in the way in them, and how else you could put them."
            : "\(model.name) would look for \(Self.list(jobs.map(\.looksFor))), where plain rules miss something."
    }

    /// "Who and where is in the book, and who is what to whom"
    static func list(_ parts: [String]) -> String { parts.count < 2 ? parts.first ?? "" : parts.dropLast().joined(separator: ", ") + ", and " + parts.last! }

    var goes: String {
        if isForWords { return "What you selected, a few sentences around it, and the names in them. Each time only when you ask." }
        let chapters = "The text of \(book.counted(amount.chapters))"
        let start = jobs.contains(.facts) ? "\(chapters), with the names of the people and places in it."
            : jobs.contains(.ties) ? "\(chapters), with the names of the people in it." : "\(chapters)."
        return "\(start) Later only what you change, and only when you say so."
    }

    var stays: String { isForWords ? "The rest of the book, your notes, the title and your name are not sent." : "Your notes, the pinboard, the title and your name are not sent." }

    /// What the yes is for.
    var holds: String {
        let holds = isForWords ? "Your yes holds for help with wording in this book, at this service and on this Mac. Before whole chapters are read there, you are asked again."
            : "Your yes holds for this book and this service, on this Mac."
        return "\(holds) You can stop at any time, but what was sent can’t be called back."
    }

    /// Return doesn't press it, so it has to say what it does.
    var button: String { isForWords ? "Send and ask" : isAgain ? "Go on" : "Send and read" }

    var words: String { "About \(Self.about(amount.words)) words" }

    /// It is far more than the words are, so it says why. Most of it can go more than once, and instructions go with every question.
    var tokens: String {
        let paid = service.words?.payment ?? "\(service.name) may charge for them, and for the answers."
        if isForWords { return "With the app’s instructions, the model reads roughly \(Self.about(amount.tokens)) tokens, or pieces of words. \(paid)" }
        let times = jobs.reduce(0) { $0 + $1.times }, upTo = jobs.contains(.names) ? "up to " : ""
        let each = jobs.map { "\($0.times == 2 ? "twice" : "once") for \($0.shortName)" }
        let often = jobs == [.names] ? "The text goes up to twice, so that no name is missed. " : times < 2 ? ""
            : "The text goes \(upTo)\(["once", "twice", "three times", "four times"][min(times, 4) - 1]), \(each.dropLast().joined(separator: ", ")) and \(each.last!). "
        return "\(often)With the app’s instructions for each question, the model reads roughly \(Self.about(amount.tokens)) tokens, or pieces of words. \(paid) Reading stops by itself at twice as many words."
    }

    /// So that nobody takes a guess for a count.
    static func about(_ number: Int) -> String {
        let step = number < 1_000 ? 10 : number < 10_000 ? 100 : 1_000
        return (max((number + step / 2) / step, 1) * step).formatted()
    }

    /// What the service says it does with a text, in our words. What the author has to look at themselves comes first.
    var promise: (text: String, pages: [(words: String, page: URL)]) {
        guard let words = service.words else { return ("We don’t know what this service does with your text. Look on its site before you go on.", []) }
        let said = [words.toCheck, words.promise, "Looked up on \(words.lookedUp.formatted(date: .long, time: .omitted))."].compactMap(\.self).joined(separator: " ")
        let keys = words.toCheck == nil ? nil : service.keysPage.map { ("Open the page for keys", $0) }
        return (said, [keys, service.privacyPage.map { ("Read it on their site", $0) }].compactMap(\.self))
    }
}

extension Consent {
    /// The question once more, about what is left: twice the amount went, or the yes was taken back.
    /// - Parameter hadYes: it still stands, and only the amount is new.
    @MainActor public init?(again book: Book, to model: AddedModel, hadYes: Bool, _ left: ReadingAmounts?, _ models: Models) {
        guard let part = left.flatMap({ left in models.amounts(left).first { $0.model.service.address == model.service.address } }) else { return nil }
        self.init(book, to: part.model, for: part.jobs, part.amount, isAgain: hadYes)
        if !hadYes { reason = models.reason(book, model.service.address, for: part.jobs) }
    }

    /// One question of this book exactly as it would go to this service.
    @MainActor public func example(from reader: BookReader) async -> ModelQuestion? {
        let looking = Looking(model)
        // The ones about whole chapters have the most in them. While nobody knows who is there, there are none yet.
        for job in jobs.compactMap(\.reading).reversed() where looking.question == nil { await reader.showNextQuestion(to: looking.reading, for: job) }
        return looking.question
    }
}

/// Before reading starts: which services have no yes for this book yet, and what each would get.
extension Models {
    /// Everything that would go to a service, together.
    func amounts(_ waiting: ReadingAmounts) -> [(model: AddedModel, jobs: [Job], amount: ReadingAmount)] {
        var all: [(model: AddedModel, jobs: [Job], amount: ReadingAmount)] = []
        for job in Job.allCases {
            guard let amount = job.reading.flatMap({ waiting[$0] }), case .added(let id) = choices.doing(job), let model = choices.model(id) else { continue }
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
    var reading: ReadingModel { ReadingModel(SharedModel(self), for: Set(ReadingJob.allCases)) }
    func problem(in language: LanguageTag?) -> ModelProblem? { nil }
    func answer(_ question: ModelQuestion) async throws -> String {
        seen.withLock { $0 = question }
        throw ModelProblem.notAsked
    }
}
