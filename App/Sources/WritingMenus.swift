import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// A menu that depends on the project in front: what it can hold, and how its text can look.
///
/// Every item comes from the project's form. A new form, or a new row in one, needs nothing here.
///
/// Whoever shows the menu keeps this, because a menu does not hold on to its delegate.
final class WritingMenu: NSObject, NSMenuDelegate {
    enum Kind { case adding, section, format, view, kind }

    /// What the items were made from. They are made again only when this differs.
    private struct Source: Equatable {
        var form: FormID
        var existing: Set<SectionRole> = []
        var labels: [SceneLabel] = []
        var usesLabels = false
        var hasHoles = false
        var elements: [ProjectForm.TextElement] = []
    }

    private let kind: Kind
    private var source: Source?
    private let language = LanguageMenu()
    private let tellers = TellerMenu()
    /// The item the tellers are behind, in the menu bar.
    private var told: NSMenuItem?
    let menu: NSMenu

    init(_ kind: Kind, title: String) {
        self.kind = kind
        menu = NSMenu(title: title)
        super.init()
        menu.delegate = self
        menuNeedsUpdate(menu)
    }

    /// AppKit asks before the menu opens, and before it looks here for a shortcut.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let split = ProjectSplitController.inFront, project = split?.session.project, form = ProjectForm.named(project?.form ?? .novel)
        var new = Source(form: form.id)
        if kind == .section || kind == .view, let project {
            new.labels = project.labels
            new.usesLabels = split?.usesLabels ?? false
        }
        if kind == .view { new.hasHoles = split?.inspector.hasHoles ?? false }
        if kind == .format { new.elements = split?.editor?.elements ?? form.elements }
        if kind == .adding || kind == .section, let project { new.existing = Set(form.offers.filter { project.existing($0) != nil }.map(\.role)) }
        // Without anything behind it the item is grey, as long as nobody tells what is selected.
        defer { told?.submenu = split?.canSayTeller == true ? tellers.menu : nil }
        if new == source { return }
        source = new
        told?.submenu = nil
        told = kind == .section ? Self.toldBy() : nil
        // The languages move into the new item, and a menu can only be in one.
        for item in menu.items where item.submenu === language.menu { item.submenu = nil }
        menu.items = switch kind {
        case .adding: adding(form, new.existing)
        case .section: adding(form, new.existing) + [.separator()] + Self.rowCommands(for: nil, new.labels, areUsed: new.usesLabels, told: told) + [.separator()] + moving
        case .format: looks(form, new.elements)
        case .kind: Self.kinds(form.id)
        case .view: MainMenu.view(rows: new.usesLabels ? Self.shownRows(new.labels) : [], hasHoles: new.hasHoles)
        }
        // A button that opens a menu takes the first item put into it for its own title, and hides it.
        menu.items.first?.isHidden = false
    }

    /// What the project can be. The line on an empty page has the same.
    private static func kinds(_ current: FormID) -> [NSMenuItem] {
        ProjectForm.choices(with: current).map { form in
            let item = MainMenu.item(SectionNames.name(of: form), #selector(ProjectWindowController.setKind(_:)))
            item.representedObject = form
            return item
        }
    }

    // MARK: Adding

    /// What can be added. The Section menu has everything there is to do, so it also leads to what exists already. The
    /// button is only for adding, and a scene has a button of its own beside it.
    private func adding(_ form: ProjectForm, _ existing: Set<SectionRole>) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        for zone in [OutlineZone.body, .front, .back] {
            let offers = form.offers.filter { $0.zone == zone && (kind == .section || !existing.contains($0.role)) }
            if offers.isEmpty { continue }
            // What the book is told in needs no heading.
            if zone != .body { items.append(.sectionHeader(title: SectionNames.name(of: zone))) }
            for offer in offers {
                let isUsual = offer == form.usualSection
                items.append(item(offer, isUsual: isUsual, exists: existing.contains(offer.role)))
                if isUsual, form.usesScenes, kind == .section {
                    items += [Self.newScene(), Self.setLoose()]
                }
            }
        }
        return items
    }

    private func item(_ offer: ProjectForm.Offer, isUsual: Bool, exists: Bool) -> NSMenuItem {
        let name = SectionNames.name(of: offer.role).lowercased()
        // There is one dedication. If it is there already, the item leads to it.
        let title = exists ? "Go to \(name)" : offer.isSingle ? "Add \(name)" : "New \(name)"
        let item = MainMenu.item(
            title, #selector(ProjectSplitController.addSection(_:)), isUsual ? "n" : "", isUsual ? [.command, .shift] : []
        )
        item.representedObject = offer
        return item
    }

    static let sceneSymbol = "rectangle.split.1x2"

    static func newScene() -> NSMenuItem {
        MainMenu.item("New scene", #selector(ProjectSplitController.newScene(_:)), "n", [.command, .option])
    }

    static func setLoose() -> NSMenuItem {
        MainMenu.item("Set as loose scene", #selector(ProjectSplitController.setAsLooseScene(_:)))
    }

    // MARK: Rows

    /// Moving is not among them: rows are dragged, or go step by step with the keyboard (`RowStep`).
    /// - Parameters:
    ///   - row: the one the menu was opened on, or nil in the menu bar. `ProjectSplitController.rows(for:)` says which rows are meant.
    ///   - areUsed: whether the book has labels (`Project.usesLabels`). Until then they are behind one item.
    ///   - told: who tells them, if that can be said.
    static func rowCommands(for row: ContentsItem.ID?, _ labels: [SceneLabel], areUsed: Bool, told: NSMenuItem?) -> [NSMenuItem] {
        // Shortcuts belong in the menu bar, not in a menu opened with the mouse.
        func key(_ key: String) -> String { row == nil ? key : "" }
        let items = [
            MainMenu.item("Rename", #selector(ProjectSplitController.renameRow(_:)), key("r"), [.command, .option]),
            MainMenu.item("Delete", #selector(ProjectSplitController.deleteRow(_:))),
        ]
        // The page the author is at is open already, so only a row has this.
        let beside = row == nil ? [] : [openBeside(), Pinboard.showRow(), .separator()]
        for item in beside + items { item.representedObject = row }
        let choices = rowLabels(for: row, labels)
        let told = told.map { [.separator(), $0] } ?? []
        if areUsed { return beside + items + told + [.separator(), .sectionHeader(title: "Label")] + choices }
        let label = NSMenuItem(title: "Label", action: nil, keyEquivalent: "")
        label.submenu = NSMenu(title: "Label")
        label.submenu?.items = choices
        return beside + items + (told.isEmpty ? [.separator()] : told) + [label]
    }

    /// Who tells a chapter by "I".
    static let toldByTitle = "Told by"

    static func toldBy(_ tellers: [NSMenuItem] = []) -> NSMenuItem {
        let item = NSMenuItem(title: toldByTitle, action: nil, keyEquivalent: "")
        if tellers.isEmpty { return item }
        item.submenu = NSMenu(title: toldByTitle)
        item.submenu?.items = tellers
        return item
    }

    static let openBesideTitle = "Open beside"

    private static func openBeside() -> NSMenuItem {
        MainMenu.item(openBesideTitle, #selector(ProjectSplitController.openRowBeside(_:)))
    }

    /// Every label one step away once they are used, because then they are set often.
    private static func rowLabels(for row: ContentsItem.ID?, _ labels: [SceneLabel]) -> [NSMenuItem] {
        let choices = ([nil] + labels).map { label in
            let item = MainMenu.item(label?.name.string ?? "None", #selector(ProjectSplitController.setRowLabel(_:)))
            item.representedObject = RowLabel(row: row, label: label?.id)
            item.image = label.map { LabelMark.image($0.color) }
            return item
        }
        return choices + [editLabels()]
    }

    private static func editLabels() -> NSMenuItem { MainMenu.item("Edit labels…", #selector(ProjectSplitController.editLabels(_:))) }

    /// What the sidebar lists. The View menu and the button at the bottom of the sidebar both show these.
    static func shownRows(_ labels: [SceneLabel]) -> [NSMenuItem] {
        let all = MainMenu.item("All rows", #selector(ProjectSplitController.showEveryRow(_:)))
        return [.sectionHeader(title: "Show in the sidebar"), all] + labels.map { label in
            let item = MainMenu.item("Only “\(label.name.string)”", #selector(ProjectSplitController.showOnly(_:)))
            item.representedObject = label.id
            item.image = LabelMark.image(label.color)
            return item
        }
    }

    /// The same behind the button, with the way to change the labels.
    static func filters(_ labels: [SceneLabel]) -> [NSMenuItem] { shownRows(labels) + [.separator(), editLabels()] }

    private var moving: [NSMenuItem] {
        [
            MainMenu.item("Previous chapter", #selector(ProjectSplitController.showPreviousChapter(_:)), "\u{F700}", [.command, .option]),
            MainMenu.item("Next chapter", #selector(ProjectSplitController.showNextChapter(_:)), "\u{F701}", [.command, .option]),
            MainMenu.item("Choose in the sidebar", #selector(ProjectSplitController.goToSidebar(_:)), "\u{F702}", [.command, .option]),
            MainMenu.item("In my head", #selector(ProjectSplitController.writeInMyHead(_:)), "\u{F703}", [.command, .option]),
        ]
    }

    // MARK: Looks

    /// Bold and italic, for words.
    static func letterStyles() -> [NSMenuItem] {
        [
            MainMenu.item("Bold", #selector(TextStyling.toggleBold(_:)), "b"),
            MainMenu.item("Italic", #selector(TextStyling.toggleItalic(_:)), "i"),
        ]
    }

    /// What a paragraph can be. The menu and the styles behind Aa both show these.
    /// - Parameter elements: those of the form, and more behind them in a page of script inside a book.
    static func elements(_ elements: [ProjectForm.TextElement], of form: ProjectForm) -> [NSMenuItem] {
        elements.enumerated().map { index, element in
            // Ordinary text is 0, and the others count up from there. What isn't always there has no shortcut.
            let item = MainMenu.item(
                element.title, #selector(TextStyling.setTextElement(_:)), index < min(10, form.elements.count) ? "\(index)" : "",
                [.command, .option]
            )
            item.representedObject = element
            return item
        }
    }

    /// Opens the styles at the cursor. The shortcut is not decided yet, and this is the only place that knows it.
    static func showStyles() -> NSMenuItem {
        MainMenu.item("Show text styles", #selector(ProjectWindowController.showStylesAtCursor(_:)), "/")
    }

    /// For the menu of a right click on the page.
    /// - Parameters:
    ///   - canSetLoose: whether words are selected that can wait as a scene of their own.
    ///   - wording: what asks for other words for those that are selected.
    ///   - name: whose name was clicked.
    ///   - adding: what puts the selected words on somebody's card.
    static func pageItems(canSetLoose: Bool = false, wording: NSMenuItem? = nil, name: ItemID? = nil, adding: NSMenuItem? = nil) -> [NSMenuItem] {
        let item = showStyles()
        // Shortcuts belong in the menu bar.
        item.keyEquivalent = ""
        return [wording, adding].compactMap(\.self) + (name.map { [ProjectSplitController.renameEverywhereItem($0)] } ?? []) + (canSetLoose ? [setLoose()] : []) + [item]
    }

    /// Below the others, for a right click on a picture. Deleting it from the text is what the Delete key does.
    static func pictureItems(_ picture: AssetName) -> [NSMenuItem] {
        let item = MainMenu.item("Remove from all versions…", #selector(ProjectWindowController.removeFromAllVersions(_:)))
        item.representedObject = picture
        return [item]
    }

    private func looks(_ form: ProjectForm, _ elements: [ProjectForm.TextElement]) -> [NSMenuItem] {
        let languages = NSMenuItem(title: "Language", action: nil, keyEquivalent: "")
        languages.submenu = language.menu
        return Self.letterStyles() + [.separator()] + Self.elements(elements, of: form) + [.separator(), languages, .separator(), Self.showStyles()]
    }
}

/// Who tells the chapter the author is at, or those that are selected.
private final class TellerMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu(title: WritingMenu.toldByTitle)

    override init() {
        super.init()
        menu.delegate = self
    }

    /// There are no shortcuts here. Not for every key that is pressed.
    func menuHasKeyEquivalent(
        _ menu: NSMenu, for event: NSEvent, target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
        action: UnsafeMutablePointer<Selector?>
    ) -> Bool { false }

    func menuNeedsUpdate(_ menu: NSMenu) { menu.items = ProjectSplitController.inFront.map { $0.tellerItems($0.rows(for: nil)) } ?? [] }
}

/// The languages words can be marked as: that of the text, the likely ones, and every other the Mac knows.
private final class LanguageMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu(title: "Language")

    override init() {
        super.init()
        menu.delegate = self
    }

    /// There are no shortcuts here, and finding the languages reads the whole project. Not for every key that is pressed.
    func menuHasKeyEquivalent(
        _ menu: NSMenu, for event: NSEvent, target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
        action: UnsafeMutablePointer<Selector?>
    ) -> Bool { false }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let split = ProjectSplitController.inFront else { return menu.items = [] }
        let choices = LanguageChoices(split.session.project, in: split.editor?.section)
        menu.items = choice([choices.usual])
        if !choices.likely.isEmpty { menu.items += [.separator()] + choice(choices.likely) }
        if !choices.others.isEmpty {
            let more = NSMenuItem(title: "Other", action: nil, keyEquivalent: "")
            more.submenu = NSMenu(title: "Other")
            more.submenu?.items = choice(choices.others)
            menu.items += [.separator(), more]
        }
    }

    private func choice(_ tags: [LanguageTag]) -> [NSMenuItem] {
        tags.map { tag in
            let item = MainMenu.item(LanguageChoices.name(of: tag), #selector(TextStyling.setTextLanguage(_:)))
            item.representedObject = tag
            return item
        }
    }
}
