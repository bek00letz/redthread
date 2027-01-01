import Foundation

/// Words a model says it took from a text. They count only if they stand there.
public enum Quote {
    /// The words as the text has them, if it has them as whole words. Only quotation marks, and a capital in "The" at the
    /// beginning, may differ. Nil if the model made them up.
    public static func find(_ words: some StringProtocol, in text: String) -> String? { places(of: words, in: text).first.map { String(text[$0]) } }

    /// Whether two names are written the same, whichever quotation marks they have.
    public static func isSame(_ one: String, _ two: String) -> Bool { plain(one) == plain(two) }

    private static func plain(_ text: some StringProtocol) -> String { text.replacingOccurrences(of: "’", with: "'") }

    /// The same, but everywhere they stand.
    public static func places(of words: some StringProtocol, in text: String) -> [Range<String.Index>] {
        let wanted = plain(words.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"“”*,;")))
        guard wanted.contains(where: \.isLetter) else { return [] }
        // One character stands for one, so the place found also holds in the text itself.
        let same = plain(text)
        var places: [Range<String.Index>] = []
        for wanted in [wanted, wanted.hasPrefix("the ") ? "The " + wanted.dropFirst(4) : wanted] {
            var rest = same.startIndex..<same.endIndex
            while let found = same.range(of: wanted, range: rest) {
                let before = found.lowerBound > same.startIndex ? same[same.index(before: found.lowerBound)] : " "
                let after = found.upperBound < same.endIndex ? same[found.upperBound] : " "
                if !before.isLetter, !before.isNumber, !after.isLetter, !after.isNumber {
                    let start = same.distance(from: same.startIndex, to: found.lowerBound)
                    let first = text.index(text.startIndex, offsetBy: start)
                    places.append(first..<text.index(first, offsetBy: wanted.count))
                }
                rest = same.index(after: found.lowerBound)..<same.endIndex
            }
            if !places.isEmpty { return places }
        }
        return places
    }
}
