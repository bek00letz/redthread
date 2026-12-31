import Foundation
import ProjectModel
import StoryMemory

/// Reads an answer given as plain lines, such as "person: Gus = August Fenn". Strict on purpose: a line that has
/// another shape is ignored, and words that are not in the passage are dropped.
enum PlainLines {
    static let instructions = """
        You read fiction and list every person and place named in it. One on each line, as "person: name" or "place: name". Nothing else.
        Copy each name exactly as it is written, with its title: "Dr. Ysmay Thole", not "Thole".
        List everyone, also someone who is named only once, spoken to or only mentioned.
        If someone is written in several ways, give each way its own line, and after " = " the fullest one.
        Also list a title used in place of a name, such as "the doctor".
        Leave out people and places without a name, things, days, months, nationalities and pronouns. If nobody and no place is named, write "none".

        For example, for the passage:
        Dr. Ysmay Thole left Fennick before light. “Ysmay,” said Captain Rudd, but the doctor did not turn round. Orla slept.
        you write:
        person: Dr. Ysmay Thole
        person: Ysmay = Dr. Ysmay Thole
        person: the doctor = Dr. Ysmay Thole
        person: Captain Rudd
        person: Orla
        place: Fennick
        """

    static func suggestion(from answer: String, about passage: String) throws -> Suggestion {
        var names: [Suggestion.Name] = [], understood = 0
        for line in answer.split(whereSeparator: \.isNewline) {
            let line = line.drop { !$0.isLetter }
            if line.lowercased().hasPrefix("none") { understood += 1; continue }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let kind: EntityKind
            switch line[..<colon].lowercased() {
            case "person": kind = .person
            case "place": kind = .place
            default: continue
            }
            understood += 1
            let sides = line[line.index(after: colon)...].components(separatedBy: " = ")
            guard let written = find(sides[0], in: passage), !names.contains(where: { $0.written == written }) else { continue }
            // A place is a name or nothing. "The canal" and "barn" are only words for one.
            if kind == .place, !written.contains(where: { $0.isLetter && !$0.isLowercase }) || form(of: written) != .name { continue }
            let fuller = sides.count > 1 ? find(sides[1], in: passage) : nil
            names.append(.init(written, kind, form: form(of: written), sameAs: fuller == written ? nil : fuller))
        }
        guard understood > 0 else { throw isApology(answer) ? SuggesterProblem.refused : SuggesterProblem.unreadable }
        if ProcessInfo.processInfo.environment["SHOW_LINES"] != nil { print("    ", answer.replacingOccurrences(of: "\n", with: "; ")) }
        return Suggestion(names: names)
    }

    /// The words as the passage has them, if it has them as whole words. Only quotation marks may differ.
    static func find(_ words: some StringProtocol, in passage: String) -> String? {
        func plain(_ text: some StringProtocol) -> String { text.replacingOccurrences(of: "’", with: "'") }
        let wanted = plain(words.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"“”*,;")))
        guard wanted.contains(where: \.isLetter) else { return nil }
        // One character stands for one, so the place found also holds in the passage itself.
        let text = plain(passage)
        for wanted in [wanted, wanted.hasPrefix("the ") ? "The " + wanted.dropFirst(4) : wanted] {
            var rest = text.startIndex..<text.endIndex
            while let found = text.range(of: wanted, range: rest) {
                let before = found.lowerBound > text.startIndex ? text[text.index(before: found.lowerBound)] : " "
                let after = found.upperBound < text.endIndex ? text[found.upperBound] : " "
                if !before.isLetter, !before.isNumber, !after.isLetter, !after.isNumber {
                    let start = text.distance(from: text.startIndex, to: found.lowerBound)
                    let first = passage.index(passage.startIndex, offsetBy: start)
                    return String(passage[first..<passage.index(first, offsetBy: wanted.count)])
                }
                rest = text.index(after: found.lowerBound)..<text.endIndex
            }
        }
        return nil
    }

    /// "The captain" stands for a name, and "her father" is only known through somebody else.
    private static func form(of written: String) -> Suggestion.Form {
        let words = written.split(separator: " ")
        guard words.count > 1, words.dropFirst().allSatisfy({ $0.first!.isLowercase }) else { return .name }
        switch words[0].lowercased() {
        case "the": return .title
        case "my", "your", "his", "her", "its", "our", "their": return .implied
        default: return .name
        }
    }

    /// The model sometimes refuses in words instead of with an error.
    private static func isApology(_ answer: String) -> Bool {
        let answer = answer.lowercased().replacingOccurrences(of: "’", with: "'")
        return ["sorry", "can't", "cannot", "unable to"].contains(where: answer.contains)
    }
}
