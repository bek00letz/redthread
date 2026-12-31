import ProjectEditor
import SwiftUI

@MainActor extension Color {
    static let quiet = Color(nsColor: RowLook.quiet)
    /// The accent as a line or a sign. Lavender itself is too pale for that on white.
    static let sign = Color(nsColor: PageColor.line)
}

/// The one button a sheet is about, in the app's accent. Whoever chose another one in System Settings gets theirs.
struct MainButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Drawn(configuration: configuration, isMain: true) }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Drawn(configuration: configuration, isMain: false) }
}

private struct Drawn: View {
    let configuration: ButtonStyleConfiguration
    let isMain: Bool
    @State private var isPointedAt = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var isMotionReduced
    @ScaledMetric(relativeTo: .body) private var height = 28.0

    var body: some View {
        let look = RowLook(.title, .chosenWithKeyboard, in: NSAppearance(named: environment.colorScheme == .dark ? .darkAqua : .aqua)!)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        configuration.label
            .fontWeight(.medium)
            .lineLimit(1)
            .foregroundStyle(isMain ? Color(nsColor: look.words) : .primary)
            .padding(.horizontal, 14)
            .frame(minWidth: 64, minHeight: height)
            .background(isMain ? AnyShapeStyle(Color(nsColor: look.background)) : AnyShapeStyle(.quaternary), in: shape)
            .overlay { shape.fill(.primary).opacity(configuration.isPressed ? 0.14 : isPointedAt ? 0.06 : 0) }
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(shape)
            .contentShape(.focusEffect, shape)
            .onHover { isPointedAt = $0 && isEnabled }
            .animation(isMotionReduced ? nil : .spring(duration: 0.2), value: isPointedAt)
    }
}

/// Words that lead somewhere, without a frame.
struct WordsButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(Color.sign).underline(configuration.isPressed).contentShape(.rect).contentShape(.focusEffect, .rect(cornerRadius: 4))
    }
}

/// Rows on one ground, with hairlines between them.
struct Rows<Content: View>: View {
    var lineStart: CGFloat = 12
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row.padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
                    if row.id != rows.last?.id { Divider().padding(.leading, lineStart) }
                }
            }
        }
        .background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))
    }
}

/// A heading above some rows.
struct Heading: View {
    let words: String
    init(_ words: String) { self.words = words }
    var body: some View {
        Text(words).font(.subheadline.weight(.semibold)).foregroundStyle(Color.quiet).accessibilityAddTraits(.isHeader)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A line in bold with a quieter one below it. Both wrap, so that larger text and long names have room.
struct TwoLines: View {
    let title: String
    let below: String
    var lines: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).fontWeight(.medium).lineLimit(lines).truncationMode(.middle).help(lines == nil ? "" : title)
            if !below.isEmpty { Text(below).font(.callout).foregroundStyle(Color.quiet) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// The big words of a sheet, and what they mean.
struct SheetTitle: View {
    let title: String
    let below: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if !below.isEmpty { Text(below).foregroundStyle(Color.quiet) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct Sign: View {
    let name: String
    var body: some View { Image(systemName: name).font(.title3).foregroundStyle(Color.sign).frame(width: 24).accessibilityHidden(true) }
}

/// Shows its content only after a moment, so that nothing flashes, and keeps its room.
struct AfterAMoment<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var isShown = false
    var body: some View {
        content.opacity(isShown ? 1 : 0).task {
            try? await Task.sleep(for: .milliseconds(500))
            isShown = true
        }
    }
}
