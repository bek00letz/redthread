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
/// them, never a mark while they write, and never one under a name of the book or in a hole. And it takes every click on it.
class CheckedView: NSTextView {
    /// A mark that waits for a pause, with the kind it will be.
    private static let waiting = NSAttributedString.Key("SpellingThatWaits")
    /// A mark that was here before the words around it were checked again.
    private static let former = NSAttributedString.Key("SpellingFromBefore")

    var choices = TypingChoices.shared
    private weak var attention: WritingAttention?
    private weak var knownWords: KnownWords?

    func checks(for session: ProjectSession) {
        attention = session.attention
        knownWords = session.knownWords
        for choice in TypingChoices.Choice.allCases { self[keyPath: choice.key] = choices[choice] }
        NotificationCenter.default.addObserver(self, selector: #selector(choicesChanged), name: TypingChoices.didChange, object: choices)
        session.attention.observe(self) { [weak self] event in
            if event == .rested || event == .turned { self?.showWaitingMarks() }
        }
        session.knownWords.observe(self) { [weak self] in
            if self?.attention?.state != .writing { self?.showWaitingMarks() }
        }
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
