import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession
import StoryCards
import StoryFacts
import StoryReading

/// People and places in the panel on the right: the list, or one card in its place.
///
/// Nothing here knows more than the reader. It turns the reading into a list and a card, and what the author says into
/// answers, which are decisions in the project like any other. So undo and versions hold for them without more ado.
///
/// While the author writes, nothing here moves, changes or asks. It comes up to date when they turn to it, with the
/// pointer or the keyboard, and not before.
final class PeopleController: NSViewController {
    /// Nil in a project that can only be looked at.
    let reader: BookReader?
    private let session: ProjectSession
    let listPage = PeopleListPage(), cardPage = CardPage()
    /// What a section is called in the sidebar.
    var chapter: (SectionID) -> String = { _ in "" }
    var onGo: (ProjectSession.Place, _ isDone: Bool) -> Void = { _, _ in }
    var onLeave: () -> Void = {}
    /// Before anything is kept, so that a letter being composed and the last words typed are in the book first.
    var beforeKeeping: () -> Void = {}

    /// The section the author is at.
    var place: () -> SectionID? = { nil }

    /// Whether it can be seen. What nobody looks at is not worked out.
    var isShown = false {
        didSet {
            guard isShown != oldValue else { return }
            isTurnedTo = false
            // It never opens by itself, so the author just did.
            turnTo()
        }
    }
    /// Whether the author is busy here and not on the page.
    private(set) var isTurnedTo = false
    private var isPointedAt = false, isKeeping = false
    /// Where the author was when they turned here. What comes later in the story stays where it is while they are here.
    private var point: SectionID?
    /// The card that is open, under the identity it was opened with.
    private(set) var open: ItemID?
    private var visit = CardVisit()
    private var refreshing: DispatchWorkItem?
    /// The first reading takes a moment. Nothing is said about it before it has taken a while.
    private var isSlow = false

