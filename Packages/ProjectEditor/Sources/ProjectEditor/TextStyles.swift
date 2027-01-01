import AppKit
import ProjectModel
import ProjectSession
import ProjectText

/// The style commands, for menus that know nothing of the page. An item for an element or a language carries it as
/// its represented object.
@MainActor @objc public protocol TextStyling {
    func toggleBold(_ sender: Any?)
    func toggleItalic(_ sender: Any?)
    /// `ProjectForm.TextElement`
    func setTextElement(_ sender: Any?)
    /// `LanguageTag`
    func setTextLanguage(_ sender: Any?)
}

extension ProjectForm.TextElement {
    /// What the author reads in the menu.
    public var title: String {
        switch kind {
        case .paragraph: return "Body text"
        case .heading where level ?? 1 > 1: return "Subheading"
        // What somebody calls them who has never seen a script.
        // The one row a book has for a page of script. It begins with what happens.
        case .action where emptied != nil: return "Script"
        case .cue: return "Name"
        case .dialogue: return "Line"
        case .parenthetical: return "Aside"
        case .sceneHeading where shown == .asTyped: return "Setting"
        default:
            // "scene-heading" reads "Scene heading".
            let words = kind.name.string.replacingOccurrences(of: "-", with: " ")
            return words.prefix(1).uppercased() + words.dropFirst()
        }
    }
}

/// The languages offered for marking text, the likely ones first.
@MainActor
public struct LanguageChoices: Equatable {
    /// What the project is written in.
    public let usual: LanguageTag
    /// Languages already marked in the project, and those the Mac is set to.
    public let likely: [LanguageTag]
    /// Every other language the Mac can check the spelling of.
    public let others: [LanguageTag]

    public init(
        _ project: Project, in section: SectionID?, preferred: [String] = Locale.preferredLanguages,
        checked: [String] = NSSpellChecker.shared.availableLanguages
    ) {
        let usual = section.map(project.language(of:)) ?? project.language
        var used: Set<LanguageTag> = []
        for block in project.sections.values.flatMap(\.blocks) {
            if let language = block.header.language { used.insert(language) }
            for case .text(_, let marks) in block.inlines { if let language = marks.language { used.insert(language) } }
        }
        var seen: Set<LanguageTag> = [usual]
        /// British and American English are one language here, unless the author marked one of them.
        let usualCode = Self.code(usual)
        func fresh(_ tags: [LanguageTag]) -> [LanguageTag] {
            tags.filter { seen.insert($0).inserted }.sorted { Self.name(of: $0).localizedStandardCompare(Self.name(of: $1)) == .orderedAscending }
        }
        func tags(_ names: [String]) -> [LanguageTag] {
            // "fr_FR" is plain French, and "fr_CA" stays apart from it.
            names.map { LanguageTag(name: ExactString(Locale.Language(identifier: $0).minimalIdentifier)) }
                .filter { Self.code($0) != usualCode }
        }
        self.usual = usual
        likely = fresh(Array(used)) + fresh(tags(preferred))
        others = fresh(tags(checked))
    }

    private static func code(_ tag: LanguageTag) -> String {
        Locale.Language(identifier: tag.name.string).languageCode?.identifier ?? tag.name.string
    }

    /// In the language of the Mac, such as "French".
    public static func name(of tag: LanguageTag) -> String {
        let name = Locale.current.localizedString(forIdentifier: tag.name.string) ?? tag.name.string
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}

extension NSMenu {
    /// Puts the app's own items into the menu a right click opens on text, below Cut, Copy and Paste.
    func insertBelowPaste(_ own: [NSMenuItem]) {
        let paste = items.lastIndex { $0.action == #selector(NSText.paste(_:)) || $0.action == #selector(NSTextView.pasteAsPlainText(_:)) }
        let start = paste.map { $0 + 1 } ?? items.count
        for (offset, item) in ([.separator()] + own).enumerated() { insertItem(item, at: start + offset) }
    }
}

extension SectionEditor {
    // MARK: Menu items, shown elsewhere

