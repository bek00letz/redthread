import OnlineModels
import StoryReading
import SwiftUI

/// Who reads, where the reading is: one quiet line with "Change" beside it. Below it a button if something waits for the author,
/// or why it stopped and what helps. It is only there once a model was added.
///
/// It is handed what it shows and never changes by itself, so the panel decides when. While the author writes, that is never.
public struct ReadingStrip: View {
    /// All it shows at one moment.
    public struct Content: Hashable, Sendable {
        public var line: String
        /// The same with the whole names, where a long one was cut.
        public var wholeLine: String
        public var waiting: ReadingAmounts?
        public var trouble: ModelTrouble?
        /// Read before, so this is only what changed.
        public var isAgain: Bool

        /// - Parameter chapters: how many the book has.
        @MainActor public init(_ models: Models, _ book: Book, _ waiting: ReadingAmounts?, chapters: Int) {
            (line, wholeLine) = (models.choices.line(longest: 22), models.choices.line)
            (self.waiting, trouble) = (waiting, models.trouble(in: book.id))
            isAgain = waiting.map { $0.chapters < chapters } ?? false
        }

        /// "Read 3 chapters"
        var button: String? {
            guard let waiting, trouble == nil else { return nil }
            let words = "Read \(waiting.chapters.formatted()) "
            return words + (isAgain ? waiting.chapters == 1 ? "new or changed chapter" : "new or changed chapters" : waiting.chapters == 1 ? "chapter" : "chapters")
        }

        var amount: String? {
            guard let waiting, trouble == nil else { return nil }
            return "About \(Consent.about((waiting.names?.words ?? 0) + (waiting.ties?.words ?? 0))) words"
        }
    }

    public enum Press: Sendable {
        case read(ReadOutcome)
        /// Twice as much went as the author was told. The question comes again.
        case askAgain(AddedModel)
        case anotherKey(AddedModel)
        case goOn(AddedModel)
        case settings
    }

    let content: Content
    let book: Book
    let models: Models
    let onPress: (Press) -> Void

    public init(_ content: Content, _ book: Book, _ models: Models, onPress: @escaping (Press) -> Void) {
        (self.content, self.book, self.models, self.onPress) = (content, book, models, onPress)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(content.line).foregroundStyle(Color.quiet).help(content.wholeLine).accessibilityLabel(content.wholeLine)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Menu("Change") { choices }.menuStyle(.button).buttonStyle(WordsButtonStyle()).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("Change who reads")
            }
            .words(.subheadline)
            if let trouble = content.trouble {
                Text(trouble.text).words(.callout).fixedSize(horizontal: false, vertical: true)
                Flow(spacing: 8) { ForEach(trouble.steps, id: \.self) { step($0, trouble.model) } }
            } else if let button = content.button, let waiting = content.waiting {
                Flow(spacing: 8) {
                    ReadButton(title: button, book: book, waiting: waiting, models: models) { onPress(.read($0)) }
                    if let amount = content.amount { Text(amount).words(.subheadline).monospacedDigit().foregroundStyle(Color.quiet) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .atWordScale()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Model")
    }

    @ViewBuilder private func step(_ step: OnlineProblem.Step, _ model: AddedModel) -> some View {
        switch step {
        case .pasteKey: Button("Another key…") { onPress(.anotherKey(model)) }.buttonStyle(QuietButtonStyle())
        case .open(let page): Link("Open their site", destination: page).buttonStyle(QuietButtonStyle())
        case .goOn: Button("Go on") { onPress(.goOn(model)) }.buttonStyle(QuietButtonStyle())
        case .askForYes: Button("Ask me again…") { onPress(.askAgain(model)) }.buttonStyle(QuietButtonStyle())
        // "Change" stands right above, and does it. The passages are listed below the people.
        case .anotherModel, .showPassages: EmptyView()
        }
    }

    // MARK: The quick change

    @ViewBuilder private var choices: some View {
        ForEach(Job.allCases, id: \.self) { job in
            Menu {
                Picker(job.name, selection: Binding(get: { models.choices.own(job) }, set: { models.choose($0, for: job) })) {
                    choice("Same as everything else", models.choices.name(models.choices.everything), nil)
                    if job.canBeApples, models.hasApple { choice("Apple’s model", "On this Mac", .apple) }
                    ForEach(models.choices.added) { model in
                        choice(model.name, job == .ties && !model.isGoodForTies ? "Online, not good enough for ties" : "Online, \(model.service.name)", .added(model.id))
                    }
                    choice("No model", "Only plain rules", .nobody)
                }
                .pickerStyle(.inline).labelsHidden()
            } label: {
                Text(job.name)
                Text(models.choices.name(models.choices.doing(job)))
            }
        }
        Divider()
        Button("Models…") { onPress(.settings) }
    }

    private func choice(_ name: String, _ below: String, _ choice: ModelChoice?) -> some View {
        VStack {
            Text(name)
            Text(below)
        }
        .tag(choice)
    }
}

/// Side by side as long as there is room, and then on the next line. Larger text in a narrow panel needs that.
struct Flow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(subviews, in: proposal.width ?? .infinity)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, in: bounds.width) {
            var x = bounds.minX
            for (index, size) in row.views {
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var views: [(Int, CGSize)] = [], width: CGFloat = 0, height: CGFloat = 0 }

    private func rows(_ subviews: Subviews, in width: CGFloat) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(.unspecified)
            // A step that isn't needed here takes no room.
            if size == .zero { continue }
            if size.width > width { size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            let start = rows[rows.count - 1].views.isEmpty ? 0 : rows[rows.count - 1].width + spacing
            if start + size.width > width, start > 0 { rows.append(Row()) }
            let last = rows.count - 1
            rows[last].width = (rows[last].views.isEmpty ? 0 : rows[last].width + spacing) + size.width
            rows[last].height = max(rows[last].height, size.height)
            rows[last].views.append((index, size))
        }
        return rows.filter { !$0.views.isEmpty }
    }
}
