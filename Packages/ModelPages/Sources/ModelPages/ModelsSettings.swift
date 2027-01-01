import OnlineModels
import SwiftUI

/// Settings > Models. Whoever never added one sees two sentences and a button.
public struct ModelsSettings: View {
    let models: Models
    @State private var books: SentBooks
    @State private var sheet: Open?
    @State private var leaving: AddedModel?

    private enum Open: Identifiable {
        case adding(Adding), sent(SentBooks.Entry)
        var id: String { switch self { case .adding(let adding): "\(ObjectIdentifier(adding))"; case .sent(let entry): entry.id } }
    }

    /// How often the window came to the front. What was sent can be more by then.
    private let looks: Int

    public init(_ models: Models, looks: Int = 0) {
        (self.models, self.looks) = (models, looks)
        _books = State(initialValue: SentBooks(models))
    }

    /// With the list there already, for tests.
    init(_ models: Models, _ books: SentBooks) {
        (self.models, looks) = (models, 0)
        _books = State(initialValue: books)
    }

    @Environment(\.wordScale) private var scale
    @Environment(\.mostHeight) private var mostHeight
    @State private var left: (service: Service, what: Models.Leftovers)?

    public var body: some View {
        Scrolling(most: mostHeight) { page }
            .padding(20)
            .frame(width: Sheet<EmptyView, EmptyView>.width(scale))
            .fixedSize(horizontal: false, vertical: true)
            .atWordScale()
            .task(id: [models.hasAdded ? 1 : 0, looks]) { await books.look() }
            .sheet(item: $sheet, onDismiss: { Task { await books.look() } }) { sheet in
                switch sheet {
                case .adding(let adding): AddModelPage(adding)
                case .sent(let entry): SentPage(entry: entry) { self.sheet = nil }
                }
            }
            .confirmationDialog("Remove \(leaving?.name ?? "")?", isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }), presenting: leaving) { model in
                Button("Remove", role: .destructive) {
                    Task {
                        left = (model.service, await models.remove(model))
                        // Only now it is known which books may no longer be sent.
                        await books.look()
                    }
                }
            } message: { model in
                let isLast = !models.choices.added.contains { $0.id != model.id && $0.service.address == model.service.address }
                Text("What it found stays." + (model.service.program != nil ? " The model itself stays in \(model.service.name)." : isLast ? " The key for \(model.service.name) is taken out of your Mac’s keychain, and no book may be sent there any more." : ""))
            }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 20) {
            if models.hasAdded {
                everything
                jobs
                added
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your book is read on this Mac").words(.headline, .semibold)
                    Text(models.hasApple ? "Plain rules and Apple’s model find people and places, and nothing leaves this Mac." : "Plain rules find people and places, and nothing leaves this Mac.")
                        .foregroundStyle(Color.quiet)
                    Text("A stronger model can find more: one that runs on this Mac, or one online with a key of your own. You are asked before a book is sent.").foregroundStyle(Color.quiet)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if let left, left.what.contains(.key) { note("A key for \(left.service.name) is still in your keychain, and this app couldn’t take it out. You can delete it in the app Keychain Access.") }
            if let left, left.what.contains(.yeses) { note("This Mac couldn’t note that no more books go to \(left.service.name). Without the key nothing goes there. Press Stop below to try again.") }
            sent
            Button("Add a model…") { open { Adding(models, onDone: $0) } }.buttonStyle(QuietButtonStyle())
        }
    }

    private func open(_ make: (@escaping () -> Void) -> Adding) { sheet = .adding(make { sheet = nil }) }

    // MARK: Who does what

    private var everything: some View {
        Rows {
            ChoiceRow(title: "For everything", below: "Used wherever nothing else is chosen") {
                Picker("For everything", selection: Binding(get: { models.choices.everything }, set: { models.chooseForEverything($0) })) {
                    if models.hasApple { Text("Apple’s model").tag(ModelChoice.apple) }
                    ForEach(models.choices.added) { Text($0.name).tag(ModelChoice.added($0.id)) }
                    Text("No model").tag(ModelChoice.nobody)
                }
            }
        }
    }

    private var jobs: some View {
        VStack(alignment: .leading, spacing: 6) {
            Heading("Different for some jobs")
            Rows {
                ForEach(models.jobs, id: \.self) { job in
                    ChoiceRow(title: job.name, below: job.needs) { JobPicker(job: job, models: models) }
                }
            }
        }
    }

    private var added: some View {
        VStack(alignment: .leading, spacing: 6) {
            Heading("Added")
            Rows {
                ForEach(models.choices.added) { model in
                    HStack(spacing: 12) {
                        TwoLines(title: model.name, below: (model.service.program == nil ? model.service.name : model.whereabouts) + (model.isGoodForChapters ? "" : " · Not good at ties and facts"), lines: 2)
                        Spacer(minLength: 8)
                        Menu {
                            if model.service.program == nil { Button("Use another key…") { open { Adding(models, newKeyFor: model, onDone: $0) } } }
                            Button("Remove…", role: .destructive) { leaving = model }
                        } label: { Label("More for \(model.name)", systemImage: "ellipsis").labelStyle(.iconOnly).frame(width: 28, height: 28).contentShape(.rect) }
                            .menuStyle(.button).buttonStyle(.borderless).menuIndicator(.hidden).fixedSize()
                    }
                }
            }
        }
    }

    // MARK: What went where

    @ViewBuilder private var sent: some View {
        if let entries = books.entries, !entries.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Heading(entries.contains { $0.isAllowed } ? "Books that may be sent" : "Books that were sent")
                Rows {
                    ForEach(entries) { entry in
                        HStack(spacing: 8) {
                            TwoLines(title: entry.book.title, below: entry.below, lines: 2).monospacedDigit()
                            Spacer(minLength: 8)
                            Button("What was sent") { sheet = .sent(entry) }.layoutPriority(1).accessibilityLabel("What was sent of \(entry.book.title)")
                            if entry.isAllowed {
                                Button("Stop") { Task { await books.stop(entry) } }.layoutPriority(1).help("Nothing more of this book goes there").accessibilityLabel("Stop sending \(entry.book.title)")
                            }
                        }
                        .buttonStyle(QuietButtonStyle())
                    }
                }
            }
        }
        ForEach(books.missing, id: \.self) { note($0) }
        if let problem = books.problem, models.hasAdded { note(problem) }
    }

    private func note(_ words: String) -> some View {
        Text(words).words(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
    }
}