    /// Brings the state of a menu item up to date, as opening its menu would while the author is on the page.
    /// - Returns: whether it can be chosen now.
    public func update(_ item: NSMenuItem) -> Bool {
        switch taker(of: item) {
        case let taker as any NSMenuItemValidation: taker.validateMenuItem(item)
        case let taker as any NSUserInterfaceValidations: taker.validateUserInterfaceItem(item)
        case let taker: taker != nil
        }
    }

    /// Does what a menu item does while the author is on the page.
    public func choose(_ item: NSMenuItem) {
        if let action = item.action, let taker = taker(of: item) { NSApp.sendAction(action, to: taker, from: item) }
    }

    /// The page, or whatever is around it that knows the command.
    public func taker(of action: Selector) -> NSResponder? {
        sequence(first: page as NSResponder, next: \.nextResponder).first { $0.responds(to: action) }
    }

    private func taker(of item: NSMenuItem) -> NSResponder? { item.action.flatMap(taker) }

    /// Brings the selection into view and says where it is, or where the caret is. In the coordinates of `area`.
    public func showSelection() -> (rect: NSRect, area: NSView) {
        let range = page.selectedRange(), visible = { self.page.visibleRect }
        page.scrollRangeToVisible(range)
        guard range.length > 0, let layout = page.layoutManager, let container = page.textContainer else {
            let caret = page.firstRect(forCharacterRange: range, actualRange: nil)
            guard let window = page.window else { return (visible(), page) }
            var place = page.convert(window.convertFromScreen(caret), from: nil)
            // A caret has no width, and a popover takes a place without one for the whole page.
            place.size.width = max(1, place.width)
            return (place, page)
        }
        let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil), origin = page.textContainerOrigin
        let whole = layout.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: origin.x, dy: origin.y)
        // A long selection may reach out of the window on both sides.
        let seen = whole.intersection(visible())
        return (seen.isEmpty ? visible() : seen, page)
    }

