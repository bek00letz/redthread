import LanguageModels
import OnlineModels
import ProjectModel

/// A model of an online service, for one job of one book. Every job asks it as it asks any other model.
///
/// It doesn't look whether the author said yes. The helper does, and nobody else could do it for the helper.
public struct OnlineModel: LanguageModel {
    public let service: Service
    public let model: OnlineCard
    private let job: String
    /// Asked before every question, because the book can become another file while it is open.
    private let book: @Sendable () -> String
    private let helper: any OnlineHelping
    private let keys: any KeyStore
    private let state: OnlineState
    private let isForAuthor: Bool

    /// - Parameter isForAuthor: every question is a click of the author, who waits for the answer. So it is asked whatever went wrong
    ///   before, and they hear the exact reason (`OnlineProblem`) if there is no answer.
    public init(
        _ model: OnlineCard, at service: Service, for job: String, of book: @escaping @Sendable () -> String, helper: any OnlineHelping, keys: any KeyStore, state: OnlineState,
        isForAuthor: Bool = false
    ) {
        (self.model, self.service, self.job, self.book, self.helper, self.keys, self.state) = (model, service, job, book, helper, keys, state)
        self.isForAuthor = isForAuthor
    }

    public var card: ModelCard {
        let version = "\(service.address)#\(model.id)"
        return model.holds.map { ModelCard(name: model.name, version: version, holds: $0) } ?? ModelCard(name: model.name, version: version)
    }

    /// Nobody can tell which languages an online model reads. The try-out and its answers show it.
    public func problem(in language: LanguageTag?) -> ModelProblem? { halt.map { ModelProblem($0.problem) } }

    /// Why it isn't asked now, as exactly as it can be told.
    public var halt: OnlineState.Halt? { isForAuthor ? nil : state.halt(service.address, model: model.id, book: book()) }

    public func answer(_ question: ModelQuestion) async throws -> String {
        if let halt { throw ModelProblem(halt.problem) }
        let book = book()
        do {
            let answer = try await ask(OnlineQuestion(question.instructions, about: question.text, mostTokens: question.mostTokens), book)
            state.answered(service.address, model: model.id, book: isForAuthor ? nil : book)
            return answer
        } catch let problem as OnlineProblem {
            state.note(problem, service.address, model: model.id, book: isForAuthor ? nil : book)
            if isForAuthor { throw problem }
            throw ModelProblem(problem)
        }
    }

    private func ask(_ question: OnlineQuestion, _ book: String) async throws -> String {
        let key = try await key()
        // The last moment. Since the question was put together it may have stood in line, and the keychain may have asked.
        guard Asking.mayGo() else { throw ModelProblem.notAsked }
        let errand = Errand(book: book, job: job, chapters: Asking.chapters)
        switch try await helper.send(.ask(question, service, key, model: model, for: errand)) {
        case .answer(let answer, _): return answer
        case .problem(let problem): throw problem
        case .models, .yeses, .sent, .done: throw OnlineProblem.failed
        }
    }

    /// A program on this Mac has none, so nobody looks in the keychain.
    private func key() async throws(OnlineProblem) -> ServiceKey? {
        if service.program != nil { return nil }
        let key: ServiceKey?
        do { key = try await keys.key(for: service.address) } catch { throw error == .ofAnotherBuild ? .keyOfAnotherBuild : .keyNotRead }
        guard let key else { throw .noKey }
        return key
    }
}

extension ModelProblem {
    /// What it means for a job. The names of `ModelProblem` are in files on people's Macs, and an older build can't read a
    /// new one, so the exact reason stays in `OnlineState`.
    init(_ problem: OnlineProblem) {
        self = switch problem {
        case .refused: .refused
        case .tooLong: .tooLong
        case .cutOff, .unreadable: .unreadable
        case .noKey, .keyNotRead, .keyOfAnotherBuild, .wrongKey, .notAllowed, .noCredit, .ownLimit, .serviceLimit, .offline, .nobodyThere, .busy, .tooSlow,
             .modelGone, .noYes, .amountReached, .otherAddress, .notNoted, .noHelper, .failed, .notOpen, .noRoom: .unavailable
        }
    }
}