/// What it is on the left, and what is chosen at the right edge, as in System Settings.
private struct ChoiceRow<Choice: View>: View {
    let title: String, below: String
    @Environment(\.wordScale) private var scale
    @ViewBuilder let choice: Choice

    var body: some View {
        WordsAndControl(mostOfControl: (200 * min(max(scale, 1), 1.6)).rounded()) {
            TwoLines(title: title, below: below)
            choice.labelsHidden().truncationMode(.middle)
        }
    }
}

/// The control is as wide as what stands in it, up to a limit, and ends where the row ends. The words get all the rest.
struct WordsAndControl: Layout {
    var mostOfControl: CGFloat
    private static let between: CGFloat = 16

    private func sizes(_ width: CGFloat?, _ subviews: Subviews) -> (words: CGSize, control: CGSize) {
        let most = min(mostOfControl, width.map { max($0 / 2, 0) } ?? .infinity), wished = subviews[1].sizeThatFits(.unspecified)
        let control = wished.width <= most ? wished : subviews[1].sizeThatFits(ProposedViewSize(width: most, height: nil))
        return (subviews[0].sizeThatFits(ProposedViewSize(width: width.map { max($0 - control.width - Self.between, 0) }, height: nil)), control)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (words, control) = sizes(proposal.width, subviews)
        return CGSize(width: proposal.width ?? words.width + Self.between + control.width, height: max(words.height, control.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (words, control) = sizes(bounds.width, subviews)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(words))
        subviews[1].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: ProposedViewSize(control))
    }
}

struct JobPicker: View {
    let job: Job
    let models: Models

    var body: some View {
        Picker(job.name, selection: Binding(get: { models.choices.own(job) }, set: { models.choose($0, for: job) })) {
            Text("Same as above").tag(ModelChoice?.none)
            Divider()
            if job.canBeApples, models.hasApple { Text("Apple’s model").tag(ModelChoice?.some(.apple)) }
            ForEach(models.choices.added) { model in
                Text(!model.isGood(for: job) ? "\(model.name) (not good enough)" : model.name).tag(ModelChoice?.some(.added(model.id)))
            }
            Text("No model").tag(ModelChoice?.some(.nobody))
        }
    }
}
