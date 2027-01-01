import AppKit
import ProjectSession

/// What the author chose in the Edit menu about spelling and about what is changed while they type. One set for the whole
/// app: every page, every note, now and after the next start.
@MainActor
final class TypingChoices {
    static let shared = TypingChoices(.standard)
    static let didChange = Notification.Name("TypingChoicesDidChange")

    enum Choice: String, CaseIterable {
        case spelling = "ChecksSpelling", grammar = "ChecksGrammar", corrections = "CorrectsSpelling"
        case quotes = "SmartQuotes", dashes = "SmartDashes", replacements = "ReplacesText"

        @MainActor var key: ReferenceWritableKeyPath<NSTextView, Bool> {
            switch self {
            case .spelling: \.isContinuousSpellCheckingEnabled
            case .grammar: \.isGrammarCheckingEnabled
            case .corrections: \.isAutomaticSpellingCorrectionEnabled
            case .quotes: \.isAutomaticQuoteSubstitutionEnabled
            case .dashes: \.isAutomaticDashSubstitutionEnabled
            case .replacements: \.isAutomaticTextReplacementEnabled
            }
        }

        /// Until the author chooses here, what they set in System Settings for typing holds.
        @MainActor var usual: Bool {
            switch self {
            case .spelling: true
            case .grammar: false
            case .corrections: NSSpellChecker.isAutomaticSpellingCorrectionEnabled
            case .quotes: NSSpellChecker.isAutomaticQuoteSubstitutionEnabled
            case .dashes: NSSpellChecker.isAutomaticDashSubstitutionEnabled
            case .replacements: NSSpellChecker.isAutomaticTextReplacementEnabled
            }
        }
    }

    private let defaults: UserDefaults

    init(_ defaults: UserDefaults) { self.defaults = defaults }

    subscript(choice: Choice) -> Bool {
        get { defaults.object(forKey: choice.rawValue) as? Bool ?? choice.usual }
        set {
            defaults.set(newValue, forKey: choice.rawValue)
            NotificationCenter.default.post(name: Self.didChange, object: self, userInfo: ["choice": choice])
        }
    }
}

/// The text view of every page, note and footnote. It checks spelling the way this app does: as the author chose for all of
/// them, never a mark while they write, and never one under a word the book knows or in a hole. What the author tells it to ignore is
/// kept in the book. And it takes every click on it.
class CheckedView: NSTextView {
    /// A mark that waits for a pause, with the kind it will be.
    private static let waiting = NSAttributedString.Key("SpellingThatWaits")
    /// A mark that was here before the words around it were checked again.
    private static let former = NSAttributedString.Key("SpellingFromBefore")

    var choices = TypingChoices.shared
    private weak var session: ProjectSession?
    private var attention: WritingAttention? { session?.attention }
    private var knownWords: KnownWords? { session?.knownWords }
    /// The words the book ignores, as macOS has them for this view.
    private var handedOver: Set<String> = []
    private weak var openMenu: NSMenu?

