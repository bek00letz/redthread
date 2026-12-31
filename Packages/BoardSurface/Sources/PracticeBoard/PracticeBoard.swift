import AppKit
import BoardSurface

/// Invented boards. Nobody in them is from a book.
public enum PracticeBoard {
    /// A colour for each kind that the boards here use.
    public struct Colors {
        public var person: NSColor, place: NSColor, question: NSColor, note: NSColor
        public init(person: NSColor, place: NSColor, question: NSColor, note: NSColor) {
            (self.person, self.place, self.question, self.note) = (person, place, question, note)
        }
    }

    /// As many things as asked for, in uneven rows, each tied to others near it. The same every time.
    public static func large(things count: Int, threads: Int, _ colors: Colors, wordsOnEvery every: Int = 10) -> BoardContents {
        let first = ["Maren", "Tobin", "Isolde", "Perrin", "Wilna", "Corvin", "Adda", "Jorrit", "Selke", "Bram"]
        let last = ["Hallow", "Quill", "Ferrow", "Stane", "Oakes", "Merrin", "Vance", "Tarn", "Loft", "Pell"]
        let columns = Int(Double(count).squareRoot().rounded(.up))
        var contents = BoardContents()
        for index in 0..<count {
            let row = index / columns, column = index % columns, uneven = CGFloat(index * 37 % 29) - 14
            let name = "\(first[index % 10]) \(last[index / 10 % 10])"
            let card: BoardCard = switch index % 5 {
            case 0, 1, 2: BoardCard(name, detail: "First seen in chapter \(index % 40 + 1)", kind: "Person", icon: "person", color: colors.person, ended: index % 45 == 0 ? "Died in chapter 14" : nil)
            case 3: BoardCard("\(last[index % 10]) Harbour", detail: "Six scenes", kind: "Place", icon: "mappin.and.ellipse", color: colors.place)
            default: BoardCard("Who left the lamp lit?", kind: "Open question", icon: "questionmark", color: colors.question)
            }
            contents.things.append(BoardThing(
                BoardID("thing-\(index)"),
                frame: CGRect(origin: CGPoint(x: CGFloat(column) * 260 + uneven, y: CGFloat(row) * 150 - uneven), size: BoardCard.size), .card(card)
            ))
        }
        for index in 0..<threads where count > 1 {
            let from = index * 7 % count, to = (from + [1, columns, columns + 1, 2][index % 4]) % count
            contents.threads.append(BoardThread(
                BoardID("thread-\(index)"), from: .thing(BoardID("thing-\(from)")), to: .thing(BoardID("thing-\(to)")),
                shape: BoardThread.Shape.allCases[index % 3], style: [.thread, .family, .tie][index % 3], label: index % every == 0 ? "knows" : nil
            ))
        }
        return contents
    }
}
