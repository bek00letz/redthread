import SwiftUI

/// What was sent of one book to one service. No words of the book are in it, because none are kept.
struct SentPage: View {
    let entry: SentBooks.Entry
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetTitle(
                title: "What was sent",
                below: "“\(entry.book.title)” to \(entry.service). This list is only on this Mac, and says how much it was, not which words."
            )
            if entry.lines.isEmpty {
                Text("Nothing was sent yet.").foregroundStyle(Color.quiet).frame(maxWidth: .infinity, minHeight: 88)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(days, id: \.day) { day, lines in
                            VStack(alignment: .leading, spacing: 6) {
                                Heading(day.formatted(date: .long, time: .omitted))
                                Rows { ForEach(lines) { TwoLines(title: $0.title, below: $0.below).monospacedDigit() } }
                            }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 360)
            }
            HStack {
                Spacer()
                Button("Done", action: onDone).buttonStyle(MainButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onExitCommand(perform: onDone)
    }

    private var days: [(day: Date, lines: [SentLine])] {
        Dictionary(grouping: entry.lines, by: \.day).sorted { $0.key > $1.key }.map { ($0.key, entry.lines.filter { [day = $0.key] in $0.day == day }) }
    }
}