    init(_ session: ProjectSession, model: ReadingModel?) {
        self.session = session
        reader = session.isEditable ? BookReader(session, model: model) : nil
        super.init(nibName: nil, bundle: nil)
        reader?.observe(self) { [weak self] _ in self?.refreshSoon() }
        session.observe(self) { [weak self] in self?.projectChanged(from: $0.previous) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        view = NSView()
        for page in [listPage, cardPage] as [NSViewController] {
            addChild(page)
            page.view.frame = view.bounds
            page.view.autoresizingMask = [.width, .height]
            view.addSubview(page.view)
        }
        cardPage.view.isHidden = true
        view.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp, .inVisibleRect], owner: self))
        listPage.list.table.onFocus = { [weak self] in self?.turnTo() }
        cardPage.list.table.onFocus = { [weak self] in self?.turnTo() }
        cardPage.onLeave = { [weak self] in self?.onLeave() }
        listPage.onOpen = { [weak self] entry in self?.openCard(entry.id) }
        listPage.onLeave = { [weak self] in self?.onLeave() }
        listPage.onButton = { [weak self] button in if button == .pause { self?.reader?.pause() } else { self?.reader?.resume() } }
        cardPage.onBack = { [weak self] in self?.closeCard() }
        cardPage.onOpen = { [weak self] id in self?.openCard(id) }
        cardPage.onGo = { [weak self] place, isDone in self?.go(to: place, isDone) }
        cardPage.onCorrect = { [weak self] answer in self?.correct(answer) }
        listPage.lostMenu = { [weak self] in self?.menu(for: $0) ?? [] }
        cardPage.lostMenu = { [weak self] in self?.menu(for: $0) ?? [] }
        cardPage.onAnswer = { [weak self] question, reply in self?.answer(question, reply) }
        Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isSlow = true
                if self?.reader?.reading == nil { self?.refresh() }
            }
        }
    }

    var textSize = PageLook.usualSize {
        didSet {
            listPage.textSize = textSize
            cardPage.textSize = textSize
        }
    }

    func focus() {
        turnTo()
        if cardPage.view.isHidden { listPage.focus() } else { cardPage.focus() }
    }

    // MARK: Being still while they write

    /// The author is here now, so everything comes up to date and goes on doing so.
    func turnTo() {
        guard isShown, !isTurnedTo else { return }
        isTurnedTo = true
        visit.comeBack()
        point = place()
        refresh()
    }

    /// The caret moved on the page. With the pointer or the keyboard still here, they only looked something up.
    func turnAway() { if !isPointedAt, !hasKeyboard { isTurnedTo = false } }

    private func projectChanged(from previous: Project) {
        // An answer, or taking one back, is no writing. Writing counts for more than a pointer that was left lying here.
        guard isTurnedTo, !isKeeping, !hasKeyboard, session.project.sections != previous.sections else { return }
        isTurnedTo = false
    }

    override func mouseEntered(with event: NSEvent) { pointed() }
    override func mouseMoved(with event: NSEvent) { pointed() }
    override func mouseExited(with event: NSEvent) {
        isPointedAt = false
        turnAway()
    }

    func pointed() {
        isPointedAt = true
        turnTo()
        // They may have selected other words with the pointer lying here.
        if open != nil { cardPage.lookAtSelection() }
    }

    // MARK: Following the reading

    /// The reading tells of every letter and every paragraph. The list can wait until the hands rest.
    private func refreshSoon() {
        guard isTurnedTo, refreshing == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        refreshing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func refresh() {
        refreshing?.cancel()
        refreshing = nil
        guard isTurnedTo else { return }
        loadViewIfNeeded()
        let words = reader.map { ReadingWords($0.reading, $0.progress, isPaused: $0.isPaused, language: LanguageChoices.name) } ?? .onlyLooking
        if reader == nil || reader?.reading != nil || isSlow { listPage.show(CastList(reader?.reading, words, lost: reader?.lostAnswers ?? [], chapter: chapter), words) }
        if open != nil { showCard() }
    }

    private func showCard(isAnother: Bool = false) {
        guard let open, let reader, let reading = reader.reading else { return }
        guard let card = StoryCard(
            open, in: reading, questions: visit.questions(of: reader.questions(about: open)), lost: reader.lostAnswers, at: point, follow: reader.place, chapter: chapter
        ) else {
            if cardPage.view.isHidden { closeCard() } else { cardPage.showGone() }
            return
        }
        visit.show(card)
        cardPage.show(card, isAnother: isAnother || cardPage.view.isHidden)
        turn(to: cardPage)
    }

    // MARK: The list and the card

    func openCard(_ id: ItemID) {
        turnTo()
        open = id
        visit.open()
        showCard(isAnother: true)
        listPage.list.choose(reader?.reading.map { .entry($0.current(id)) })
    }

    private func closeCard() {
        open = nil
        turn(to: listPage)
    }

    private var hasKeyboard: Bool { (view.window?.firstResponder as? NSView)?.isDescendant(of: view) == true }

    /// The keyboard goes along. A card that was open the last time comes only once the book is read, and they may be here
    /// by then.
    private func turn(to page: NSViewController) {
        guard page.view.isHidden else { return }
        let hadKeyboard = hasKeyboard
        for other in [listPage, cardPage] as [NSViewController] where other !== page { other.view.isHidden = true }
        page.view.isHidden = false
        if hadKeyboard { focus() }
        page.view.fadeIn()
    }

    // MARK: What the author does

    private func go(to place: StoryCard.Place, _ isDone: Bool) {
        // They may have written since the card was made.
        guard let passage = place.passage, let section = session.project.sections[place.section],
              session.project.stillReads(passage), let range = PagePlaces(section).range(of: passage) else {
            if isDone { NSSound.beep() }
            return reader.map { _ in refresh() } ?? ()
        }
        onGo(.init(section: section.id, range: range), isDone)
    }

    private func answer(_ question: CardQuestion, _ reply: Reply) {
        keep { try reader?.answer(question.question, reply) }
    }

    private func correct(_ answer: StoryCard.Correction.Answer) {
        keep {
            switch answer {
            case .facts(let answers): try reader?.keep(answers)
            case .who(let answer): try reader?.keep(answer)
            }
        }
    }

    /// What the author said still stands, and only they can say what becomes of it.
    private func menu(for lost: LostWords) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        if !lost.answer.canMove {
            // There is nobody to say it about.
        } else if let words = cardPage.selectedWords() {
            items.append(.doing("Use “\(words.short)” instead") { [weak self] in self?.keep { try self?.reader?.move(lost.answer, to: words) } })
        } else {
            items.append(NSMenuItem(title: "To use other words, select them on the page", action: nil, keyEquivalent: ""))
        }
        if let place = lost.place, let section = lost.section.flatMap({ session.project.sections[$0] }), let range = PagePlaces(section).range(of: place) {
            items.append(.doing(place.range.isEmpty ? "Go to where they were" : "Go to the words") { [weak self] in
                self?.onGo(.init(section: section.id, range: range), true)
                self?.onLeave()
            })
        }
        return items + (items.isEmpty ? [] : [.separator()]) + [.doing("Let go of this answer") { [weak self] in self?.keep { try self?.reader?.forget(lost.id) } }]
    }

    private func keep(_ work: () throws -> Void) {
        beforeKeeping()
        turnTo()
        isKeeping = true
        defer { isKeeping = false }
        do { try work() } catch AnswerProblem.wordsChanged {
            cardPage.foot.sayWordsChanged()
            NSSound.beep()
        } catch { NSSound.beep() }
        refresh()
    }
}

extension NSView {
    /// For a page that takes the place of another.
    func fadeIn() {
        guard window?.isVisible == true, !Motion.isReduced else { return alphaValue = 1 }
        alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, 0.25)
            animator().alphaValue = 1
        }
    }
}
