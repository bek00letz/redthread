import AppKit
import Observation
import ProjectEditor
import ProjectModel
import ProjectSession
import SwiftUI

/// What opens from the word count: the counts of everything around the author with a target for each, and the writing
/// history behind them. Both are looked at for a moment, so they share one popover, which goes when the author writes on.
final class WordsPanel: NSObject, NSPopoverDelegate {
    enum Page { case counts, history }

    private let session: ProjectSession
    private let popover = NSPopover()
    private let model = WordsModel()
    private let pages = WordsPages()
    private var history: HistoryListController?
    private var page = Page.counts
    private var reading: Task<Void, Never>?
    /// All the words there are, also those the history knows nothing about.
    private var total = 0

    /// What the sidebar calls a chapter.
    var name: (SectionID) -> String = { _ in "" }
    var onOpen: (SectionID) -> Void = { _ in }
    /// "Today" is another day now.
    var onNewDay: () -> Void = {}

    init(_ session: ProjectSession) {
        self.session = session
        super.init()
        popover.behavior = .transient
        popover.delegate = self
        model.onAim = { [weak session] target, words in
            guard let session, session.project.words(aimedAt: target) != words else { return }
            do { try session.setTarget(words, for: target) } catch { NSSound.beep() }
        }
        model.onHistory = { [weak self] in self?.show(.history) }
        NotificationCenter.default.addObserver(self, selector: #selector(dayChanged), name: .NSCalendarDayChanged, object: nil)
    }

    func toggle(_ page: Page, from button: NSView) {
        if popover.isShown { return page == self.page ? popover.performClose(nil) : show(page) }
        show(page) { [weak self, weak button] in
            guard let self, let button, button.window != nil else { return }
            popover.contentViewController = pages
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: button.isFlipped ? .minY : .maxY)
        }
    }

    /// - Parameter open: puts the popover on the screen, once there is something in it.
    private func show(_ page: Page, _ open: (() -> Void)? = nil) {
        reading?.cancel()
        guard page == .history else {
            // Made anew, so that nothing typed the last time is still there.
            let holder = NSHostingController(rootView: WordsView(model: model))
            holder.sizingOptions = .preferredContentSize
            return turn(to: page, holder, holder.sizeThatFits(in: NSSize(width: 1000, height: 1000)), open)
        }
        reading = Task { [weak self] in
            guard let days = await self?.readHistory(), let self, !Task.isCancelled, open != nil || popover.isShown else { return }
            let list = HistoryListController()
            list.name = { [weak self] in self?.name($0) ?? "" }
            list.canOpen = { [weak self] in self?.session.project.sections[$0] != nil }
            list.onBack = { [weak self] in self?.show(.counts) }
            list.onOpen = { [weak self] section in
                self?.popover.close()
                self?.onOpen(section)
            }
            fill(list, days)
            history = list
            turn(to: page, list, list.size, open)
        }
    }

    private func turn(to page: Page, _ next: NSViewController, _ size: NSSize, _ open: (() -> Void)?) {
        self.page = page
        if page == .counts { history = nil }
        popover.animates = open != nil || !Motion.isReduced
        pages.show(next, size, isAnimated: open == nil && popover.isShown && !Motion.isReduced)
        open?()
        popover.animates = true
        // The keyboard stays with what is shown. The counts choose by themselves when they open.
        if let history { history.table.window?.makeFirstResponder(history.table) } else if open == nil { next.view.window?.makeFirstResponder(next.view) }
    }

    /// Years of days are put in order away from the main thread. It takes a moment too short to say so.
    private func readHistory() async -> WritingDays {
        let history = session.package.writing, project = session.project
        return await Task.detached { WritingDays(history, in: project) }.value
    }

    private func fill(_ list: HistoryListController, _ days: WritingDays) {
        list.show(
            days, DayWords(today: session.clock.today), gone: WritingDays.gone(from: session.project),
            nothing: WritingDays.nothing(in: session.project, words: total)
        )
    }

    /// Something was undone while the list is open, or a chapter has another name.
    private func refreshHistory() {
        guard page == .history, popover.isShown else { return }
        reading?.cancel()
        reading = Task { [weak self] in
            guard let days = await self?.readHistory(), let self, !Task.isCancelled, let history else { return }
            fill(history, days)
        }
    }

    @objc private func dayChanged() {
        // It can be posted from any thread.
        DispatchQueue.main.async { [weak self] in self?.onNewDay() }
    }

    func popoverDidClose(_ notification: Notification) {
        reading?.cancel()
        history = nil
        pages.clear()
        popover.contentViewController = nil
    }

