import AppKit
import PinboardPage
import ProjectEditor
import ProjectModel
import StoryCards
import StoryFacts
import StoryReading
import StoryTime

/// The card of one person or place, in the place of the list: what the author knows and can write there, then what the book says,
/// then the names. All of it scrolls as one, and only a question stays below.
///
/// What the author has in their head comes first, because it is in the same place on every card then, however much the book says.
final class CardPage: NSViewController {
    var onBack: () -> Void = {}
    /// - Parameter isDone: they chose it. Otherwise the arrow keys only passed over it.
    var onGo: (StoryCard.Place, _ isDone: Bool) -> Void = { _, _ in }
    /// To change these words.
    var onWrite: (StoryCard.Place) -> Void = { _ in }
    var onOpen: (ItemID) -> Void = { _ in }
    /// Shows every place a name stands at.
    var onFind: (String) -> Void = { _ in }
    /// Asks who it is: whom this one is the same as, or who the narrator is. The choice opens beside this.
    var onChoose: (StoryCard.Correction.Answer, _ beside: NSView, NSRect) -> Void = { _, _, _ in }
    /// To the page, to write there.
    var onLeave: () -> Void = {}
    var onCorrect: (StoryCard.Correction.Answer) -> Void = { _ in }
    /// Another name for them, everywhere. Nil where nothing can be changed.
    var onRename: ((ItemID) -> Void)?
    /// Whether the card may ask something. Not while the author answers questions elsewhere: one thing at a time.
    var isAsking = true {
        didSet { if isAsking != oldValue, isViewLoaded, let card, !isGone { ask(card, isAtOnce: false) } }
    }
    var onShowOnPinboard: (ItemID) -> Void = { _ in }
    var onAnswer: (CardQuestion, Reply) -> Void = { _, _ in }
    /// Who else can be the answer to a question.
    var others: (CardQuestion) -> CardChoices? = { _ in nil }
    /// What can be done about an answer whose words are gone.
    var lostMenu: (LostWords) -> [NSMenuItem] = { _ in [] }
    /// The words selected on the page, if a fact can be made of them.
    var selectedWords: () -> Passage? = { nil }
    var textSize = PageLook.usualSize {
        didSet {
            guard textSize != oldValue else { return }
            list.refill()
            foot.textSize = textSize
            ownPins.textSize = textSize
        }
    }

    let list: SteadyList<StoryCard.Row>
    let foot = QuestionView()
    private(set) var card: StoryCard?
    let desk: PinboardDesk, taker: TakingView
    /// What the author has in their head about whoever this is, and nothing the book says.
    let ownPins: OwnPinsView
    private let back = FooterButton(), heading = PanelHeading("", .title3), add = FooterButton(), more = FooterButton()

