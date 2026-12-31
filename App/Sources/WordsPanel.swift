import AppKit
import Observation
import ProjectEditor
import ProjectModel
import ProjectSession
import SwiftUI

/// What opens from the word count: the counts of everything around the author with a target for each, and the writing
/// history behind them. Both are looked at for a moment, so they share one popover, which goes when the author writes on.
final class WordsPanel: NSObject {
    enum Page { case counts, history }

    private let session: ProjectSession
    private let panel = SmallPanel()
    private let model = WordsModel()
    private var pages: WordsPages?
    private var history: HistoryListController?
    /// What is open, or about to be. Nothing once the panel is on its way out.
    private var page: Page?
    private var reading: Task<Void, Never>?
    /// Opens it, as soon as there is something in it and a place for it.
    private var opening: (() -> Void)?
    /// All the words there are, also those the history knows nothing about.
    private var total = 0

    /// The word count in the sidebar, while it can be seen.
    var button: () -> NSView? = { nil }
    /// The sidebar may still be on its way.
    var onceButtonIsThere: (@escaping () -> Void) -> Void = { $0() }
    /// What the sidebar calls a chapter.
    var name: (SectionID) -> String = { _ in "" }
    var onOpen: (SectionID) -> Void = { _ in }
    /// "Today" is another day now.
    var onNewDay: () -> Void = {}

    init(_ session: ProjectSession) {
        self.session = session
        super.init()
        panel.onClose = { [weak self] in self?.closed() }
        model.onAim = { [weak session] target, words in
            guard let session, session.project.words(aimedAt: target) != words else { return }
            do { try session.setTarget(words, for: target) } catch { NSSound.beep() }
        }
        model.onHistory = { [weak self] in self?.show(.history) }
        NotificationCenter.default.addObserver(self, selector: #selector(dayChanged), name: .NSCalendarDayChanged, object: nil)
    }

    var wasClosedByThisClick: Bool { panel.wasClosedByThisClick }

    /// - Parameter isButton: its button opens and closes it, whatever it shows. A command asks for one of the pages.
    func toggle(_ page: Page, isButton: Bool) {
        if let now = self.page, isButton || now == page { close() } else { show(page) }
    }

    func close() { if panel.isOpen { panel.close() } else { closed() } }

    private func closed() {
        reading?.cancel()
        opening = nil
        history = nil
        pages = nil
        page = nil
    }

    private func show(_ page: Page) {
        reading?.cancel()
        self.page = page
        guard page == .history else {
            history = nil
            // Made anew, so that nothing typed the last time is still there.
            model.typing = nil
            let holder = NSHostingController(rootView: WordsView(model: model))
            holder.sizingOptions = .preferredContentSize
            return turn(to: holder, holder.sizeThatFits(in: NSSize(width: 1000, height: 1000)))
        }
        reading = Task { [weak self] in
            guard let days = await self?.readHistory(), let self, !Task.isCancelled else { return }
            let list = HistoryListController()
            list.name = { [weak self] in self?.name($0) ?? "" }
            list.canOpen = { [weak self] in self?.session.project.sections[$0] != nil }
            list.onBack = { [weak self] in self?.show(.counts) }
            list.onOpen = { [weak self] section in
                self?.close()
                self?.onOpen(section)
            }
            fill(list, days)
            history = list
            turn(to: list, list.size)
        }
    }

    private func turn(to next: NSViewController, _ size: NSSize) {
        guard let pages, panel.isOpen else {
            opening = { [weak self] in self?.open(next, size) }
            return onceButtonIsThere { [weak self] in
                // Only what was asked for last, and nothing if it was closed again before it came.
                let opening = self?.opening
                self?.opening = nil
                opening?()
            }
        }
        panel.change(isAnimated: !Motion.isReduced) { pages.show(next, size, isAnimated: !Motion.isReduced) }
        // The keyboard stays with what is shown.
        next.view.window?.makeFirstResponder(history?.table ?? next.view)
    }

    private func open(_ first: NSViewController, _ size: NSSize) {
        // The sidebar could be sent away again in the meantime.
        guard let button = button(), button.window != nil else { return closed() }
        let pages = WordsPages()
        pages.show(first, size, isAnimated: false)
        self.pages = pages
        guard panel.open(pages, .beside(button.bounds, of: button, button.isFlipped ? .minY : .maxY)) else { return closed() }
        // The counts choose by themselves who has the keyboard.
        if let history { history.table.window?.makeFirstResponder(history.table) }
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
        guard history != nil, panel.isOpen else { return }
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
    /// The target that has a box to type in. It opens with a click, never with the panel.
    var typing: WordTarget?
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
                    AimCell(model: model, row: row)
                }
                .help(row.target == .day ? "Opens the writing history. The words you type or dictate count. Pasted and dropped ones, and those from a file, are in the history as brought in." : "")
            }
            // Beside a target it would seem to be missing words on a day with a lot of pasting.
            if model.rows.contains(where: { $0.target == .day && $0.aim != nil }) {
                GridRow {
                    Text("Today’s target counts only the words you write.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .gridCellColumns(3)
                }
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

/// The target as a plain number, or a dash for none. The box to type in is there only once the author clicks it, and it
/// lies over the number, so that nothing else moves.
private struct AimCell: View {
    let model: WordsModel
    let row: WordsModel.Row

    private var isTyping: Bool { model.typing == row.target }
    private var name: String { "Target for \(row.name.prefix(1).lowercased() + row.name.dropFirst())" }

    var body: some View {
        Button { model.typing = row.target } label: {
            Text(row.aim?.formatted() ?? "–")
                .monospacedDigit()
                .foregroundStyle(row.aim == nil ? .secondary : .primary)
                .frame(width: 72, alignment: .trailing)
        }
        .buttonStyle(RowButtonStyle())
        .disabled(!model.isEditable)
        .opacity(isTyping ? 0 : 1)
        .accessibilityHidden(isTyping)
        .accessibilityLabel(name)
        .accessibilityValue(row.aim?.formatted() ?? "None")
        .accessibilityHint(row.target == .day ? "Counts only the words you write" : "")
        .overlay {
            if isTyping {
                AimField(row: row, name: name) { model.onAim(row.target, $0) } onEnd: {
                    // Another one can have been clicked by then.
                    if isTyping { model.typing = nil }
                }
                .padding(.horizontal, -6)
            }
        }
    }
}

/// Where a target is typed. Nothing in it means no target.
private struct AimField: View {
    let row: WordsModel.Row
    let name: String
    let onAim: (Int?) -> Void
    let onEnd: () -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var shown: String { row.aim?.formatted() ?? "" }

    var body: some View {
        TextField("None", text: $text)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .focused($isFocused)
            .accessibilityLabel(name)
            .onAppear {
                text = shown
                isFocused = true
            }
            // Undone, or set in another way.
            .onChange(of: row.aim) { text = shown }
            // Return is the end of typing, so Undo takes back the target next.
            .onSubmit { isFocused = false }
            .onChange(of: isFocused) {
                if isFocused { return }
                commit()
                onEnd()
            }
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
