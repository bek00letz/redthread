import AppKit
import LanguageModels
import OnlineModels
import ProjectEditor
import ProjectModel
import SwiftUI
import Wording

/// The help with words, beside the page and never over it. What is chosen here is read there, among the words around it.
struct WordingPage: View {
    enum Press { case anotherKey(AddedModel), open(AddedModel), settings, askAgain }

    let help: WordingHelp
    let onPress: (Press) -> Void
    @Environment(\.wordScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var isMotionReduced

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).words(.headline, .semibold).accessibilityAddTraits(.isHeader).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                // No key for it here: a button's own would be taken from the whole window.
                Button { help.close() } label: { Image(systemName: "xmark").words(.caption1, .semibold).foregroundStyle(Color.quiet).frame(width: 28, height: 28).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityLabel("Close").help("Close (Escape)").padding(.vertical, -8).padding(.trailing, -8)
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 8)
            ScrollViewReader { scroll in
                ScrollView { content.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 4) }
                    .scrollBounceBehavior(.basedOnSize)
                    // With the arrow keys it can be one that isn't in view.
                    .onChange(of: help.chosen) { _, new in
                        guard let new else { return }
                        withAnimation(isMotionReduced ? nil : .spring(duration: 0.25)) { scroll.scrollTo(new) }
                    }
            }
            if let foot { self.foot(foot).padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 16) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .atWordScale()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .onChange(of: news) { _, new in if !new.isEmpty { AccessibilityNotification.Announcement(new).post() } }
    }

    private var title: String { help.words?.title ?? "Another way to say this" }

    // MARK: What there is to say

    @ViewBuilder private var content: some View {
        switch help.state {
        case .help(let remark, let versions, _):
            VStack(alignment: .leading, spacing: 12) {
                if !remark.isEmpty { Text(remark).fixedSize(horizontal: false, vertical: true) }
                // One below the other beside the page, and side by side in the wide strip below it.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: (230 * max(scale, 1)).rounded()), spacing: 8, alignment: .top)], alignment: .leading, spacing: 8) {
                    ForEach(Array(versions.enumerated()), id: \.offset) { index, version in
                        VersionCard(version: version, isChosen: help.chosen == index, isOnPage: help.chosen == index && help.isOnPage) { help.choose(index) }
                    }
                }
                .environment(\.layoutDirection, isRightToLeft ? .rightToLeft : .leftToRight)
                .animation(isMotionReduced ? nil : .spring(duration: 0.25), value: help.chosen)
            }
        case .asking:
            AfterAMoment {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Reading these words…").foregroundStyle(Color.quiet)
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quinary).frame(height: (56 * scale).rounded()).accessibilityHidden(true)
                    }
                }
            }
        case nil, .needsYes: EmptyView()
        default:
            if let (title, below) = said {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                    if !below.isEmpty { Text(below).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true) }
                    steps.padding(.top, 12)
                }
            }
        }
    }

    private var isRightToLeft: Bool { help.words.map { Locale.Language(identifier: $0.language.description).characterDirection == .rightToLeft } ?? false }

    private var said: (String, String)? {
        switch help.state {
        case .unsuited(.nothing): ("No words are selected", "Select a word or a few sentences, and ask again.")
        case .unsuited(.tooLong): ("That is a lot at once", "Help is for a few sentences at a time. Select up to six.")
        case .unsuited(.hole): ("This is for you to fill", "What goes into a hole only you can say. Select the words around it.")
        case .unsuited(.notText): ("No help with this", "It is for running text, and not for titles or names above lines.")
        case .noModel(let words): ("No model for this yet", words)
        case .isNew(let model): ("These words go to \(model.service.name) too", "You said yes to sending this book. What you select goes as well, with a few sentences around it, each time you ask.")
        case .nothingWrong(let name): ("Nothing gets in the way here.", "\(name) would leave these words as they are.")
        case .tooWeak(let remark, let name):
            ("No version you could use", remark.isEmpty ? "The versions of \(name) changed what you say, so they aren’t shown." : "\(name) said: “\(remark)” Its versions changed what you say, so they aren’t shown.")
        case .problem(let words, _, _): ("No answer", words)
        case .changed: ("You changed these words", "So what was said is about something else now. Select what you mean, and ask again.")
        default: nil
        }
    }

    /// What VoiceOver says when something is there that wasn't.
    private var news: String {
        if !help.versions.isEmpty { return help.versions.count == 1 ? "One version" : "\(help.versions.count) versions" }
        return said.map { "\($0.0). \($0.1)" } ?? ""
    }

    @ViewBuilder private var steps: some View {
        Flow(spacing: 8) {
            switch help.state {
            case .noModel where help.hasAnotherModel, .tooWeak where help.hasAnotherModel: Button("Ask again") { help.askAgain() }.buttonStyle(MainButtonStyle())
            case .noModel: Button("Choose a model…") { onPress(.settings) }.buttonStyle(MainButtonStyle())
            case .isNew: Button("Ask") { help.goOn() }.buttonStyle(MainButtonStyle())
            case .tooWeak: Button("Another model…") { onPress(.settings) }.buttonStyle(QuietButtonStyle())
            case .changed: Button("Ask again") { onPress(.askAgain) }.buttonStyle(QuietButtonStyle())
            case .problem(_, let steps, let model): 
                ForEach(steps, id: \.self) { step($0, model) }
                // A new key, a program that is open now: what helped was done somewhere else.
                if !steps.contains(.goOn), !steps.contains(.askForYes) { Button("Ask again") { help.askAgain() }.buttonStyle(QuietButtonStyle()) }
            default: EmptyView()
            }
        }
    }

    @ViewBuilder private func step(_ step: OnlineProblem.Step, _ model: AddedModel?) -> some View {
        switch step {
        case .goOn: Button("Go on") { help.goOn() }.buttonStyle(QuietButtonStyle())
        case .askForYes: Button("Ask me again…") { help.goOn() }.buttonStyle(QuietButtonStyle())
        case .anotherModel: Button("Another model…") { onPress(.settings) }.buttonStyle(QuietButtonStyle())
        case .open(let page): Link("Open their site", destination: page).buttonStyle(QuietButtonStyle())
        case .pasteKey: if let model { Button("Another key…") { onPress(.anotherKey(model)) }.buttonStyle(QuietButtonStyle()) }
        case .openProgram: if let model { Button("Open \(model.service.name)") { onPress(.open(model)) }.buttonStyle(QuietButtonStyle()) }
        case .showPassages: EmptyView()
        }
    }

    // MARK: Below

    private var foot: String? { if case .help(_, _, let name) = help.state { name } else { nil } }

    private func foot(_ name: String) -> some View {
        let by = Text("By \(name)").words(.subheadline).foregroundStyle(Color.quiet)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                buttons
                Spacer(minLength: 0)
                by
            }
            VStack(alignment: .leading, spacing: 8) {
                buttons
                by.fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Both have their room from the start, so nothing moves with the first choice.
    private var buttons: some View {
        ZStack(alignment: .bottomLeading) {
            Text("Choose one to see it on the page. Nothing changes before you take it.")
                .words(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
                .opacity(hasChosen ? 0 : 1).accessibilityHidden(hasChosen)
            Flow(spacing: 8) {
                Button("Use") { help.use() }.buttonStyle(MainButtonStyle()).disabled(!help.isOnPage)
                Button { help.flip() } label: {
                    ZStack {
                        Text("As it was").opacity(help.isOnPage ? 1 : 0)
                        Text("Show it again").opacity(help.isOnPage ? 0 : 1)
                    }
                }
                .buttonStyle(QuietButtonStyle()).accessibilityLabel(help.isOnPage ? "As it was" : "Show it again")
            }
            .opacity(hasChosen ? 1 : 0).disabled(!hasChosen).accessibilityHidden(!hasChosen)
        }
    }

    private var hasChosen: Bool { help.chosen != nil }
}

private struct VersionCard: View {
    let version: WordingVersion
    let isChosen: Bool, isOnPage: Bool
    let onPress: () -> Void
    @State private var isPointedAt = false
    @Environment(\.wordScale) private var scale

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Button(action: onPress) {
            VStack(alignment: .leading, spacing: 6) {
                Text(version.text).font(.system(size: (14 * scale).rounded(), design: .serif)).lineSpacing(3)
                // A sentence that reads well says nothing of what is no longer in it.
                if isChosen, let leftOut { Text(leftOut).words(.subheadline).foregroundStyle(Color.quiet).transition(.opacity) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.quinary, in: shape)
            .overlay { shape.fill(.primary).opacity(isPointedAt ? 0.04 : 0) }
            .overlay { shape.strokeBorder(Color.sign.opacity(isOnPage ? 1 : 0.45), lineWidth: isOnPage ? 2 : 1).opacity(isChosen ? 1 : 0) }
            .contentShape(shape)
        }
        .buttonStyle(CardPress())
        .contentShape(.focusEffect, shape)
        .onHover { isPointedAt = $0 }
        .accessibilityLabel([version.text, leftOut].compactMap(\.self).joined(separator: " "))
        .accessibilityAddTraits(isOnPage ? .isSelected : [])
        .accessibilityHint(isOnPage ? "Shows your own words again" : "Shows it in its place on the page")
    }

    /// The marks around each keep its quotes where they belong, whichever way it runs.
    private var leftOut: String? {
        let words = version.leftOut
        return words.isEmpty ? nil : "Left out: \(words.map { "\u{2068}“\($0)”\u{2069}" }.joined(separator: ", "))"
    }
}

private struct CardPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.7 : 1) }
}