    /// - Parameter scene: the scene the author is in, if the sidebar lists it.
    func update(_ counts: WordCounts, at section: SectionID?, scene: SceneID?) {
        let project = session.project
        func row(_ target: WordTarget, _ name: String) -> WordsModel.Row {
            WordsModel.Row(
                target: target, name: name, count: (counts.words(in: target) ?? 0).formatted(), aim: project.words(aimedAt: target)
            )
        }
        var rows: [WordsModel.Row] = []
        if let section = section.flatMap({ project.sections[$0] }) {
            rows.append(row(.section(section.id), SectionNames.pointing(at: section)))
            if let scene { rows.append(row(.scene(scene), "This scene")) }
        }
        rows.append(row(.book, "The \(SectionNames.whole(project.form))"))
        let today = session.package.writing.words(on: session.clock.today)
        rows.append(.init(target: .day, name: "Today", count: WordLine.today(today), aim: project.words(aimedAt: .day)))
        if rows != model.rows { model.rows = rows }
        total = counts.words(in: .book) ?? 0
        refreshHistory()
        if model.isEditable != session.isEditable { model.isEditable = session.isEditable }
    }
}

@Observable
final class WordsModel {
    struct Row: Hashable, Identifiable {
        let target: WordTarget
        let name: String
        let count: String
        let aim: Int?
        var id: WordTarget { target }
    }

    var rows: [Row] = []
    var isEditable = true
    @ObservationIgnored var onAim: (WordTarget, Int?) -> Void = { _, _ in }
    @ObservationIgnored var onHistory: () -> Void = {}
}

struct WordsView: View {
    let model: WordsModel

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 8) {
            GridRow {
                Text("Words")
                Text("")
                Text("Target").gridColumnAlignment(.trailing)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
            ForEach(model.rows) { row in
                GridRow {
                    if row.target == .day {
                        TodayButton(row: row, action: model.onHistory).gridCellColumns(2)
                    } else {
                        Text(row.name)
                        Text(row.count).monospacedDigit().foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    }
                    AimField(row: row, isEditable: model.isEditable) { model.onAim(row.target, $0) }
                }
                .help(row.target == .day ? "Opens the writing history. Words you typed, dictated or deleted count. Pasted, cut and moved words don’t." : "")
            }
        }
        .lineLimit(1)
        .padding(16)
        .frame(minWidth: 300)
        .fixedSize()
    }
}

/// What was written today, and the way to the days before.
private struct TodayButton: View {
    let row: WordsModel.Row
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(row.name)
                Image(systemName: "chevron.forward").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Text(row.count).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityLabel("\(row.name), \(row.count)")
        .accessibilityHint("Opens the writing history")
    }
}

/// A whole row that is a button. What answers the pointer reaches past the words, so that they line up with the other rows.
private struct RowButtonStyle: ButtonStyle {
    @State private var isPointedAt = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(.primary.opacity(configuration.isPressed ? 0.12 : isPointedAt ? 0.06 : 0), in: .rect(cornerRadius: 6, style: .continuous))
            .contentShape(.rect(cornerRadius: 6, style: .continuous))
            .onHover { isPointedAt = $0 }
            .padding(.horizontal, -6)
            .padding(.vertical, -4)
    }
}

/// A number, or nothing for no target.
private struct AimField: View {
    let row: WordsModel.Row
    let isEditable: Bool
    let onAim: (Int?) -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var shown: String { row.aim?.formatted() ?? "" }

    var body: some View {
        TextField("None", text: $text)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: 84)
            .focused($isFocused)
            .disabled(!isEditable)
            .accessibilityLabel("Target for \(row.name.prefix(1).lowercased() + row.name.dropFirst())")
            .onAppear { text = shown }
            // Undone, or set in another way.
            .onChange(of: row.aim) { text = shown }
            // Return is the end of typing, so Undo takes back the target next.
            .onSubmit {
                commit()
                isFocused = false
            }
            .onChange(of: isFocused) { if !isFocused { commit() } }
            .onDisappear(perform: commit)
    }

    private func commit() {
        guard text != shown else { return }
        let digits = text.compactMap(\.wholeNumberValue).prefix(8)
        // Something was typed that is no number, so the target stays as it was.
        if digits.isEmpty, !text.allSatisfy(\.isWhitespace) { return text = shown }
        let words = digits.reduce(0) { $0 * 10 + $1 }
        text = words > 0 ? words.formatted() : ""
        onAim(words > 0 ? words : nil)
    }
}
