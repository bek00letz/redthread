import Foundation
import OnlineModels

/// Something a model does for the author. Only what the app really asks a model is here, so nobody chooses for nothing.
public enum Job: String, Codable, CaseIterable, Hashable, Sendable {
    case names, ties

    /// "Names by Apple’s model"
    public var name: String { switch self { case .names: "Names"; case .ties: "Ties between people" } }
    var needs: String {
        switch self {
        case .names: "Who and where, a few paragraphs at a time"
        case .ties: "Who is what to whom, chapter by chapter"
        }
    }
    /// The one on this Mac was measured, and gets too many ties wrong. Each would be a question the author has to answer.
    var canBeApples: Bool { self == .names }
}

/// A model the author added.
public struct AddedModel: Codable, Hashable, Identifiable, Sendable {
    public var service: Service
    public var card: OnlineCard
    /// What the try-out showed.
    public var isGoodForTies: Bool

    public init(_ card: OnlineCard, at service: Service, isGoodForTies: Bool = true) { (self.card, self.service, self.isGoodForTies) = (card, service, isGoodForTies) }

    public var id: String { "\(service.address)#\(card.id)" }
    public var name: String { card.title }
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
    public private(set) var jobs: [Job: ModelChoice] = [:]

    public init() {}

    /// What the author chose for a job, or nil for the same as everything else.
    public func own(_ job: Job) -> ModelChoice? { jobs[job] }

    public mutating func choose(_ choice: ModelChoice?, for job: Job) { jobs[job] = choice }

    public func model(_ id: AddedModel.ID) -> AddedModel? { added.first { $0.id == id } }

    /// Who really does a job.
    public func doing(_ job: Job) -> ModelChoice {
        switch jobs[job] ?? everything {
        case .apple: job.canBeApples ? .apple : .nobody
        case .nobody: .nobody
        case .added(let id):
            // Chosen for everything, it does what it was found good for. Chosen for this job, it does it.
            model(id).map { job == .ties && !$0.isGoodForTies && jobs[job] == nil ? .nobody : .added(id) } ?? .nobody
        }
    }

    /// Every model that does something, once.
    public var working: [AddedModel] { added.filter { model in Job.allCases.contains { doing($0) == .added(model.id) } } }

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
        let names = doing(.names), ties = doing(.ties)
        if names == ties { return names == .nobody ? "Read by plain rules only" : "Read by \(name(names))" }
        func part(_ job: String, _ choice: ModelChoice) -> String { "\(job) by \(choice == .nobody ? "plain rules" : name(choice))" }
        return "\(part("Names", names)), \(part("ties", ties))"
    }
}