    init(_ desk: PinboardDesk) {
        self.desk = desk
        taker = TakingView(desk)
        ownPins = OwnPinsView(desk, heading: "In your head", margin: PanelHeading.margin)
        (ownPins.most, ownPins.lines) = (.greatestFiniteMagnitude, 8)
        list = SteadyList("Facts and names", height: 52, below: ownPins)
        super.init(nibName: nil, bundle: nil)
        taker.subject = { [weak self] in self?.subject }
        ownPins.taker = taker
        ownPins.onDone = { [weak self] in self?.focus() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Whom something can belong to. Nobody, as long as the author hasn't said if this is a person or a place.
    private var subject: Subject? { card.flatMap { isGone || $0.kinds.isEmpty ? nil : $0.item.map(Subject.item) } }

    override func loadView() {
        back.show("People and places")
        back.image = NSImage(systemSymbolName: "chevron.backward", accessibilityDescription: nil)
        back.imagePosition = .imageLeading
        back.imageHugsTitle = true
        back.contentTintColor = RowLook.quiet
        back.target = self
        back.action = #selector(goBack)
        back.toolTip = "Back to the list  esc"
        back.setAccessibilityLabel("Back to People and places")
        for (button, symbol, tip, action) in [
            (add, "plus", "Add the selected words to this card", #selector(showAdding)), (more, "ellipsis.circle", "More", #selector(showMore)),
        ] {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            button.imagePosition = .imageOnly
            button.contentTintColor = RowLook.quiet
            button.toolTip = tip
            button.setAccessibilityLabel(tip)
            button.target = self
            button.action = action
            button.widthAnchor.constraint(equalToConstant: 28).isActive = true
        }
        more.setAccessibilityIdentifier("CardMore")
        list.canChoose = { $0.leadsOn }
        list.onGo = { [weak self] row, isDone in self?.go(row, isDone) }
        list.menuItems = { [weak self] row in self?.menu(for: row) ?? [] }
        list.cell = { [weak self] row, old in self?.cell(row, old) ?? NSView() }
        list.name = { row in if case .words(let words) = row { words.text } else { nil } }
        list.table.onEscape = { [weak self] in self?.onBack() }
        list.table.setAccessibilityIdentifier("Card")
        foot.onGo = { [weak self] quote in
            // If the sentence was misread, that is said in its row.
            if let row = quote.row { self?.list.choose(row) }
            if self?.card?.question?.asksToChange == true { self?.onWrite(quote.place) } else { self?.onGo(quote.place, true) }
        }
        foot.onAnswer = { [weak self] in self?.onAnswer($0, $1) }
        // Two that don't match may be two people. No button of its own: it is in the "…" above as well.
        foot.more = { [weak self] in
            guard let self, let card, card.question?.asksToChange == true, let apart = card.tellApart else { return [] }
            return [.doing(apart.title) { [weak self] in self?.onCorrect(apart.answer) }]
        }

        view = taker
        foot.translatesAutoresizingMaskIntoConstraints = false
        for part in [back, heading, add, more, list.scroll, foot] as [NSView] { view.addSubview(part) }
        let margin = PanelHeading.margin
        NSLayoutConstraint.activate([
            back.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            back.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin - FooterButton.padding),
            back.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: FooterButton.padding - margin),
            heading.topAnchor.constraint(equalTo: back.bottomAnchor, constant: 6),
            heading.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            heading.trailingAnchor.constraint(equalTo: add.leadingAnchor, constant: -4),
            add.trailingAnchor.constraint(equalTo: more.leadingAnchor),
            more.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: FooterButton.padding - margin),
            add.topAnchor.constraint(equalTo: heading.topAnchor, constant: -2), more.topAnchor.constraint(equalTo: add.topAnchor),
            list.scroll.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 2),
            list.scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), list.scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            list.scroll.bottomAnchor.constraint(equalTo: foot.topAnchor),
            foot.leadingAnchor.constraint(equalTo: view.leadingAnchor), foot.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            foot.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            // In a low window the question scrolls by itself, and some of the card can always be seen.
            foot.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor, multiplier: 0.55),
        ])
    }

    /// - Parameter isAnother: it was just opened. Otherwise it is the same card, which stays where it is.
    func show(_ new: StoryCard, isAnother: Bool) {
        loadViewIfNeeded()
        if isAnother { seen = nil }
        card = new
        isGone = false
        heading.call(new.name)
        heading.say(new.line)
        showAdd(selectedWords())
        more.stand(for: moreItems)
        ownPins.show(subject, named: new.name)
        // Where there is nothing yet, it says how something comes there.
        let hasFacts = new.rows.contains { row in
            switch row { case .words(let words): words.name == nil; case .card, .lost: true; case .heading, .note, .scene, .away, .allScenes: false }
        }
        let canAdd = !hasFacts && subject != nil && desk.session.isEditable
        list.show(new.rows + (canAdd ? [.note("To add one, select words on the page and right-click them.")] : []), isAnother: isAnother)
        let hadKeyboard = foot.hasKeyboard
        ask(new, isAtOnce: isAnother)
        if hadKeyboard, !foot.focus() { focus() }
    }

    private func ask(_ card: StoryCard, isAtOnce: Bool) {
        let question = isAsking ? card.question : nil
        foot.show(question, question.flatMap(others), isAtOnce: isAtOnce)
    }

    var isAddHidden: Bool { add.isHidden }
    private var isGone = false

    func lookAtSelection() { if card != nil, !isGone { showAdd(selectedWords()) } }

    /// The button is there for words the author selected and brought along, and not for those a row just led to.
    private func showAdd(_ words: Passage?) {
        let isKnown = words.map { words in
            card?.rows.contains { if case .words(let row) = $0 { row.passages.contains(words) } else { false } } ?? false
        }
        let isHidden = isKnown != false
        guard add.isHidden != isHidden else { return }
        add.isHidden = isHidden
        if !isHidden { add.fadeIn() }
    }

    /// Whoever this was is no longer found. The card stays until the author leaves it.
    func showGone() {
        guard let card else { return }
        isGone = true
        heading.say("")
        add.isHidden = true
        more.isHidden = true
        list.show([.note("\(card.name) is no longer among the people and places.")])
        ownPins.show(nil)
        foot.show(nil, isAtOnce: false)
    }

    func focus() { if !list.focus() { view.window?.makeFirstResponder(back) } }

    /// Shows all scenes, or only a few again.
    var onAllScenes: (Bool) -> Void = { _ in }

    /// Of a fact that the book says several times, the place that was shown last. Of a scene, which one.
    private var seen: (row: StoryCard.Row.ID, place: Int)?

    /// The next place where the book says the same, or the one before. From a scene it is the next scene they are in. After the last
    /// comes the first again.
    /// - Returns: false if there is none.
    func step(_ isForward: Bool) -> Bool {
        if !isGone, let card, case .scene(let id)? = seen?.row, let now = card.scenes.firstIndex(where: { $0.id == id }) {
            let next = card.scenes[(now + (isForward ? 1 : card.scenes.count - 1)) % card.scenes.count]
            seen = (.scene(next.id), 0)
            // It may be one that isn't on the card.
            if card.rows.contains(where: { $0.id == .scene(next.id) }) { list.choose(.scene(next.id)) }
            onGo(next.place, true)
            return true
        }
        let words = card?.rows.lazy.compactMap { if case .words(let words) = $0, words.id == self.seen?.row { words } else { nil } }.first
        guard !isGone, let words, let seen, !words.alsoAt.isEmpty else { return false }
        let places = [words.place] + words.alsoAt, next = (seen.place + (isForward ? 1 : places.count - 1)) % places.count
        self.seen = (words.id, next)
        onGo(places[next], true)
        return true
    }

    /// The loupe. A name is found everywhere, and a fact where the book says it.
    private func find(_ words: StoryCard.Words) {
        list.choose(words.id)
        if let name = words.name { return onFind(name) }
        if seen?.row != words.id || !step(true) { go(.words(words), true) }
    }

    private func go(_ row: StoryCard.Row, _ isDone: Bool) {
        switch row {
        case .words(let words):
            seen = (words.id, 0)
            onGo(words.place, isDone)
        case .card(let id, _, _): if isDone { onOpen(id) }
        case .scene(let scene):
            seen = (row.id, 0)
            onGo(scene.place, isDone)
        case .allScenes(_, let areShown): if isDone { onAllScenes(!areShown) }
        case .heading, .note, .lost, .away: break
        }
    }

    private func cell(_ row: StoryCard.Row, _ old: NSView?) -> NSView {
        func cell(_ style: WordsCell.Style) -> WordsCell {
            (old as? WordsCell).flatMap { $0.identifier == WordsCell.id(style, textSize) ? $0 : nil } ?? list.table.makeView(withIdentifier: WordsCell.id(style, textSize), owner: nil) as? WordsCell ?? WordsCell(style, textSize)
        }
        switch row {
        case .words(let words):
            // Where a single name stands comes right below it, without the name.
            let cell = cell(words.name != nil && words.line.isEmpty ? .line : words.conclusion == nil ? .quote : .concluded), count = words.alsoAt.count + 1
            let title = count > 1 ? "Show in the book, \(count) places" : "Show in the book"
            let isFading = words.isLater || words.place.isBeingReadAgain
            cell.show(words.text, words.line, tip: words.sentence, spoken: words.spoken, isFading: isFading, find: .init(title: title) { [weak self] in self?.find(words) },
                      menu: { [weak self] in self?.sayings(words) ?? [] }) { [weak self] in self?.go(row, true) }
            return cell
        case .card(_, let name, _):
            let cell = cell(.card)
            cell.show(name, "", tip: name) { [weak self] in self?.go(row, true) }
            return cell
        case .scene(let scene):
            let cell = cell(.quote)
            cell.show(scene.text, scene.line, tip: scene.text, isFading: scene.place.isBeingReadAgain) { [weak self] in self?.go(row, true) }
            return cell
        case .allScenes(let count, let areShown):
            let cell = cell(.line)
            cell.show(areShown ? "Fewer scenes" : "All \(count) scenes", "") { [weak self] in self?.go(row, true) }
            return cell
        case .lost(let words):
            let cell = cell(.quote)
            cell.show(words) { [weak self] in self?.lostMenu(words) ?? [] }
            return cell
        case .heading(let words), .note(let words), .away(let words, _):
            var isHeading = false
            if case .heading = row { isHeading = true }
            let cell = old as? RemarkCell ?? RemarkCell(isHeading: isHeading)
            cell.show(words)
            return cell
        }
    }

    // MARK: What the author can say

    private func menu(for row: StoryCard.Row) -> [NSMenuItem] {
        switch row {
        case .heading, .note, .away: return []
        case .scene: return [.doing("Go to these words") { [weak self] in self?.go(row, true) }]
        case .allScenes(let count, let areShown): return [.doing(areShown ? "Show fewer scenes" : "Show all \(count) scenes") { [weak self] in self?.go(row, true) }]
        case .lost(let words): return lostMenu(words)
        case .card: return [.doing("Open the card") { [weak self] in self?.go(row, true) }]
        case .words(let words):
            let sayings = sayings(words)
            return [.doing("Go to these words") { [weak self] in self?.go(row, true) }] + (sayings.isEmpty ? [] : [.separator()]) + sayings
        }
    }

    /// What the author can say about words, for the button beside them. Where they are is for the loupe.
    private func sayings(_ words: StoryCard.Words) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        if !words.kinds.isEmpty {
            let about = NSMenuItem(title: "This is about", action: nil, keyEquivalent: "")
            about.submenu = NSMenu()
            about.submenu?.items = kinds(words.kinds, words.passages, words.conclusion)
            items.append(about)
        }
        return items + words.corrections.map { correction in
            NSMenuItem.doing(correction.title, symbol: words.name == nil ? nil : "person.2.slash") { [weak self] in self?.onCorrect(correction.answer) }
        }
    }

    private func kinds(_ kinds: [StoryCard.Choice], _ passages: [Passage], _ conclusion: Conclusion? = nil) -> [NSMenuItem] {
        guard let id = card?.item else { return [] }
        return kinds.map { choice in
            NSMenuItem.doing(choice.title, isChosen: choice.isChosen) { [weak self] in self?.onCorrect(.facts(passages.map { .fact($0, of: id, choice.kind, conclusion) })) }
        }
    }

    /// What the add button offers, or why it can't offer anything.
    var addingItems: [NSMenuItem] {
        func remark(_ words: String) -> [NSMenuItem] { [NSMenuItem(title: words, action: nil, keyEquivalent: "")] }
        guard let card, !card.kinds.isEmpty else { return remark("First say if this is a person or a place") }
        guard let words = selectedWords() else { return [] }
        return [.sectionHeader(title: "Add “\(words.short)” to")] + kinds(card.kinds, [words])
    }

    @objc private func showAdding() { NSMenu.open(addingItems, below: add) }
    @objc private func showMore() { NSMenu.open(moreItems, below: more) }

    private var moreItems: [NSMenuItem] {
        let corrections = (card?.corrections ?? []).map { correction in
            NSMenuItem.doing(correction.title) { [weak self] in
                guard let self else { return }
                switch correction.answer {
                case .sameAs, .teller: onChoose(correction.answer, more, more.bounds)
                default: onCorrect(correction.answer)
                }
            }
        }
        // Who has no name of their own has no corrections either.
        let rename = onRename.flatMap { rename in card?.item.map { id in [NSMenuItem.doing("Rename everywhere…", symbol: "pencil") { rename(id) }] } } ?? []
        guard desk.session.isEditable, let subject else { return rename + corrections }
        let show = NSMenuItem.doing(Pinboard.showTitle) { [weak self] in self?.onShowOnPinboard(ItemID(subject.uuid)) }
        return rename + [show] + (corrections.isEmpty ? [] : [.separator()]) + corrections
    }

    @objc private func goBack() { onBack() }
    override func cancelOperation(_ sender: Any?) { onBack() }
}

extension Passage {
    /// The words, or the beginning of them, for a menu.
    var short: String { quote.string.count > 32 ? quote.string.prefix(30) + "…" : quote.string }
}
