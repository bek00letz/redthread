import AppKit
import ProjectModel
import ProjectSession
import UniformTypeIdentifiers
import WordFiles
import WordOpening

/// What a project has to do with Word files: looking over where it came from, and saving it as one.
extension ProjectWindowController {
    // MARK: Looking over

    @objc func lookOverChapters(_ sender: Any?) {
        guard versions == nil, lookOver == nil, let arrival, let window else { return }
        split.putAway()
        let arrangement = Arrangement(session.project, findings: arrival.findings, folders: session.folders, besides: session)
        let lookOver = LookOverController(arrangement, report: arrival.report, from: arrival.source)
        self.lookOver = lookOver
        lookOver.onLeave = { [weak self] in self?.leaveLookOver() }
        lookOver.onFinish = { [weak self] in self?.takeOver(arrangement) }
        let toolbar = LookOverToolbar(lookOver, finish: "Done", tip: "Change the book and go back to writing")
        lookOverToolbar = toolbar
        exchange(lookOver, toolbar.make(), in: window)
        window.subtitle = "Chapters and scenes"
        lookOver.focus()
    }

    private func takeOver(_ arrangement: Arrangement) {
        guard let lookOver else { return }
        guard arrangement.isChanged else { return leaveLookOver() }
        lookOver.isBusy = true
        let place = split.editor.flatMap(\.selection)
        Task {
            do {
                let after = try await session.adopt(
                    arrangement.project, insteadOf: arrangement.base, name: "Change chapters and scenes",
                    keeping: "Before changing chapters and scenes", at: place
                )
                lookOver.isBusy = false
                leaveLookOver()
                if let after { split.go(to: after) }
                say(.rearranged)
            } catch {
                lookOver.isBusy = false
                if let window { VersionFailure(error).words(.arranging, app: Product.name).show(on: window) }
            }
        }
    }

    /// The writing was only out of sight, so it is on the same line as before.
    private func leaveLookOver() {
        guard lookOver != nil else { return }
        lookOver = nil
        lookOverToolbar = nil
        showWriting()
    }

    // MARK: Saving as a Word file

    @objc func exportWord(_ sender: Any?) {
        guard let window, window.attachedSheet == nil else { return }
        split.editor?.finishTyping()
        split.afterHoles("Export") { [weak self] in self?.chooseWordFile(on: window) }
    }

    private func chooseWordFile(on window: NSWindow) {
        let panel = NSSavePanel(), choices = ExportChoices()
        panel.allowedContentTypes = [OpenableFiles.word]
        panel.nameFieldStringValue = window.title
        panel.prompt = "Export"
        panel.message = "Save the book as a Word file. Your project stays as it is."
        panel.accessoryView = choices.view
        panel.isExtensionHidden = false
        panel.beginSheetModal(for: window) { [weak self] answer in
            guard answer == .OK, let url = panel.url else { return }
            choices.remember()
            self?.export(to: url, choices.options)
        }
    }

    private func export(to url: URL, _ options: WordExport.Options) {
        let name = url.deletingPathExtension().lastPathComponent
        Task {
            let package = await session.snapshot()
            do {
                let made = try await Task.detached(priority: .userInitiated) {
                    let made = try WordExport.make(from: package.project, options: options, picture: package.picture)
                    try made.data.write(to: url, options: .atomic)
                    return made
                }.value
                say(.exported(name, url))
                if let window, let words = made.surprises(in: name) { words.show(on: window) }
            } catch {
                let problem = MessageError(saving: error, name: name)
                if let window { Explanation(problem.title, problem.needsCopy ? "You can’t write in that folder. Choose another one." : problem.advice).show(on: window) }
            }
        }
    }
}

/// What can be chosen when saving a Word file. Everything private is off each time, whatever was chosen before.
final class ExportChoices: NSObject {
    private static let paperKey = "WordPaper", signKey = "WordSceneBreak"
    private static let papers: [(page: WordExport.Options.Page, name: String)] = [(.a4, "A4"), (.letter, "US Letter")]
    /// Every one of these is understood when the file is opened here again.
    static let signs = ["* * *", "***", "#", "⁂"]

    private let paper = NSPopUpButton(), sign = NSPopUpButton()
    private let titles = NSButton(checkboxWithTitle: "Scene titles", target: nil, action: nil)
    private let notes = NSButton(checkboxWithTitle: "Private notes", target: nil, action: nil)
    private let decisions = NSButton(checkboxWithTitle: "Decisions about the story", target: nil, action: nil)
    let view: NSView

    override init() {
        let usual = WordExport.Options(), defaults = UserDefaults.standard
        paper.addItems(withTitles: Self.papers.map(\.name))
        paper.selectItem(withTitle: defaults.string(forKey: Self.paperKey) ?? "")
        if paper.selectedItem == nil { paper.selectItem(at: Self.papers.firstIndex { $0.page == usual.page } ?? 0) }
        sign.addItems(withTitles: Self.signs)
        sign.selectItem(withTitle: defaults.string(forKey: Self.signKey) ?? "")
        if sign.selectedItem == nil { sign.selectItem(withTitle: usual.sceneBreak) }
        let never = NSTextField(wrappingLabelWithString: WordExport.neverIncluded)
        never.font = .preferredFont(forTextStyle: .subheadline)
        never.textColor = .secondaryLabelColor
        never.isSelectable = false
        never.widthAnchor.constraint(equalToConstant: 300).isActive = true
        func name(_ words: String, _ control: NSView) -> NSTextField {
            control.setAccessibilityLabel(words)
            return NSTextField(labelWithString: words + ":")
        }
        let grid = NSGridView(views: [
            [name("Paper", paper), paper], [name("Between scenes", sign), sign], [NSTextField(labelWithString: "Also include:"), titles],
            [NSGridCell.emptyContentView, notes], [NSGridCell.emptyContentView, decisions], [NSGridCell.emptyContentView, never],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.translatesAutoresizingMaskIntoConstraints = false
        let back = NSView()
        back.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: back.topAnchor, constant: 16), grid.bottomAnchor.constraint(equalTo: back.bottomAnchor, constant: -16),
            grid.centerXAnchor.constraint(equalTo: back.centerXAnchor), back.widthAnchor.constraint(greaterThanOrEqualTo: grid.widthAnchor, constant: 40),
        ])
        back.setFrameSize(back.fittingSize)
        view = back
        super.init()
    }

    var options: WordExport.Options {
        var options = WordExport.Options(page: Self.papers[max(0, paper.indexOfSelectedItem)].page)
        options.sceneBreak = sign.titleOfSelectedItem ?? options.sceneBreak
        options.includesSceneTitles = titles.state == .on
        options.includesPrivateNotes = notes.state == .on
        options.includesDecisions = decisions.state == .on
        return options
    }

    func remember() {
        UserDefaults.standard.set(paper.titleOfSelectedItem, forKey: Self.paperKey)
        UserDefaults.standard.set(sign.titleOfSelectedItem, forKey: Self.signKey)
    }
}