    func checks(for session: ProjectSession) {
        self.session = session
        for choice in TypingChoices.Choice.allCases { self[keyPath: choice.key] = choices[choice] }
        NotificationCenter.default.addObserver(self, selector: #selector(choicesChanged), name: TypingChoices.didChange, object: choices)
        session.attention.observe(self) { [weak self] event in
            if event == .rested || event == .turned { self?.showWaitingMarks() }
        }
        session.knownWords.observe(self) { [weak self] change in
            switch change {
            case .names: if self?.attention?.state != .writing { self?.showWaitingMarks() }
            case .ignored: self?.ignoredWordsChanged()
            }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(menuDidSendAction), name: NSMenu.didSendActionNotification, object: nil)
        handOver()
    }

    // MARK: Words to ignore

    /// macOS remembers what is ignored for as long as a text view is there. The book is what counts: each view tells macOS the
    /// words of the book, and whatever macOS has beyond them the author has just ignored. So it makes no difference where
    /// they did it, and nothing here has to know the items in the menus of macOS.
    private func handOver() {
        let words = knownWords?.ignored ?? []
        guard words != handedOver else { return }
        NSSpellChecker.shared.setIgnoredWords(Array(words), inSpellDocumentWithTag: spellCheckerDocumentTag)
        handedOver = words
    }

    func keepIgnoredWords() {
        let new = Set(NSSpellChecker.shared.ignoredWords(inSpellDocumentWithTag: spellCheckerDocumentTag) ?? []).subtracting(handedOver)
        // A book that can't be changed has nowhere to keep them. Then macOS ignores them here, as it does everywhere.
        guard !new.isEmpty, let session, session.isEditable, (try? session.ignoreSpelling(of: new.sorted())) != nil else { return }
        NSSpellChecker.shared.setIgnoredWords(Array(handedOver), inSpellDocumentWithTag: spellCheckerDocumentTag)
    }

    /// In the spelling panel.
    override func ignoreSpelling(_ sender: Any?) {
        super.ignoreSpelling(sender)
        keepIgnoredWords()
    }

    @objc private func menuDidSendAction(_ note: Notification) {
        guard let openMenu, let menu = note.object as? NSMenu else { return }
        if sequence(first: menu, next: \.supermenu).contains(where: { $0 === openMenu }) { keepIgnoredWords() }
    }

    /// The author said it, here or on another page, so it shows at once, also while they write.
    private func ignoredWordsChanged() {
        let lost = handedOver.subtracting(knownWords?.ignored ?? [])
        handOver()
        forgetMarks(in: (marks(Self.waiting, in: all) + marks(.spellingState, in: all)).map(\.range).filter(isRight))
        checkAgain(lost)
    }

    /// Words that are no longer ignored may be mistakes again.
    private func checkAgain(_ words: Set<String>) {
        guard isContinuousSpellCheckingEnabled, !words.isEmpty, let text = textStorage?.string as NSString? else { return }
        let places = words.flatMap { word in
            [text.range(of: word, options: .caseInsensitive), text.range(of: word, options: [.caseInsensitive, .backwards])].filter { $0.length > 0 }
        }
        guard let first = places.first else { return }
        let range = text.paragraphRange(for: places.reduce(first, NSUnionRange))
        checkText(in: range, types: NSTextCheckingResult.CheckingType.spelling.rawValue)
    }

    /// The menu of a right click. On a word the book ignores there is a way back, where "Ignore Spelling" was.
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        openMenu = menu
        let index = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
        if let menu, let item = itemToStopIgnoring(at: index) {
            menu.insertItem(item, at: 0)
            if menu.numberOfItems > 1 { menu.insertItem(.separator(), at: 1) }
        }
        return menu
    }

