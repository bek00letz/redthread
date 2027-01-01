import AppKit
import PinboardPage
import ProjectEditor
import ProjectModel
import ProjectSession
import StoryCards
import StoryFacts
import StoryMemory
import StoryReading
import StoryTime

/// People and places in the panel on the right: the list, or one card in its place.
///
/// Nothing here knows more than the reader. It turns the reading into a list and a card, and what the author says into
/// answers, which are decisions in the project like any other. So undo and versions hold for them without more ado.
///
/// While the author writes, nothing here moves, changes or asks. It comes up to date when they turn to the app, which
/// `WritingAttention` knows, and not before.
final class PeopleController: NSViewController, KeyboardKeeper {
    /// Nil in a project that can only be looked at.
    let reader: BookReader?
    private let modelReading: ModelReading
    private let session: ProjectSession
    let listPage = PeopleListPage(), cardPage: CardPage, apartPage = TellApartPage()
    /// What a section is called in the sidebar.
    var chapter: (SectionID) -> String = { _ in "" }
    /// Shows words on the page. The keyboard stays here.
    var onLook: (ProjectSession.Place) -> Void = { _ in }
    /// Goes to words on the page to change them.
    var onWrite: (ProjectSession.Place) -> Void = { _ in }
    var onLeave: () -> Void = {}
    var onRename: (ItemID) -> Void = { _ in }
    /// See `CardPage.isAsking`.
    var isAsking: Bool {
        get { cardPage.isAsking }
        set { cardPage.isAsking = newValue }
    }
    /// Shows every place a name stands at. What is done afterwards is for the way back.
    var onFind: (String) -> Void = { _ in }
    /// Words of the page are on a card that can't be seen now.
    var onAdded: (_ words: String, _ name: String, ItemID) -> Void = { _, _, _ in }
    /// Brings somebody to the pinboard.
    var onShowOnPinboard: (Subject) -> Void = { _ in }
    /// Before anything is kept, so that a letter being composed and the last words typed are in the book first.
    var beforeKeeping: () -> Void = {}

    /// The section the author is at.
    var place: () -> SectionID? = { nil }

    /// Whether it can be seen. What nobody looks at is not worked out.
    var isShown = false { didSet { if isShown, !oldValue { comeUpToDate() } } }
    /// Where the author was when they turned to the app. What comes later in the story stays where it is while they are here.
    private var point: SectionID?
    /// The card that is open, under the identity it was opened with.
    private(set) var open: Who?
    private var visit = CardVisit()
    private var showsAllScenes = false
    /// What whoever has the card is called and was called, if they were just renamed. They are found again by it, also after an undo.
    private var names: [String] = []
    /// The card that is seen, if it is somebody's or some place's with a name.
    var openName: ItemID? {
        guard let open, !cardPage.view.isHidden, let reading = reader?.reading, let entity = reading.current(open).item.flatMap(reading.entity), entity.isNamed else { return nil }
        return entity.id
    }
    /// Several with one name, as long as the author is telling them apart. Nothing of it is kept yet.
    private(set) var separation: Separation?
    /// Chapters they opened or closed there.
    private var turned: Set<SectionID> = []
    private var refreshing: DispatchWorkItem?
    /// The first reading takes a moment. Nothing is said about it before it has taken a while.
    private var isSlow = false

