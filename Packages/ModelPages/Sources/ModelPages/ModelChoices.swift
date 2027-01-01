import Foundation
import OnlineModels
import StoryReading

/// Something a model does for the author. Only what the app really asks a model is here, so nobody chooses for nothing.
public enum Job: String, CaseIterable, Hashable, Sendable {
    case names, ties, facts
    /// Help with words the author selected. Nothing is asked before they ask.
    case wording

    /// The same where the reading is. Nil for what the author asks for themselves.
    public var reading: ReadingJob? { ReadingJob(rawValue: rawValue) }
    public static let reading = allCases.filter { $0.reading != nil }

    public var name: String {
        switch self {
        case .names: "Names"
        case .ties: "Ties between people"
        case .facts: "Facts about people and places"
        case .wording: "Help with wording"
        }
    }
    /// "Names by Apple’s model, ties and facts by plain rules"
    var shortName: String { rawValue }
    var needs: String {
        switch self {
        case .names: "Who and where, a few paragraphs at a time"
        case .ties: "Who is what to whom, chapter by chapter"
        case .facts: "What the text says about them, chapter by chapter"
        case .wording: "Words you select, only when you ask"
        }
    }
    /// "It would look for …"
    var looksFor: String {
        switch self {
        case .names: "who and where is in the book"
        case .ties: "who is what to whom"
        case .facts: "what the text says about people and places"
        case .wording: "what gets in the way in words you select"
        }
    }
    /// How often the same words may go for it. A name that was missed is looked for once more.
    var times: Int { self == .names ? 2 : 1 }
    /// The one on this Mac was measured, and is poor at reading chapters. Each mistake would be a question the author has to answer.
    /// With wording nobody is asked anything, and what breaks a rule isn't shown.
    var canBeApples: Bool { self == .names || self == .wording }
}

/// A model the author added.
public struct AddedModel: Codable, Hashable, Identifiable, Sendable {
    public var service: Service
    public var card: OnlineCard
    /// What the try-out showed: it can say what is in a page, and copies its words. Without that it isn't asked about those.
    public var isGoodForChapters: Bool

    public init(_ card: OnlineCard, at service: Service, isGoodForChapters: Bool = true) { (self.card, self.service, self.isGoodForChapters) = (card, service, isGoodForChapters) }

    /// Ties were the first thing that was asked about whole chapters, and files on people's Macs say it that way.
    private enum CodingKeys: String, CodingKey { case service, card, isGoodForChapters = "isGoodForTies" }

    func isGood(for job: Job) -> Bool { job == .names || job == .wording || isGoodForChapters }

    public var id: String { "\(service.address)#\(card.id)" }
    public var name: String { card.title }

    /// Nothing leaves this Mac when it reads, so it reads by itself, as Apple's does, and needs no yes.
    public var isOnThisMac: Bool { service.program != nil && card.place == .thisMac }
    /// One on this Mac may have to be loaded first, and is slower.
    var extraTime: Duration { service.program != nil && card.mayBeHere ? .seconds(120) : .zero }
    /// "On this Mac, Ollama"
    var whereabouts: String {
        let place = switch service.program == nil ? .online : card.place {
        case .thisMac: "On this Mac"
        case .thisMacOrAnother: "On this Mac or another of yours"
        case .online, nil: "Online"
        }
        return "\(place), \(service.name)"
    }
}

public enum ModelChoice: Codable, Hashable, Sendable {
    case apple
    /// Only plain rules.
    case nobody
    case added(AddedModel.ID)
}

/// Which models there are and what each does. It holds for all books. Whether a book may be sent is a matter of that book,
/// and stands with the helper.
public struct ModelChoices: Codable, Hashable, Sendable {
    public private(set) var added: [AddedModel] = []
    /// Used wherever nothing else is chosen.
    public var everything = ModelChoice.apple
    /// Only the jobs that have a choice of their own.
    private var jobs: [ReadingJob: ModelChoice] = [:]
    /// Apart from the others, because a build that doesn't know it couldn't read any of them.
    private var wording: ModelChoice?

    public init() {}

    /// What the author chose for a job, or nil for the same as everything else.
    public func own(_ job: Job) -> ModelChoice? { if let reading = job.reading { jobs[reading] } else { wording } }

    public mutating func choose(_ choice: ModelChoice?, for job: Job) { if let reading = job.reading { jobs[reading] = choice } else { wording = choice } }

    public func model(_ id: AddedModel.ID) -> AddedModel? { added.first { $0.id == id } }

    /// Who really does a job.
    public func doing(_ job: Job) -> ModelChoice {
        switch own(job) ?? everything {
        case .apple: job.canBeApples ? .apple : .nobody
        case .nobody: .nobody
        case .added(let id):
            // Chosen for everything, it does what it was found good for. Chosen for this job, it does it.
            model(id).map { !$0.isGood(for: job) && own(job) == nil ? .nobody : .added(id) } ?? .nobody
        }
    }

    /// Every model that reads something, once.
    public var reading: [AddedModel] { added.filter { model in Job.reading.contains { doing($0) == .added(model.id) } } }

    /// The first one does everything from now on, because that is what somebody adds it for. Another one only stands ready.
    public mutating func add(_ model: AddedModel) {
        var model = model
        if let index = added.firstIndex(where: { $0.service.address == model.service.address && $0.card.bareID == model.card.bareID }) {
            // The service writes it another way now. What it does and its answers go by the name it had.
            if added[index].id != model.id { (model.card.id, model.card.name) = (added[index].card.id, added[index].card.name) }
            added[index] = model
        } else { added.append(model) }
        if case .added = everything { return }
        everything = .added(model.id)
    }

    /// Whatever it did, somebody else does. It is never another paid one that nobody chose.
    public mutating func remove(_ id: AddedModel.ID) {
        added.removeAll { $0.id == id }
        if everything == .added(id) { everything = .apple }
        jobs = jobs.filter { $0.value != .added(id) }
        if wording == .added(id) { wording = nil }
    }

    /// "Claude Sonnet 5.6"
    public func name(_ choice: ModelChoice) -> String {
        switch choice {
        case .apple: "Apple’s model"
        case .nobody: "No model"
        case .added(let id): model(id)?.name ?? "No model"
        }
    }

    /// The quiet line where the reading is.
    public var line: String { line(longest: .max) }

    /// - Parameter longest: a longer name is cut in its middle, because names of models differ least there.
    func line(longest: Int) -> String {
        func name(_ choice: ModelChoice) -> String {
            let whole = self.name(choice)
            if whole.count <= longest { return whole }
            // What is left of it stays on one line: a hyphen that doesn't break, and nothing breaks beside the dots.
            return (whole.prefix(longest / 2) + "\u{2060}…\u{2060}" + whole.suffix(longest - longest / 2 - 1)).replacing("-", with: "\u{2011}")
        }
        // Jobs that one of them does stand together.
        var all: [(who: ModelChoice, jobs: [String])] = []
        for job in Job.reading {
            let who = doing(job)
            if let index = all.firstIndex(where: { $0.who == who }) { all[index].jobs.append(job.shortName) } else { all.append((who, [job.shortName])) }
        }
        if all.count == 1 { return all[0].who == .nobody ? "Read by plain rules only" : "Read by \(name(all[0].who))" }
        let words = all.map { "\($0.jobs.joined(separator: " and ")) by \($0.who == .nobody ? "plain rules" : name($0.who))" }.joined(separator: ", ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}
