import StoryMemory

/// What somebody says, by the marks around it.
enum Speech {
    /// Marks that are never apostrophes. Which of them opens differs between languages, so they take turns.
    static let marks: Set<Character> = ["“", "”", "„", "\"", "«", "»", "「", "」"]

    static func isOpen(after text: String) -> Bool { parts(of: text, isOpen: false).isOpen }

    /// Every piece that is spoken.
    /// - Parameter isOpen: somebody is already speaking where the text begins.
    static func parts(of text: String, isOpen: Bool) -> (spoken: [String], isOpen: Bool) {
        var spoken: [String] = [], isOpen = isOpen, isSingle = false, piece = ""
        let letters = Array(text)
        for (index, letter) in letters.enumerated() {
            let next = index + 1 < letters.count ? letters[index + 1] : " "
            // ‘So,’ and not ’tis. A closing one looks like an apostrophe, and is one inside a word.
            let isMark = marks.contains(letter) || letter == "‘" && !isOpen || letter == "’" && isSingle && !next.isLetter
            guard isMark else {
                if isOpen { piece.append(letter) }
                continue
            }
            if isOpen { spoken.append(piece) }
            (isSingle, piece) = (!isOpen && letter == "‘", "")
            isOpen.toggle()
        }
        if isOpen, !piece.isEmpty { spoken.append(piece) }
        return (spoken, isOpen)
    }

    /// Words as they are only said, such as "don’t", "nothin’" and "gonna", and how many words there are in all.
    static func loose(_ spoken: [String]) -> (loose: Int, all: Int) {
        var count = (loose: 0, all: 0)
        for piece in spoken {
            let letters = Array(piece.replacing("'", with: "’"))
            for word in Words.read(piece) {
                count.all += 1
                let whole = piece.words(at: word.range.lowerBound..<word.end).lowercased().replacing("'", with: "’")
                if spokenWords.contains(word.key.lowercased()) || whole.contains("’") && !whole.hasSuffix("’s") { count.loose += 1 }
            }
            // "’em" and "nothin’", where the mark stands outside the word.
            for (index, letter) in letters.enumerated() where letter == "’" {
                let isAfter = index > 0 && letters[index - 1].isLetter, isBefore = index + 1 < letters.count && letters[index + 1].isLetter
                if isAfter != isBefore { count.loose += 1 }
            }
        }
        return count
    }

    private static let spokenWords: Set<String> = [
        "gonna", "wanna", "gotta", "dunno", "lemme", "gimme", "innit", "ya", "yeah", "yep", "nope", "aye", "nah", "kinda", "sorta", "outta", "wot", "summat", "nowt", "owt", "ye", "yer",
    ]
}