    init(_ session: ProjectSession, desk: PinboardDesk) {
        self.session = session
        cardPage = CardPage(desk)
        modelReading = ModelReading(session)
        reader = modelReading.bookReader
        super.init(nibName: nil, bundle: nil)
        reader?.observe(self) { [weak self] _ in self?.refreshSoon() }
        modelReading.onChange = { [weak self] in self?.refreshSoon() }
        modelReading.present = { [weak self] in self?.presentAsSheet($0) }
        session.attention.observe(self) { [weak self] in if $0 == .turned { self?.comeUpToDate() } }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        view = NSView()
        for page in pages {
            addChild(page)
            page.view.frame = view.bounds
            page.view.autoresizingMask = [.width, .height]
            view.addSubview(page.view)
        }
        cardPage.view.isHidden = true
        apartPage.view.isHidden = true
        apartPage.onBack = { [weak self] in self?.leaveApart() }
        apartPage.onGo = { [weak self] place, isDone in self?.go(to: place, isDone) }
        apartPage.onSay = { [weak self] person, places in self?.say(person, places) }
        apartPage.onTurn = { [weak self] section in
            self?.turned.formSymmetricDifference([section])
            self?.showApart()
        }
        apartPage.onKeep = { [weak self] in self?.keepApart() }
        cardPage.onLeave = { [weak self] in self?.onLeave() }
        listPage.onOpen = { [weak self] entry in self?.openCard(entry.id) }
        listPage.entryMenu = { [weak self] entry in self?.sameAs(entry) ?? [] }
        listPage.canJoin = { [weak self] one, other in self?.canJoin(one, other) ?? false }
        listPage.onJoin = { [weak self] one, other in self?.join(one, other) }
        cardPage.onChoose = { [weak self] in self?.choose($0, beside: $1, $2) }
        cardPage.onFind = { [weak self] in self?.onFind($0) }
        listPage.onLeave = { [weak self] in self?.onLeave() }
        listPage.carried = { [weak self] in self?.carried($0) }
        cardPage.onShowOnPinboard = { [weak self] id in self?.onShowOnPinboard(.item(id)) }
        listPage.onButton = { [weak self] button in if button == .pause { self?.reader?.pause() } else { self?.reader?.resume() } }
        cardPage.onAllScenes = { [weak self] in
            self?.showsAllScenes = $0
            self?.showCard()
        }
        cardPage.onBack = { [weak self] in self?.closeCard() }
        cardPage.onOpen = { [weak self] id in self?.openCard(.item(id)) }
        cardPage.onGo = { [weak self] place, isDone in self?.go(to: place, isDone) }
        cardPage.onWrite = { [weak self] in self?.go(to: $0, true, isToWrite: true) }
        cardPage.onCorrect = { [weak self] answer in self?.correct(answer) }
        if reader != nil { cardPage.onRename = { [weak self] in self?.onRename($0) } }
        listPage.lostMenu = { [weak self] in self?.menu(for: $0) ?? [] }
        cardPage.lostMenu = { [weak self] in self?.menu(for: $0) ?? [] }
        cardPage.onAnswer = { [weak self] question, reply in self?.answer(question, reply) }
        cardPage.others = { [weak self] question in
            guard let self, let reader, let reading = reader.reading else { return nil }
            return CardChoices(besides: question, reading, session.project, follow: reader.place)
        }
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
            apartPage.textSize = textSize
            if textSize != oldValue { refreshSoon() }
        }
    }

    func focus() {
        session.attention.turned()
        if !apartPage.view.isHidden { apartPage.focus() } else if cardPage.view.isHidden { listPage.focus() } else { cardPage.focus() }
    }

    // MARK: Being still while they write

    private func comeUpToDate() {
        point = place()
        refresh()
    }

    /// The author went somewhere on the page, or selected words there. A card they are at only led them to its words, and
    /// stays as it is.
    func authorMoved() {
        guard isShown, session.attention.allows(.onApp) else { return }
        if !hasKeyboard, !isPointedAt, place() != point { comeUpToDate() } else if open != nil { cardPage.lookAtSelection() }
    }

    private var isPointedAt: Bool { view.window.map { view.visibleRect.contains(view.convert($0.mouseLocationOutsideOfEventStream, from: nil)) } ?? false }

    // MARK: Following the reading

    /// The reading tells of every letter and every paragraph. The list can wait until the hands rest.
    private func refreshSoon() {
        guard isShown, refreshing == nil, session.attention.allows(.onApp) else { return }
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        refreshing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func refresh() {
        refreshing?.cancel()
        refreshing = nil
        guard isShown, session.attention.allows(.onApp) else { return }
        loadViewIfNeeded()
        let words = reader.map { ReadingWords($0.reading, $0.progress, isPaused: $0.isPaused, namesBy: modelReading.namesBy, language: LanguageChoices.name) } ?? .onlyLooking
        if reader == nil || reader?.reading != nil || isSlow { listPage.show(CastList(reader?.reading, words, lost: reader?.lostAnswers ?? [], chapter: chapter), words) }
        listPage.show(modelReading.strip) { [modelReading, textSize] in modelReading.fill($0, $1, scale: textSize / PageLook.usualSize) }
        if let old = separation, let reader, let reading = reader.reading {
            separation = old.goingOn(in: reading, follow: reader.place)
            if separation != nil { return showApart() }
        }
        if open != nil { showCard() }
    }

    private func showCard(isAnother: Bool = false) {
        guard let reader, let reading = reader.reading else { return }
        // The reading knows somebody by their name, and gives another identity to another name.
        if let id = open?.item, let now = names.lazy.compactMap({ reading.found(id, called: $0) }).first { open = .item(now) }
        guard let open, let card = StoryCard(
            of: open, in: reading, questions: visit.questions(of: reading.current(open).item.map(reader.questions) ?? []), lost: reader.lostAnswers, at: point, showsAllScenes: showsAllScenes, follow: reader.place, times: { [counts] in counts[$0] }, chapter: chapter
        ) else {
            if cardPage.view.isHidden { closeCard() } else { cardPage.showGone() }
            return
        }
        visit.show(card)
        cardPage.show(card, isAnother: isAnother || cardPage.view.isHidden)
        turn(to: cardPage)
        count(card)
    }

    /// How often Find finds each name, and the project that was counted in.
    private var counts: [String: Int] = [:], counting: Task<Void, Never>?
    private let finder = BookFinder()

    /// The number beside a name is what Find says, so the two can't differ. It is about the name: who is meant each time, and
    /// where somebody is only "he", nobody has counted.
    private func count(_ card: StoryCard) {
        let names = card.rows.compactMap { if case .words(let words) = $0 { words.name } else { nil } }, project = session.project
        counting?.cancel()
        counting = Task { [weak self, finder] in
            var new: [String: Int] = [:]
            for name in names { new[name] = await finder.find(.name(name), in: project)?.matches.count }
            guard let self, !Task.isCancelled, new != counts, session.attention.allows(.onApp) else { return }
            counts = new
            if !cardPage.view.isHidden { showCard() }
        }
    }

    /// So that somebody can be dragged to the pinboard, or onto whoever they are as well. To the pinboard not before the author
    /// has said if this is a person or a place.
    private func carried(_ entry: CastList.Entry) -> NSPasteboardItem? {
        guard session.isEditable else { return nil }
        let item = if case .known = entry.kind { entry.item.map { cardPage.desk.reader.item(.item($0)) } ?? NSPasteboardItem() } else { NSPasteboardItem() }
        item.setString(entry.name, forType: .ownRow)
        return item
    }

    // MARK: Two who are one

    private func canJoin(_ one: CastList.Entry, _ other: CastList.Entry) -> Bool {
        guard session.isEditable, let reading = reader?.reading else { return false }
        if let one = one.item, let other = other.item { return reading.canBeOne(one, other) }
        return reading.teller(one.id, other.id) != nil
    }

    /// Dropped on each other. Whoever is dropped on the narrator is the narrator.
    private func join(_ one: CastList.Entry, _ other: CastList.Entry) {
        keep {
            if let one = one.item, let other = other.item { return try reader?.join(one, with: other) ?? () }
            if let teller = reader?.reading?.teller(one.id, other.id) { try reader?.keep(teller: .known(teller.who), of: teller.section) }
        }
    }

    private func sameAs(_ entry: CastList.Entry) -> [NSMenuItem] {
        guard session.isEditable, let reading = reader?.reading else { return [] }
        let answer: StoryCard.Correction.Answer? = entry.item.map { .sameAs($0) } ?? reading.sectionToName(entry.id).map { .teller($0) }
        guard let answer, let title = entry.item.map(reading.sameAsTitle) ?? "This is…" else { return [] }
        return [.doing(title) { [weak self] in
            guard let self, let row = listPage.list.rows.firstIndex(where: { $0.entry?.id == entry.id }) else { return }
            choose(answer, beside: listPage.list.table, listPage.list.table.rect(ofRow: row))
        }]
    }

    private let panel = SmallPanel()

    /// Whoever is chosen keeps their name, as when somebody is dropped on them.
    private func choose(_ answer: StoryCard.Correction.Answer, beside view: NSView, _ place: NSRect) {
        guard let reading = reader?.reading else { return NSSound.beep() }
        switch answer {
        case .sameAs(let id):
            let entries = reading.sameAs(id, chapter: chapter)
            guard !entries.isEmpty else { return NSSound.beep() }
            choose(from: entries, reading.sameAsTitle(id) ?? "", beside: view, place) { try $0.join(id, with: $1) }
        case .teller(let section):
            let entries = reading.mayTell(section, chapter: chapter)
            choose(from: entries, "The narrator is…", beside: view, place, new: { try $0.keep(teller: .new($1), of: section) }) { try $0.keep(teller: .known($1), of: section) }
        default: return
        }
    }

    /// Everybody it can be, in a small panel that finds a name.
    /// - Parameter new: what to do with the name of somebody the book doesn't name yet, where that can be.
    private func choose(
        from entries: [CastList.Entry], _ title: String, beside view: NSView, _ place: NSRect, new: ((BookReader, String) throws -> Void)? = nil,
        keep: @escaping (BookReader, ItemID) throws -> Void
    ) {
        let project = session.project, choices = entries.compactMap { entry -> SubjectChoice? in
            guard let subject = entry.item.map(Subject.item) else { return nil }
            var look = SubjectLook(name: entry.name, kind: "", line: entry.line, icon: "questionmark.circle", color: .secondaryLabelColor)
            if case .known(let kind) = entry.kind {
                let known = SubjectLook(found: entry.name, subject, kind.finding, in: project)
                look = SubjectLook(name: entry.name, kind: known.kind, line: entry.line, icon: known.icon, color: known.color)
            }
            return SubjectChoice(subject, look)
        }
        let add = new.map { new in
            { [weak self] (name: String) in
                self?.panel.close()
                self?.keep { try self?.reader.map { try new($0, name) } }
            }
        }
        panel.open(OwnerPage(choices, asking: String(title.dropLast()), spoken: "People and places", add: add) { [weak self] chosen in
            self?.panel.close()
            if let chosen { self?.keep { try self?.reader.map { try keep($0, ItemID(chosen.uuid)) } } }
        }, .beside(place, of: view, .maxY))
    }

    // MARK: Who tells a chapter

    /// Whether `tellerItems` has any for these, without looking at who it could be.
    func canSayTeller(of rows: [SectionID]) -> Bool {
        session.isEditable && reader?.reading != nil && TellerChoices.sections(rows, of: session.project) != nil
    }

    /// For rows of the sidebar: who tells them, and whom the author can choose. Nothing where nobody tells anything, and as long as the
    /// book isn't read.
    /// - Parameter place: runs something where the rows are, for the list of everybody.
    func tellerItems(_ rows: [SectionID], beside place: @escaping (@escaping (NSView, NSRect) -> Void) -> Void) -> [NSMenuItem] {
        guard session.isEditable, let reading = reader?.reading, let choices = TellerChoices(rows, in: reading, session.project, chapter: chapter) else { return [] }
        let sections = choices.sections
        func keep(_ who: BookReader.Teller?) { self.keep { try reader?.keep(teller: who, ofOnly: sections) } }
        let line = NSMenuItem(title: choices.line, action: nil, keyEquivalent: "")
        line.isEnabled = false
        let people = choices.people.map { one in
            let item = NSMenuItem.doing(one.name, isChosen: one.isChosen == true) { keep(.known(one.id)) }
            if one.isChosen == nil { item.state = .mixed }
            return item
        }
        let other = NSMenuItem.doing(choices.people.isEmpty ? "Somebody new…" : "Somebody else…") { [weak self] in
            place { view, place in
                self?.choose(from: choices.everybody, "Told by…", beside: view, place, new: { try $0.keep(teller: .new($1), ofOnly: sections) }) { try $0.keep(teller: .known($1), ofOnly: sections) }
            }
        }
        return [line, .separator()] + people + [other, .separator(), .doing("Let the app work it out", isChosen: choices.isWorkedOut) { keep(nil) }]
    }

    // MARK: The list and the card

    func openCard(_ who: Who) {
        separation = nil
        session.attention.turned()
        point = place()
        open = who
        (names, showsAllScenes) = ([], false)
        visit.open()
        showCard(isAnother: true)
        listPage.list.choose(reader?.reading.map { .entry($0.current(who)) })
    }

    /// Whose name these words are, or the caret is in, whichever of their names it is.
    func name(at place: ProjectSession.Place) -> ItemID? {
        if let found = reader?.name(at: place) { return found }
        // A right click takes "Mika’s" as one word, and only the beginning of it is the name.
        guard !place.range.isEmpty, let text = session.project.sections[place.section]?.plainText as NSString?, text.length >= place.range.upperBound,
              text.substring(with: NSRange(place.range)).rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }
        return reader?.name(at: .init(section: place.section, range: place.range.lowerBound..<(place.range.lowerBound + 1)))
    }

    /// What a menu calls the way to somebody's card. Nil if there is none.
    func cardTitle(_ id: ItemID) -> String? {
        guard let entity = reader?.reading?.entity(id) else { return nil }
        let name = entity.label.count > 32 ? entity.label.prefix(30) + "…" : entity.label
        return isUnclear(entity.id) ? "Which \(name) is this?" : "Show \(name)’s card"
    }

    /// Several have this name, and nobody has said yet which of them is meant here.
    private func isUnclear(_ id: ItemID) -> Bool { reader?.reading?.record.sharedName(of: id)?.rest == id }

    /// From a name on the page. Where it can't be known who that is, it leads to where the author can say so.
    func openCard(named id: ItemID) {
        openCard(.item(id))
        if isUnclear(id) { tellApart(id) }
    }

    /// Whoever has the card may get another name, or the old one back. The card stays with them.
    /// - Parameter names: the new one and the old one.
    func follow(_ id: ItemID, names: [String]) {
        if let open, reader?.reading?.current(open) == .item(id) { self.names = names }
    }

    private func closeCard() {
        separation = nil
        open = nil
        turn(to: listPage)
    }

    private var pages: [NSViewController] { [listPage, cardPage, apartPage] }

    private var hasKeyboard: Bool { (view.window?.firstResponder as? NSView)?.isDescendant(of: view) == true }

    /// The keyboard goes along. A card that was open the last time comes only once the book is read, and they may be here
    /// by then.
    private func turn(to page: NSViewController) {
        guard page.view.isHidden else { return }
        let hadKeyboard = hasKeyboard
        for other in pages where other !== page { other.view.isHidden = true }
        page.view.isHidden = false
        // A list takes it for itself once more when a click in it is done. By then it is out of sight, and `KeyboardDesk` asks here.
        if hadKeyboard { focus() }
        page.view.fadeIn()
    }

    // MARK: What the author does

    private func go(to place: StoryCard.Place, _ isDone: Bool, isToWrite: Bool = false) {
        // They may have written since the card was made.
        guard let passage = place.passage, let section = session.project.sections[place.section],
              session.project.stillReads(passage), let range = PagePlaces(section).range(of: passage) else {
            if isDone { NSSound.beep() }
            return reader.map { _ in refresh() } ?? ()
        }
        (isToWrite ? onWrite : onLook)(.init(section: section.id, range: range))
    }

    private func answer(_ question: CardQuestion, _ reply: Reply) {
        // That there are several says nothing yet about which one is where.
        if reply == .several, let open = open?.item { return tellApart(open) }
        keep { try reader?.answer(question.question, reply) }
    }

    /// For words of the page: whose card they go on, without that card being open, and as what. Nil if there is nobody yet.
    func addingItem(_ words: Passage, in section: SectionID) -> NSMenuItem? {
        guard session.isEditable, let reader, let reading = reader.reading else { return nil }
        let choices = CardChoices(for: words, in: section, reading, session.project, follow: reader.place)
        func kinds(_ choice: CardChoices.Choice, _ title: String) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = NSMenu()
            item.submenu?.items = choice.kinds.map { kind in .doing(kind.title) { [weak self] in self?.add(words, to: choice, as: kind) } }
            return item
        }
        guard let first = choices.all.first else { return nil }
        if choices.all.count == 1 { return kinds(first, "Add to \(first.name)’s card") }
        let item = NSMenuItem(title: "Add to a card", action: nil, keyEquivalent: "")
        item.submenu = NSMenu()
        item.submenu?.items = choices.likely.map { kinds($0, $0.name) } + (choices.likely.isEmpty || choices.others.isEmpty ? [] : [.separator()]) + choices.others.map { kinds($0, $0.name) }
        return item
    }

    /// The author stays on the page. Where the card can be seen it shows the words, and otherwise the bar says where they went.
    private func add(_ words: Passage, to choice: CardChoices.Choice, as kind: StoryCard.Choice) {
        guard keep({ try reader?.keep([.fact(words, of: choice.id, kind.kind, nil)]) }) else { return }
        if !isShown || cardPage.view.isHidden || open.flatMap({ reader?.reading?.current($0) }) != .item(choice.id) { onAdded(words.short, choice.name, choice.id) }
    }

    private func correct(_ answer: StoryCard.Correction.Answer) {
        if case .tellApart(let id) = answer { return tellApart(id) }
        keep {
            switch answer {
            case .facts(let answers): try reader?.keep(answers)
            case .who(let answer): try reader?.keep(answer)
            case .family(let answer): try reader?.keep(answer)
            case .join(let id, let other): try reader?.join(id, with: other)
            case .tellsApart(let section): try reader?.keepApart(section)
            case .tellApart, .sameAs, .teller: break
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
                self?.onWrite(.init(section: section.id, range: range))
            })
        }
        return items + (items.isEmpty ? [] : [.separator()]) + [.doing("Let go of this answer") { [weak self] in self?.keep { try self?.reader?.forget(lost.id) } }]
    }

    /// - Returns: whether it is kept.
    @discardableResult
    private func keep(_ work: () throws -> Void) -> Bool {
        var isKept = false
        beforeKeeping()
        session.attention.turned()
        do {
            try work()
            isKept = true
        } catch AnswerProblem.wordsChanged {
            NSSound.beep()
            refresh()
            if apartPage.view.isHidden { cardPage.foot.sayWordsChanged() } else { apartPage.sayWordsChanged() }
            return false
        } catch { NSSound.beep() }
        refresh()
        return isKept
    }

    // MARK: Several with one name

    /// They asked for this page, and its numbers and Escape are for the keyboard. A click on a button leaves that where it
    /// was, and on the page a number would be written into the book.
    private func tellApart(_ id: ItemID) {
        beforeKeeping()
        session.attention.turned()
        guard let new = reader?.separation(of: id) else { return NSSound.beep() }
        (separation, turned) = (new, [])
        showApart(isAnother: true)
        focus()
    }

    private func showApart(isAnother: Bool = false) {
        guard let separation, let reader, let reading = reader.reading else { return }
        let list = NamesakeList(separation, in: reading, turned: turned, follow: reader.place, chapter: chapter)
        apartPage.show(list, from: cardPage.card?.name ?? separation.name, isAnother: isAnother)
        turn(to: apartPage)
    }

    private func say(_ person: Int, _ places: [Int]) {
        guard let before = separation, let reader, let reading = reader.reading else { return }
        // A chapter that was open stays open, also when everything in it is clear now, and the other way round.
        func open(_ one: Separation) -> Set<SectionID> {
            Set(NamesakeList(one, in: reading, turned: turned, follow: reader.place, chapter: { _ in "" }).rows.compactMap { if case .chapter(let one) = $0, one.isOpen { one.section } else { nil } })
        }
        var after = before
        after.say(person, at: places)
        turned.formSymmetricDifference(open(before).symmetricDifference(open(after)))
        separation = after
        showApart()
    }

    private func keepApart() {
        guard let separation else { return }
        keep {
            let people = try reader?.keep(separation) ?? []
            self.separation = nil
            // Where nothing is unclear any more, there is no card for what was.
            if let open = open?.item, let shared = reader?.reading?.record.sharedName(of: open), shared.rest == open { self.open = .item(people.first ?? open) }
        }
    }

    private func leaveApart() {
        separation = nil
        showCard()
    }
}
