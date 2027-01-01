import Foundation
import ProjectModel
import StoryFacts
import StoryMemory
import StoryReading

/// What the cards say, in the one language the app speaks so far. Another language is another table like this one.
enum CardWords {
    static func title(_ kind: FoundKind) -> String {
        switch kind {
        case .known(.person): "Person"
        case .known(.place): "Place"
        case .unknown: "Person or place"
        }
    }

    static func heading(_ kind: FoundKind) -> String {
        switch kind {
        case .known(.person): "People"
        case .known(.place): "Places"
        case .unknown: "Person or place?"
        }
    }

    /// Whoever tells the book by "I", as long as nobody knows who that is.
    static let narrator = "The narrator"

    /// "Tells the whole book", "Tells 12 chapters, from Chapter 1". Nil if they tell nothing.
    static func tells(_ told: [SectionID], in reading: BookReading, _ chapter: (SectionID) -> String) -> String? {
        guard let first = told.first else { return nil }
        if told.count == 1 { return "Tells \(chapter(first))" }
        let isAll = Set(reading.narration.parts.filter { $0.words > 0 }.map(\.section)).subtracting(told).isEmpty
        return isAll ? "Tells the whole book" : "Tells \(told.count.formatted()) chapters, from \(chapter(first))"
    }

    /// Over what becomes of a place after the point the author is at.
    static let later = "Later"
    /// Over the scenes somebody is in.
    static let inTheBook = "In the book"
    /// Over what the author said about words that are gone.
    static let gone = "No longer in the text"
    /// Over what they said about somebody nobody finds any more, though the words are there.
    static let nobody = "No longer among the people and places"

    private static let kinds: [FactKind: String] = [
        .looks: "Looks", .body: "Health", .work: "Work", .ties: "Family and friends", .belongings: "Belongings", .habits: "Habits",
        .origin: "From", .home: "Lives", .whatItIs: "What it is", .inside: "Inside", .holds: "In it", .look: "Look", .light: "Light",
        .sound: "Sound", .smell: "Smell",
    ]

    /// A kind that only a newer version knows is shown by its own name.
    static func title(_ kind: FactKind) -> String { kinds[kind] ?? kind.name.string.prefix(1).uppercased() + kind.name.string.dropFirst() }

    /// "look, light and smell", without a comma before "and", as everywhere in the app.
    static func list(_ words: [String], _ join: ListFormatStyle<StringStyle, [String]>.ListType = .and) -> String {
        words.formatted(.list(type: join).locale(Locale(identifier: "en_GB")))
    }

    /// Under what is concluded and not in the words themselves. The words are always beside it.
    static func concluded(from words: String) -> String { "Concluded from \(quoted(words))" }
    static func concluded(_ conclusion: Conclusion) -> String { "Concluded: \(conclusion.text)" }
    static func title(_ conclusion: Conclusion) -> String { conclusion.text.prefix(1).uppercased() + conclusion.text.dropFirst() }

    /// "Tobin and Greta", "Tobin, Greta and 4 others"
    static func some(_ names: [String]) -> String {
        names.count <= 3 ? list(names) : list(names.prefix(2) + ["\(names.count - 2) others"])
    }

    /// Between two scenes, or after the last one.
    static func away(_ scenes: Int, isLast: Bool) -> String { isLast ? "Not in the \(scenes) scenes after that" : "Away for \(scenes) scenes" }

    /// "14 times, first in Chapter 1"
    static func times(_ count: Int?, first chapter: String) -> String {
        switch count ?? 0 {
        case 0: "First in \(chapter)"
        case 1: "Once, in \(chapter)"
        case let count: "\(count.formatted()) times, first in \(chapter)"
        }
    }

    static func sameAs(_ kind: FoundKind) -> String {
        switch kind {
        case .known(.person): "This is the same person as…"
        case .known(.place): "This is the same place as…"
        case .unknown: "This is the same as…"
        }
    }

    /// Said of somebody whose name another one has too.
    static func another(_ name: String, isPlace: Bool) -> String { "\(isPlace ? "Another place" : "Somebody else") is called \(name) too…" }

    /// "two"
    static func number(_ count: Int) -> String {
        let words = NumberFormatter()
        (words.locale, words.numberStyle) = (Locale(identifier: "en_GB"), .spellOut)
        return words.string(from: count as NSNumber) ?? "\(count)"
    }

    /// "Two people"
    static func several(_ count: Int, isPlace: Bool) -> String { "\(number(count).capitalized) \(isPlace ? "places" : "people")" }

    /// "Tobin Hale, uncle", and from the other end "Uncle of Mara Voss".
    static func row(_ name: String, _ relative: Relative) -> String {
        relative.isOfOther ? "\(name), \(relative.word)" : "\(relative.word.prefix(1).uppercased())\(relative.word.dropFirst()) of \(name)"
    }

    /// Who is what to whom, for a sentence about it.
    /// - Parameters:
    ///   - other: what the other one is called, and `this` whoever the card is about.
    static func sides(_ other: String, _ this: String, _ relative: Relative) -> (who: String, what: String) {
        relative.isOfOther ? (other, "\(whose(this)) \(relative.word)") : (this, "\(whose(other)) \(relative.word)")
    }

    /// "Mr. Pell’s", also after an s.
    static func whose(_ name: String) -> String { "\(name)’s" }

    /// What was said of a chapter and not of any words. Nil for everything else.
    static func lost(_ answer: LostAnswer) -> String? {
        switch answer.meaning {
        case .teller: answer.gone == nil ? "You said they are the narrator" : "You said they tell a chapter that is gone"
        case .otherTeller: "You said somebody else tells a chapter that is part of another one now"
        case .fact, .mention, .anchor, .realHistory, .countedFrom, .sameTime: nil
        }
    }

    static func quoted(_ words: String) -> String { "“\(words)”" }
}