    func itemToStopIgnoring(at index: Int) -> NSMenuItem? {
        guard isEditable, session?.isEditable == true, let knownWords, let text = textStorage?.string as NSString?, index < text.length else { return nil }
        let word = selectionRange(forProposedRange: NSRange(location: index, length: 0), granularity: .selectByWord)
        // macOS takes "salt-vlenn" for one word when it checks, and for two when it selects.
        let whole = text.rangeOfWhole(word)
        guard let ignored = [whole, word].map(text.substring).first(where: knownWords.isOnlyIgnored) else { return nil }
        let item = NSMenuItem(title: "Stop ignoring spelling", action: #selector(stopIgnoring(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = ignored
        return item
    }

    @objc private func stopIgnoring(_ sender: NSMenuItem) {
        guard let word = sender.representedObject as? String else { return }
        do { try session?.stopIgnoringSpelling(of: word) } catch { NSSound.beep() }
    }

    // MARK: Clicks

    /// AppKit's own text view takes clicks only as far to the right as its column of text goes. In the margin after that the
    /// pointer is still a text cursor, but a click there would go to whatever is behind the page, and the keyboard would stay
    /// where it was.
    override func hitTest(_ point: NSPoint) -> NSView? {
        if let hit = super.hitTest(point) { return hit }
        guard !isHidden, let superview, isMousePoint(convert(point, from: superview), in: bounds) else { return nil }
        return self
    }

    // MARK: Choices

    @objc private func choicesChanged(_ note: Notification) {
        guard let choice = note.userInfo?["choice"] as? TypingChoices.Choice, self[keyPath: choice.key] != choices[choice] else { return }
        self[keyPath: choice.key] = choices[choice]
        if choice == .spelling || choice == .grammar { forget(Self.waiting, in: all) }
    }

    override func toggleContinuousSpellChecking(_ sender: Any?) { choices[.spelling] = !isContinuousSpellCheckingEnabled }
    override func toggleGrammarChecking(_ sender: Any?) { choices[.grammar] = !isGrammarCheckingEnabled }
    override func toggleAutomaticSpellingCorrection(_ sender: Any?) { choices[.corrections] = !isAutomaticSpellingCorrectionEnabled }
    override func toggleAutomaticQuoteSubstitution(_ sender: Any?) { choices[.quotes] = !isAutomaticQuoteSubstitutionEnabled }
    override func toggleAutomaticDashSubstitution(_ sender: Any?) { choices[.dashes] = !isAutomaticDashSubstitutionEnabled }
    override func toggleAutomaticTextReplacement(_ sender: Any?) { choices[.replacements] = !isAutomaticTextReplacementEnabled }

    // MARK: Marks

    private var all: NSRange { NSRange(location: 0, length: textStorage?.length ?? 0) }

    /// The words in the range were checked again, so what waited there is out of date.
    override func handleTextCheckingResults(
        _ results: [NSTextCheckingResult], forRange range: NSRange, types: NSTextCheckingTypes,
        options: [NSSpellChecker.OptionKey: Any], orthography: NSOrthography, wordCount: Int
    ) {
        let judged = NSTextCheckingResult.CheckingType.spelling.rawValue | NSTextCheckingResult.CheckingType.grammar.rawValue
        if types & judged != 0 { forget(Self.waiting, in: range) }
        super.handleTextCheckingResults(
            results, forRange: range, types: types, options: options, orthography: orthography, wordCount: wordCount
        )
        forget(Self.former, in: range)
    }

    /// Every mark comes through here, whoever found it.
    override func setSpellingState(_ value: Int, range: NSRange) {
        guard let layoutManager, attention?.state == .writing else {
            return super.setSpellingState(isRight(range) ? 0 : value, range: range)
        }
        if value == 0 {
            // They are often taken away only to be put back in the same moment.
            for (old, mark) in marks(.spellingState, in: range) { layoutManager.addTemporaryAttribute(Self.former, value: mark, forCharacterRange: old) }
            return super.setSpellingState(0, range: range)
        }
        let wasThere = marks(.spellingState, in: range) + marks(Self.former, in: range)
        if wasThere.contains(where: { $0.range == range && $0.mark == value }) { return super.setSpellingState(value, range: range) }
        layoutManager.addTemporaryAttribute(Self.waiting, value: value, forCharacterRange: range)
    }

    private func showWaitingMarks() {
        for (range, mark) in marks(Self.waiting, in: all) { super.setSpellingState(isRight(range) ? 0 : mark, range: range) }
        forget(Self.waiting, in: all)
        // The names may have become known since.
        for (range, _) in marks(.spellingState, in: all) where isRight(range) { super.setSpellingState(0, range: range) }
    }

    /// For words that are not checked at all.
    func isLeftAlone(_ range: NSRange) -> Bool { false }

    private func isRight(_ range: NSRange) -> Bool { isLeftAlone(range) || isKnown(range) }

    /// Some words are left alone now that were checked before.
    func forgetMarks(in ranges: [NSRange]) {
        for range in ranges {
            for (marked, _) in marks(.spellingState, in: range) { super.setSpellingState(0, range: marked) }
            forget(Self.waiting, in: range)
        }
    }

    private func isKnown(_ range: NSRange) -> Bool {
        guard let knownWords, let text = textStorage?.string as NSString?, range.length > 0, range.upperBound <= text.length else { return false }
        return knownWords.contains(text.substring(with: range))
    }

    private func marks(_ key: NSAttributedString.Key, in range: NSRange) -> [(range: NSRange, mark: Int)] {
        let whole = all, range = NSIntersectionRange(range, whole)
        guard let layoutManager, range.length > 0 else { return [] }
        var found: [(NSRange, Int)] = [], position = range.location
        while position < range.upperBound {
            var here = NSRange()
            let mark = layoutManager.temporaryAttribute(key, atCharacterIndex: position, longestEffectiveRange: &here, in: whole) as? Int
            if let mark, mark != 0 { found.append((here, mark)) }
            position = max(here.upperBound, position + 1)
        }
        return found
    }

    private func forget(_ key: NSAttributedString.Key, in range: NSRange) {
        let range = NSIntersectionRange(range, all)
        if range.length > 0 { layoutManager?.removeTemporaryAttribute(key, forCharacterRange: range) }
    }
}

extension NSString {
    /// The word with everything that hyphens join to it.
    fileprivate func rangeOfWhole(_ word: NSRange) -> NSRange {
        let joined = CharacterSet.letters.union(.nonBaseCharacters).union(CharacterSet(charactersIn: "-\u{2010}\u{2011}'\u{2019}"))
        let before = rangeOfCharacter(from: joined.inverted, options: .backwards, range: NSRange(location: 0, length: word.location))
        let after = rangeOfCharacter(from: joined.inverted, range: NSRange(location: word.upperBound, length: length - word.upperBound))
        let start = before.length == 0 ? 0 : before.upperBound, end = after.length == 0 ? length : after.location
        return NSRange(location: start, length: end - start)
    }
}