    /// Adds the app's own items to the menu a right click opens, below Cut, Copy and Paste.
    public func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at index: Int) -> NSMenu? {
        let holes = page.holeItems(at: index), own = pageMenuItems()
        var items = holes + (holes.isEmpty || own.isEmpty ? [] : [.separator()]) + own
        if let element = page.element(at: page.convert(event.locationInWindow, from: nil))?.element,
           case .picture(let picture) = element.content, session.isEditable, pictures?.isRemoved(picture.asset) != true {
            let own = pictureMenuItems(picture.asset)
            if !own.isEmpty { items += (items.isEmpty ? [] : [.separator()]) + own }
        }
        if !items.isEmpty { menu.insertBelowPaste(items) }
        let first = firstMenuItems()
        for (place, item) in (first + (first.isEmpty ? [] : [.separator()])).enumerated() { menu.insertItem(item, at: place) }
        return menu
    }

    // MARK: Elements

    /// Makes the paragraphs of the selection a heading, a quote, verse and so on.
    func setElement(_ element: ProjectForm.TextElement) {
        changeLooks(element.title) { project, ids, id, range in try project.setElement(element, range, in: id, ids: &ids) }
    }

    /// What the paragraphs here can be made: a little more in a page of script inside a book, so that a mistake there can be
    /// put right.
    public var elements: [ProjectForm.TextElement] { look.form.elements(among: touchedBlocks.map(\.block.kind)) }

    func state(of element: ProjectForm.TextElement) -> NSControl.StateValue {
        let blocks = touchedBlocks.map(\.block), count = blocks.count { element.describes($0.header) }
        return count == 0 ? .off : count == blocks.count ? .on : .mixed
    }

    private var touchedBlocks: [(block: TextBlock, part: Range<Int>)] {
        session.project.sections[section]?.blocks(touching: selection.range) ?? []
    }

    // MARK: Languages

    /// Says which language the selected words are in, or those typed next.
    func setLanguage(_ language: LanguageTag) {
        if selection.range.isEmpty { return setNextLanguage(language) }
        changeLooks("Language") { project, _, id, range in try project.setLanguage(language, range, in: id) }
    }

    func state(of language: LanguageTag) -> NSControl.StateValue {
        let range = selection.range, own = session.project.language(of: section)
        if range.isEmpty {
            return language == languageOfNext ?? touchedBlocks.first?.block.header.language ?? own ? .on : .off
        }
        var isSome = false, isAll = true
        for (block, part) in touchedBlocks where !part.isEmpty {
            storage.enumerateAttribute(.textMarks, in: NSRange(location: part.lowerBound, length: part.count)) { value, _, _ in
                let marked = (value as? AttributeBox<Marks>)?.value.language ?? block.header.language ?? own
                if marked == language { isSome = true } else { isAll = false }
            }
        }
        return isSome ? isAll ? .on : .mixed : .off
    }

    // MARK: Spelling

    /// Words marked as another language are checked in that language, and left alone if the Mac does not know it.
    public func textView(
        _ view: NSTextView, didCheckTextIn range: NSRange, types: NSTextCheckingTypes,
        options: [NSSpellChecker.OptionKey: Any] = [:], results: [NSTextCheckingResult], orthography: NSOrthography,
        wordCount: Int
    ) -> [NSTextCheckingResult] {
        let range = range.intersection(NSRange(location: 0, length: storage.length)) ?? NSRange()
        // A name nobody has heard of, "int." and places. A capital that macOS wants to give them is there already.
        let results = results.filter { result in
            result.resultType != .correction || !NSLocationInRange(result.range.location, range)
                || storage.attribute(.shownInCapitals, at: result.range.location, effectiveRange: nil) == nil
        }
        var foreign: [(range: NSRange, language: LanguageTag)] = []
        storage.enumerateAttributes(in: range) { attributes, run, _ in
            let marks = (attributes[.textMarks] as? AttributeBox<Marks>)?.value
            let block = (attributes[.paragraphTag] as? AttributeBox<ParagraphTag>)?.value.block
            if let language = marks?.language ?? block?.language { foreign.append((run, language)) }
        }
        if foreign.isEmpty { return results }
        let judging: Set<NSTextCheckingResult.CheckingType.RawValue> = [
            NSTextCheckingResult.CheckingType.spelling.rawValue, NSTextCheckingResult.CheckingType.grammar.rawValue,
            NSTextCheckingResult.CheckingType.correction.rawValue,
        ]
        var kept = results.filter { result in
            !judging.contains(result.resultType.rawValue)
                || !foreign.contains { NSIntersectionRange($0.range, result.range).length > 0 }
        }
        guard types & NSTextCheckingResult.CheckingType.spelling.rawValue != 0 else { return kept }
        let checker = NSSpellChecker.shared
        for (run, language) in foreign {
            guard let known = Self.spelling(of: language, among: checker.availableLanguages) else { continue }
            let words = (storage.string as NSString).substring(with: run)
            var start = 0
            while start < run.length {
                let wrong = checker.checkSpelling(
                    of: words, startingAt: start, language: known, wrap: false,
                    inSpellDocumentWithTag: view.spellCheckerDocumentTag, wordCount: nil
                )
                guard wrong.length > 0, wrong.location >= start else { break }
                kept.append(.spellCheckingResult(range: NSRange(location: run.location + wrong.location, length: wrong.length)))
                start = wrong.upperBound
            }
        }
        return kept
    }

    /// The spelling checker's own name for a language: exactly that one, or the same language elsewhere.
    static func spelling(of tag: LanguageTag, among names: [String]) -> String? {
        let name = tag.name.string.replacingOccurrences(of: "-", with: "_"), code = name.prefix { $0 != "_" }
        return names.first { $0 == name } ?? names.first { $0 == code } ?? names.first { $0.hasPrefix(code + "_") }
    }
}
