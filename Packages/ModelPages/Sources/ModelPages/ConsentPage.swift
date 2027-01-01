import LanguageModels
import OnlineModels
import StoryReading
import SwiftUI

/// The question before a book goes to a service, with everything the author has to know on one page.
public struct ConsentPage: View {
    let consent: Consent
    let waiting: ReadingAmounts
    let models: Models
    /// One question exactly as it would go.
    let example: () async -> ModelQuestion?
    let onDone: (ReadOutcome) -> Void
    let onCancel: () -> Void
    @State private var problem: OnlineProblem?
    private enum Place { case notNow, back }
    @FocusState private var focus: Place?
    @State private var isLooking: Bool
    @State private var question: ModelQuestion?
    @Environment(\.accessibilityReduceMotion) private var isMotionReduced

    public init(
        _ consent: Consent, _ waiting: ReadingAmounts, _ models: Models, example: @escaping () async -> ModelQuestion?,
        onDone: @escaping (ReadOutcome) -> Void, onCancel: @escaping () -> Void
    ) {
        self.init(consent, waiting, models, example: example, showing: nil, problem: nil, onDone: onDone, onCancel: onCancel)
    }

    /// Already open at the example, or with a problem, for tests.
    init(
        _ consent: Consent, _ waiting: ReadingAmounts, _ models: Models, example: @escaping () async -> ModelQuestion?, showing question: ModelQuestion?,
        problem: OnlineProblem?, onDone: @escaping (ReadOutcome) -> Void, onCancel: @escaping () -> Void
    ) {
        (self.consent, self.waiting, self.models, self.example, self.onDone, self.onCancel) = (consent, waiting, models, example, onDone, onCancel)
        (_question, _isLooking, _problem) = (State(initialValue: question), State(initialValue: question != nil), State(initialValue: problem))
    }

    public var body: some View {
        Group { if isLooking { whatIsSent } else { asking } }
            .animation(isMotionReduced ? nil : .spring(duration: 0.3), value: isLooking)
    }

    private var asking: some View {
        Sheet {
            VStack(alignment: .leading, spacing: 16) {
                SheetTitle(title: consent.title, below: consent.purpose)
                if let why = consent.why { Label(why, systemImage: "info.circle").fixedSize(horizontal: false, vertical: true) }
                Rows(haveSigns: true) {
                    point("text.book.closed", "The text goes", consent.goes)
                    point("house", "The rest stays", "Your notes, the pinboard, the title and your name are not sent.")
                    point("scalemass", consent.words, consent.tokens, consent.service.pricesPage.map { [("\(consent.service.name)’s prices today", $0)] } ?? [])
                    point("hand.raised", "What \(consent.service.name) says", consent.promise.text, consent.promise.pages)
                }
                Text("Your yes holds for this book and this service, on this Mac. You can stop at any time, but what was sent can’t be called back.")
                    .words(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
                if let problem {
                    Label(problem.words(consent.service, model: consent.model.name).text, systemImage: "exclamationmark.circle").fixedSize(horizontal: false, vertical: true)
                }
            }
        } foot: {
            Button("See what is sent") {
                Task {
                    question = await example()
                    isLooking = true
                }
            }
            .buttonStyle(WordsButtonStyle())
            Spacer()
            Button("Not now", role: .cancel, action: onCancel).buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction).focused($focus, equals: .notNow)
            ConsentButton(consent: consent, waiting: waiting, models: models) { outcome in
                if case .problem(let problem, _) = outcome { self.problem = problem } else { onDone(outcome) }
            }
        }
        // The space bar presses what has the keyboard, so it isn't the yes.
        .begins($focus, at: .notNow, again: problem)
    }

    private func point(_ sign: String, _ title: String, _ words: String, _ links: [(words: String, page: URL)] = []) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Sign(name: sign)
            VStack(alignment: .leading, spacing: 4) {
                TwoLines(title: title, below: words)
                if !links.isEmpty {
                    HStack(spacing: 16) { ForEach(links, id: \.page) { Link($0.words, destination: $0.page).buttonStyle(WordsButtonStyle()).words(.callout) } }
                }
            }
        }
    }

    // MARK: One question in full

    private var whatIsSent: some View {
        Sheet {
            VStack(alignment: .leading, spacing: 16) {
                SheetTitle(title: "What is sent", below: "The next question, word for word. The others look the same, with other parts of your book.")
                    VStack(alignment: .leading, spacing: 12) {
                        if let question {
                            Heading("What the app wants to know")
                            Text(question.instructions)
                            Heading("What is from your book")
                            Text(question.text)
                        } else { Text("There is nothing to send just now.") }
                    }
                    .words(.callout)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                .background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))
            }
        } foot: {
            Spacer()
            Button("Back") { isLooking = false }.buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction).focused($focus, equals: .back)
        }
        .begins($focus, at: .back)
    }
}
