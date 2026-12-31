import LanguageModels
import OnlineModels
import ProjectModel

/// A model of an online service, for one job of one book. Every job asks it as it asks any other model.
///
/// It doesn't look whether the author said yes. The helper does, and nobody else could do it for the helper.
public struct OnlineModel: LanguageModel {
    public let service: Service
    public let model: OnlineCard
    public let errand: Errand
    private let helper: any OnlineHelping
    private let keys: any KeyStore
    private let state: OnlineState

    public init(_ model: OnlineCard, at service: Service, for errand: Errand, helper: any OnlineHelping, keys: any KeyStore, state: OnlineState) {
        (self.model, self.service, self.errand, self.helper, self.keys, self.state) = (model, service, errand, helper, keys, state)
    }

    public var card: ModelCard {
        let version = "\(service.address)#\(model.id)"
        return model.holds.map { ModelCard(name: model.name, version: version, holds: $0) } ?? ModelCard(name: model.name, version: version)
    }

    /// Nobody can tell which languages an online model reads. The try-out and its answers show it.
    public func problem(in language: LanguageTag?) -> ModelProblem? { halt.map { ModelProblem($0.problem) } }

    /// Why it isn't asked now, as exactly as it can be told.
    public var halt: OnlineState.Halt? { state.halt(service.address, model: model.id, book: errand.book) }

    public func answer(_ question: ModelQuestion) async throws -> String {
        if let halt { throw ModelProblem(halt.problem) }
        do {
            let answer = try await ask(OnlineQuestion(question.instructions, about: question.text, mostTokens: question.mostTokens))
            state.answered(service.address, model: model.id, book: errand.book)
            return answer
        } catch let problem as OnlineProblem {
            state.note(problem, service.address, model: model.id, book: errand.book)
            throw ModelProblem(problem)
        }
    }

    private func ask(_ question: OnlineQuestion) async throws -> String {
        let key: ServiceKey?
        do { key = try await keys.key(for: service.address) } catch { throw OnlineProblem.keyNotRead }
        guard let key else { throw OnlineProblem.noKey }
        var errand = errand
        errand.chapters = Asking.chapters
        switch try await helper.send(.ask(question, service, key, model: model, for: errand)) {
        case .answer(let answer, _): return answer
        case .problem(let problem): throw problem
        case .models, .yeses, .sent, .done: throw OnlineProblem.failed
        }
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
        case .noKey, .keyNotRead, .wrongKey, .notAllowed, .noCredit, .ownLimit, .serviceLimit, .offline, .nobodyThere, .busy, .tooSlow,
             .modelGone, .noYes, .amountReached, .otherAddress, .notNoted, .noHelper, .failed: .unavailable
        }
    }
}
