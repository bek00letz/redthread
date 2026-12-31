import AppKit
import Observation
import ProjectModel
import ProjectSession
import SwiftUI

/// What opens from the word count: the counts of everything around the author, and a target for each.
final class WordsPanel {
    private let session: ProjectSession
    private let popover = NSPopover()
    private let model = WordsModel()

    init(_ session: ProjectSession) {
        self.session = session
        popover.behavior = .transient
        model.onAim = { [weak session] target, words in
            guard let session, session.project.words(aimedAt: target) != words else { return }
            do { try session.setTarget(words, for: target) } catch { NSSound.beep() }
        }
    }

    func toggle(from button: NSView) {
        if popover.isShown { return popover.performClose(nil) }
        // Made anew, so that nothing typed the last time is still there.
        let holder = NSHostingController(rootView: WordsView(model: model))
        holder.sizingOptions = .preferredContentSize
        popover.contentViewController = holder
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: button.isFlipped ? .minY : .maxY)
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
                    Text(row.name)
                    Text(row.count).monospacedDigit().foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    AimField(row: row, isEditable: model.isEditable) { model.onAim(row.target, $0) }
                }
                .help(row.target == .day ? "Words you typed, dictated or deleted. Pasted, cut and moved words don’t count." : "")
            }
        }
        .lineLimit(1)
        .padding(16)
        .frame(minWidth: 300)
        .fixedSize()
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