// MARK: - In the window

/// The panel in the window. It takes the keyboard when the author asks, so that the arrow keys go from one version to the next
/// while they look at the page, and gives no key to anybody else: a button's own shortcut would work while they write, too.
public final class WordingPanel: NSView {
    private let help: WordingHelp, models: Models
    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    /// Another key for a model, and the list of all.
    public var onKey: (AddedModel) -> Void = { _ in }
    public var onSettings: () -> Void = {}
    /// The same once more, about what is selected now.
    public var onAskAgain: () -> Void = {}

    public init(_ help: WordingHelp, _ models: Models) {
        (self.help, self.models) = (help, models)
        super.init(frame: NSRect(x: 0, y: 0, width: 270, height: 400))
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        scale = 1
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The author's text size, where 1 is the usual one.
    public var scale: CGFloat = 1 {
        didSet { host.rootView = AnyView(WordingPage(help: help) { [weak self] in self?.press($0) }.environment(\.wordScale, scale)) }
    }

    private func press(_ press: WordingPage.Press) {
        switch press {
        case .anotherKey(let model): onKey(model)
        case .open(let model): Task { [models] in await models.open(model.service) }
        case .settings: onSettings()
        case .askAgain: onAskAgain()
        }
    }

    public override var acceptsFirstResponder: Bool { true }

    public override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return super.keyDown(with: event) }
        switch event.specialKey {
        case .downArrow, .rightArrow: return help.step(1)
        case .upArrow, .leftArrow: return help.step(-1)
        case .carriageReturn, .enter: return main()
        default: break
        }
        switch event.charactersIgnoringModifiers {
        case "\u{1B}": help.close()
        case " ": help.flip()
        case let key?: if let number = Int(key), number > 0 { help.choose(number - 1) } else { super.keyDown(with: event) }
        default: super.keyDown(with: event)
        }
    }

    public override func cancelOperation(_ sender: Any?) { help.close() }

    /// What Return does: the one thing there is to do. Words that go to a service for the first time are none of it, because
    /// nobody sends anything by hurrying through a page.
    private func main() {
        switch help.state {
        case .help: help.use()
        case .problem(_, let steps, _) where steps.contains(.goOn): help.goOn()
        case .noModel where help.hasAnotherModel, .tooWeak where help.hasAnotherModel: help.askAgain()
        case .noModel: onSettings()
        case .changed: onAskAgain()
        default: NSSound.beep()
        }
    }
}
