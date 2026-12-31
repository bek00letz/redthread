import AppKit
import ProjectEditor
import SwiftUI

@MainActor extension Color {
    static let quiet = Color(nsColor: RowLook.quiet)
    /// The accent as a line or a sign. Lavender itself is too pale for that on white.
    static let sign = Color(nsColor: PageColor.line)
}

// MARK: Text size

public extension EnvironmentValues {
    /// The app's own text size, where 1 is the usual one. macOS tells its setting only to Apple's apps, so the app hands this in.
    @Entry var wordScale: CGFloat = 1
    /// How tall a page may get before it scrolls. Whoever shows it knows the screen.
    @Entry var mostHeight: CGFloat = 640
}

extension View {
    /// One of the Mac's text styles at the author's size.
    func words(_ style: NSFont.TextStyle, _ weight: Font.Weight = .regular) -> some View { modifier(Words(style: style, weight: weight)) }
    /// Everything on a page that doesn't say otherwise, controls as well.
    func atWordScale() -> some View { modifier(Scaled()) }
}

private struct Words: ViewModifier {
    @Environment(\.wordScale) private var scale
    let style: NSFont.TextStyle, weight: Font.Weight
    func body(content: Content) -> some View { content.font(.system(size: (NSFont.preferredFont(forTextStyle: style).pointSize * scale).rounded(), weight: weight)) }
}

private struct Scaled: ViewModifier {
    @Environment(\.wordScale) private var scale
    func body(content: Content) -> some View { content.words(.body).controlSize(scale > 1.5 ? .extraLarge : scale > 1.2 ? .large : .regular) }
}

/// A page of its own: what it says, and its buttons below. It gets wider with larger text, and where the screen ends the words
/// scroll and the buttons stay in reach.
struct Sheet<Content: View, Foot: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let foot: Foot
    @Environment(\.wordScale) private var scale
    @Environment(\.mostHeight) private var mostHeight

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Scrolling(most: mostHeight - 90 * scale) { content }
            HStack(spacing: 8) { foot }
        }
        .padding(20)
        .frame(width: Self.width(scale))
        .fixedSize(horizontal: false, vertical: true)
        .atWordScale()
    }

    static func width(_ scale: CGFloat) -> CGFloat { (480 * min(max(scale, 1), 1.6)).rounded() }
}

/// As tall as what is in it, up to a point, and from there on it scrolls.
struct Scrolling<Content: View>: View {
    let most: CGFloat
    @ViewBuilder let content: Content
    var body: some View {
        // Focus rings reach out of a field, and a scroll view would cut them off.
        ScrollView { content.frame(maxWidth: .infinity, alignment: .leading).padding(4) }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: max(most, 160))
            .padding(-4)
    }
}

extension View {
    /// Which button of a page has the keyboard when it comes in, where buttons take it at all: with "Keyboard navigation" on in
    /// System Settings. Unsaid, it is the first link in the order, wherever that leads. A page that begins with typing has a
    /// `TypingField` that says so.
    /// - Parameter again: whenever this changes, it is asked for once more.
    func begins<Place: Hashable>(_ focus: FocusState<Place?>.Binding, at place: Place, again: some Equatable = 0) -> some View {
        // Once the page is there. While it comes in, the request would be lost.
        func ask() { DispatchQueue.main.async { focus.wrappedValue = place } }
        return defaultFocus(focus, place).onAppear(perform: ask).onChange(of: again, ask)
    }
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
    @Environment(\.wordScale) private var scale

    var body: some View {
        let look = RowLook(.title, .chosenWithKeyboard, in: NSAppearance(named: environment.colorScheme == .dark ? .darkAqua : .aqua)!)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        configuration.label
            .fontWeight(.medium)
            .multilineTextAlignment(.center)
            .foregroundStyle(isMain ? Color(nsColor: look.words) : .primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .frame(minWidth: 64, minHeight: (28 * scale).rounded())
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
    /// Each begins with a `Sign`, and the lines between them begin after it.
    var haveSigns = false
    @Environment(\.wordScale) private var scale
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row.padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
                    if row.id != rows.last?.id { Divider().padding(.leading, haveSigns ? 24 + Sign.width(scale) : 12) }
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
        Text(words).words(.subheadline, .semibold).foregroundStyle(Color.quiet).accessibilityAddTraits(.isHeader)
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
            if !below.isEmpty { Text(below).words(.callout).foregroundStyle(Color.quiet) }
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
            Text(title).words(.title2, .semibold).accessibilityAddTraits(.isHeader)
            if !below.isEmpty { Text(below).foregroundStyle(Color.quiet) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct Sign: View {
    let name: String
    @Environment(\.wordScale) private var scale
    static func width(_ scale: CGFloat) -> CGFloat { (24 * max(scale, 1)).rounded() }
    var body: some View { Image(systemName: name).words(.title3).foregroundStyle(Color.sign).frame(width: Self.width(scale)).accessibilityHidden(true) }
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
