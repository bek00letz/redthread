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

    static let secondInstructions = """
        You read fiction. You get a passage, a list of the people and places found in it, and some other words from it. \
        Say what each of those words is in the passage. One on each line, in one of these four ways, and nothing else:
        word = name from the list
        word: person
        word: place
        word: neither
        Use the first way for another way of writing somebody on the list, such as a first name, a surname or a nickname.

        For example, for the passage:
        Dr. Ysmay Thole left Fennick on Monday. “Maisie,” said Captain Rudd, but Thole did not turn round. Orla slept.
        List: Dr. Ysmay Thole, Captain Rudd, Fennick
        Words: Monday, Maisie, Thole, Orla
        you write:
        Monday: neither
        Maisie = Dr. Ysmay Thole
        Thole = Dr. Ysmay Thole
        Orla: person
        """

    static func secondQuestion(_ passage: String, _ names: [Suggestion.Name], _ words: [String]) -> String {
        "Passage:\n\(passage)\n\nList: \(names.map(\.written).joined(separator: ", "))\nWords: \(words.joined(separator: ", "))"
    }

    /// Adds what the second answer says about the words it was asked about, and nothing else.
    static func adding(_ answer: String, about words: [String], to names: [Suggestion.Name], of passage: String) -> [Suggestion.Name] {
        var result = names
        for line in answer.split(whereSeparator: \.isNewline) {
            guard let word = words.first(where: { line.hasPrefix($0 + " = ") || line.hasPrefix($0 + ": ") }),
                  !result.contains(where: { $0.written == word }) else { continue }
            let said = line.dropFirst(word.count).trimmingCharacters(in: .whitespaces)
            if said.hasPrefix("="), let known = names.first(where: { $0.written == find(said.dropFirst(), in: passage) }) {
                result.append(.init(word, as: known.kind, form: form(of: word), sameAs: known.sameAs ?? known.written))
            } else if form(of: word) == .name {
                // It sometimes writes "Rufus = person" for "Rufus: person".
                switch said.drop(while: { ":= ".contains($0) }) {
                case "person": result.append(.init(word, .person))
                case "place": result.append(.init(word, .place))
                default: break
                }
            }
        }
        return result
    }

    /// The words it was asked about and called neither. A title is no name either way, so that says nothing.
    static func notNames(in answer: String, about words: [String], beside names: [Suggestion.Name]) -> [String] {
        let lines = answer.split(whereSeparator: \.isNewline)
        return words.filter { word in
            form(of: word) == .name && !names.contains { $0.written == word } && lines.contains { line in
                line.hasPrefix(word) && line.dropFirst(word.count).drop { ":= ".contains($0) } == "neither"
            }
        }
    }

    static func names(in answer: String, of passage: String) throws -> [Suggestion.Name] {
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
        // The fuller name is a name too, though the model often forgets to list it.
        for name in names {
            if let fuller = name.sameAs, !names.contains(where: { $0.written == fuller }) { names.append(.init(fuller, as: name.kind, form: form(of: fuller))) }
        }
        guard understood > 0 else { throw isApology(answer) ? SuggesterProblem.refused : SuggesterProblem.unreadable }
        return names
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
