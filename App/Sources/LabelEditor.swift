import AppKit
import Observation
import ProjectEditor
import ProjectModel
import ProjectSession
import SwiftUI

/// The author's labels: their names, colours and order. Every change is made at once and can be undone, here too.
final class LabelEditor: NSHostingController<LabelsView> {
    private let session: ProjectSession

    init(_ session: ProjectSession) {
        self.session = session
        let model = LabelsModel(session)
        super.init(rootView: LabelsView(model: model))
        sizingOptions = .preferredContentSize
        model.onDone = { [weak self] in self?.dismiss(nil) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @objc func undo(_ sender: Any?) { if !session.undo() { NSSound.beep() } }
    @objc func redo(_ sender: Any?) { if !session.redo() { NSSound.beep() } }
}

@Observable
final class LabelsModel {
    private(set) var labels: [SceneLabel] = []
    /// How many rows have each.
    private(set) var uses: [LabelID: Int] = [:]
    var chosen: LabelID?
    /// The one whose name is to be typed next.
    var naming: LabelID?
    @ObservationIgnored var onDone: () -> Void = {}
    @ObservationIgnored private let session: ProjectSession

    init(_ session: ProjectSession) {
        self.session = session
        update()
        chosen = labels.first?.id
        session.observe(self) { [weak self] _ in self?.update() }
    }

    private func update() {
        let new = session.project.labels, contents = Contents(session.project)
        if new != labels { labels = new }
        uses = Dictionary(uniqueKeysWithValues: Set(new.map(\.id)).map { ($0, contents.count(of: $0)) })
        if let chosen, !new.contains(where: { $0.id == chosen }) { self.chosen = nil }
    }

    private func attempt(_ body: () throws -> Void) { do { try body() } catch { NSSound.beep() } }

    func add() {
        // The first colour no label has yet.
        let worn = Set(labels.map(\.color)), color = Pastel.allCases.map(\.choice).first { !worn.contains($0) }
        attempt {
            let new = try session.addLabel(named: "New label", color ?? Pastel.lavender.choice)
            chosen = new
            naming = new
        }
    }

    func rename(_ id: LabelID, to name: String) -> Bool {
        var isDone = false
        attempt { isDone = try session.renameLabel(id, to: name) }
        return isDone
    }

    func color(_ id: LabelID, _ color: KindColor) { attempt { try session.colorLabel(id, color) } }

    func remove(_ id: LabelID) {
        let index = labels.firstIndex { $0.id == id } ?? 0
        attempt { try session.removeLabel(id) }
        if chosen == nil, !labels.isEmpty { chosen = labels[min(index, labels.count - 1)].id }
    }

    func move(from old: IndexSet, to new: Int) {
        guard let index = old.first else { return }
        attempt { try session.moveLabel(labels[index].id, to: new > index ? new - 1 : new) }
    }

    func step(_ id: LabelID, _ change: Int) {
        guard let index = labels.firstIndex(where: { $0.id == id }), labels.indices.contains(index + change) else { return }
        attempt { try session.moveLabel(id, to: index + change) }
    }
}

struct LabelsView: View {
    @Bindable var model: LabelsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Labels").font(.headline)
            list
            colors
            HStack {
                Button("New label", systemImage: "plus") { model.add() }
                Spacer()
                Button("Done") { model.onDone() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onExitCommand { model.onDone() }
    }

    private var list: some View {
        List(selection: $model.chosen) {
            ForEach(model.labels) { label in
                LabelRow(label: label, uses: model.uses[label.id] ?? 0, model: model).tag(label.id)
            }
            .onMove { model.move(from: $0, to: $1) }
        }
        .listStyle(.bordered)
        .frame(height: 188)
        .onDeleteCommand { if let chosen = model.chosen { model.remove(chosen) } }
        .overlay {
            if model.labels.isEmpty {
                Text("A label is a small mark in front of a scene, such as “Needs work”.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(24)
            }
        }
    }

    private var chosen: SceneLabel? { model.labels.first { $0.id == model.chosen } }

    private var colors: some View {
        HStack(spacing: 4) {
            ForEach(Pastel.allCases, id: \.self) { pastel in
                ColorDot(pastel: pastel, isChosen: chosen?.color == pastel.choice) {
                    if let chosen { model.color(chosen.id, pastel.choice) }
                }
            }
            Spacer()
            ColorPicker("Your own color", selection: own, supportsOpacity: false)
                .labelsHidden()
                .help("Your own color")
        }
        .disabled(chosen == nil)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(chosen.map { "Color of \($0.name.string)" } ?? "Color")
    }

    private var own: Binding<Color> {
        Binding {
            Color(nsColor: chosen?.color.chosen ?? .gray)
        } set: { color in
            guard let chosen else { return }
            let new = KindColor.CustomColor(NSColor(color))
            // The panel may only repeat what it was given. That is no choice.
            if new != KindColor.CustomColor(chosen.color.chosen) { model.color(chosen.id, .custom(new)) }
        }
    }
}

private struct LabelRow: View {
    let label: SceneLabel
    let uses: Int
    let model: LabelsModel
    @State private var name = ""
    @FocusState private var isFocused: Bool

    private var usesInWords: String { uses == 0 ? "Not used" : uses == 1 ? "One row has it" : "\(uses.formatted()) rows have it" }

    var body: some View {
        HStack(spacing: 8) {
            Capsule().fill(Color(nsColor: Self.mark(label.color))).frame(width: 4, height: 16).accessibilityHidden(true)
            TextField("Name", text: $name)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .accessibilityLabel("Name of the label")
                // Return is the end of typing, so Undo takes back the name next.
                .onSubmit {
                    commit()
                    isFocused = false
                }
                .onChange(of: isFocused) { if isFocused { model.chosen = label.id } else { commit() } }
            Text(uses == 0 ? "" : uses.formatted())
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .help(usesInWords)
                .accessibilityLabel(usesInWords)
            Button { model.remove(label.id) } label: {
                Image(systemName: "minus.circle").frame(width: 24, height: 24).contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .help("Delete “\(label.name.string)”")
            .accessibilityLabel("Delete \(label.name.string)")
        }
        .frame(minHeight: 28)
        .onAppear {
            name = label.name.string
            takeKeyboard()
        }
        .onChange(of: label.name) { name = label.name.string }
        .onChange(of: model.naming) { takeKeyboard() }
        .onDisappear(perform: commit)
        .accessibilityAction(named: "Move up") { model.step(label.id, -1) }
        .accessibilityAction(named: "Move down") { model.step(label.id, 1) }
    }

    /// A new label is named first.
    private func takeKeyboard() {
        guard model.naming == label.id else { return }
        DispatchQueue.main.async {
            model.naming = nil
            isFocused = true
        }
    }

    private func commit() {
        guard name != label.name.string, model.labels.contains(where: { $0.id == label.id }) else { return }
        // Without a name a label says nothing, so it keeps the one it had.
        if !model.rename(label.id, to: name) { name = label.name.string }
    }

    /// As it looks in the sidebar.
    static func mark(_ color: KindColor) -> NSColor {
        // Whoever draws asks for it, on any thread.
        NSColor(name: nil) { @Sendable appearance in
            var background = NSColor.white
            appearance.performAsCurrentDrawingAppearance {
                background = NSColor.controlBackgroundColor.usingColorSpace(.sRGB) ?? .white
            }
            return color.mark(on: background, isHighContrast: appearance.isHighContrast)
        }
    }
}

private struct ColorDot: View {
    let pastel: Pastel
    let isChosen: Bool
    let onChoose: () -> Void
    @State private var isPointedAt = false

    var body: some View {
        Button(action: onChoose) {
            Circle()
                .fill(Color(nsColor: LabelRow.mark(pastel.choice)))
                .frame(width: 18, height: 18)
                .padding(3)
                .overlay { Circle().strokeBorder(isChosen ? Color.primary : .secondary.opacity(isPointedAt ? 0.5 : 0), lineWidth: 1.5) }
                .padding(2)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .onHover { isPointedAt = $0 }
        .help(pastel.name)
        .accessibilityLabel(pastel.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
