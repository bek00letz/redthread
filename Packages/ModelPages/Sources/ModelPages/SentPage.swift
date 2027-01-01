import SwiftUI

/// What was sent of one book to one service. No words of the book are in it, because none are kept.
struct SentPage: View {
    let entry: SentBooks.Entry
    let onDone: () -> Void
    @FocusState private var focus: Bool?

    var body: some View {
        Sheet {
            VStack(alignment: .leading, spacing: 16) {
                SheetTitle(
                    title: "What was sent",
                    below: "“\(entry.book.title)” to \(entry.service). This list is only on this Mac, and says how much it was, not which words."
                )
                if !entry.isWhole { Label(SentBooks.listIsCut, systemImage: "info.circle").fixedSize(horizontal: false, vertical: true) }
                if entry.lines.contains(where: { $0.maybeWords > 0 }) {
                    Text("“Maybe” means that the connection broke on the way, so nobody knows whether they arrived.").words(.callout).foregroundStyle(Color.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if entry.lines.isEmpty {
                    Text("Nothing was sent yet.").foregroundStyle(Color.quiet).frame(maxWidth: .infinity, minHeight: 88)
                } else {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(days, id: \.day) { day, lines in
                                VStack(alignment: .leading, spacing: 6) {
                                    Heading(day.formatted(date: .long, time: .omitted))
                                    Rows { ForEach(lines) { TwoLines(title: $0.title(in: entry.book), below: $0.below).monospacedDigit() } }
                                }
                            }
                        }
                }
            }
        } foot: {
            Spacer()
            Button("Done", action: onDone).buttonStyle(MainButtonStyle()).keyboardShortcut(.defaultAction).focused($focus, equals: true)
        }
        .begins($focus, at: true)
        // Escape as well. `onExitCommand` only hears it while something on the page has the keyboard, and often nothing has.
        .background { Button("Done", action: onDone).keyboardShortcut(.cancelAction).focusable(false).opacity(0).accessibilityHidden(true) }
    }

    private var days: [(day: Date, lines: [SentLine])] {
        Dictionary(grouping: entry.lines, by: \.day).sorted { $0.key > $1.key }.map { ($0.key, entry.lines.filter { [day = $0.key] in $0.day == day }) }
    }
}
