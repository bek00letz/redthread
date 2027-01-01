import OnlineModels
import StoryReading
import SwiftUI

// The only file in the app that tells the helper about a yes. The helper can't know whether the author clicked, so the two
// requests are sent here, each by a button and by nothing else. Tools/PackageChecks/one_place.py fails if they stand anywhere
// else, and nothing here can be called from outside: whoever needs it shows one of the two buttons.

/// What came of pressing one of them.
public enum ReadOutcome: Sendable {
    /// Every service has a yes and knows how much is wanted, so reading may begin.
    case read
    case ask(Consent)
    /// It stands in `Models.state` as well, so whoever shows how the reading stands shows it.
    case problem(OnlineProblem, AddedModel)
}

@MainActor private func begin(_ book: Book, _ waiting: ReadingAmounts, _ models: Models) async -> ReadOutcome {
    func stopped(_ problem: OnlineProblem, _ model: AddedModel) -> ReadOutcome {
        models.state.note(problem, model.service.address, model: model.card.id, book: book.id)
        return .problem(problem, model)
    }
    func isDone(_ reply: OnlineReply?) -> OnlineProblem? {
        switch reply {
        case .done: nil
        case .problem(let problem): problem
        default: .noHelper
        }
    }
    let wanted = models.amounts(waiting)
    // Nothing is wanted of one service before all of them have a yes.
    for part in wanted {
        switch try? await models.helper.send(.yeses(book: book.id)) {
        case .yeses(let yeses, _):
            let address = part.model.service.address
            // One for words they selected is none for chapters.
            guard let yes = yeses.first(where: { yes in yes.address == address && part.jobs.allSatisfy { yes.holds(for: $0.rawValue) } }) else {
                var consent = Consent(book, to: part.model, for: part.jobs, part.amount)
                consent.reason = models.reason(book, address, for: part.jobs)
                return .ask(consent)
            }
            // What is new stands beside the button. Within what was agreed to, that is enough.
            let new = models.new(part.jobs, book, address)
            if !new.isEmpty, part.amount.words > yes.left {
                var consent = Consent(book, to: part.model, for: part.jobs, part.amount, isAgain: true)
                consent.reason = .more(new)
                return .ask(consent)
            }
        case .problem(let problem): return stopped(problem, part.model)
        default: return stopped(.noHelper, part.model)
        }
    }
    for part in wanted {
        let address = part.model.service.address
        if let problem = isDone(try? await models.helper.send(.readOn(book: book.id, address, words: part.amount.words))) { return stopped(problem, part.model) }
        models.remember(book, address, for: part.jobs)
        models.goOn(address)
    }
    return .read
}

/// "Send and read", in the question before a book goes to a service, or words of it.
struct ConsentButton: View {
    let consent: Consent
    /// All that waits, also for other services.
    let waiting: ReadingAmounts
    let models: Models
    let onDone: (ReadOutcome) -> Void
    @State private var isSending = false

    var body: some View {
        // Return doesn't press it. Nobody sends a book by hurrying through a sheet.
        Button(consent.button, action: press).buttonStyle(MainButtonStyle()).disabled(isSending)
    }

    private func press() {
        guard !isSending else { return }
        isSending = true
        Task {
            defer { isSending = false }
            switch try? await models.helper.send(.sayYes(book: consent.book.id, consent.service, words: consent.amount.words, only: consent.isForWords ? Job.wording.rawValue : nil)) {
            case .done:
                models.remember(consent.book, consent.service.address, for: consent.jobs)
                onDone(await begin(consent.book, waiting, models))
            case .problem(let problem): onDone(.problem(problem, consent.model))
            default: onDone(.problem(.noHelper, consent.model))
            }
        }
    }
}

/// "Read 3 chapters", where the reading is. It says how much is wanted now, and asks first where there is no yes.
struct ReadButton: View {
    let title: String
    let book: Book
    let waiting: ReadingAmounts
    let models: Models
    let onDone: (ReadOutcome) -> Void
    @State private var isAsking = false

    var body: some View { Button(title, action: press).buttonStyle(QuietButtonStyle()).disabled(isAsking) }

    private func press() {
        guard !isAsking else { return }
        isAsking = true
        Task {
            defer { isAsking = false }
            onDone(await begin(book, waiting, models))
        }
    }
}
