import ProjectModel
import Testing

/// Every form of a word the book knows is right, and a slip of it is not.
@Suite("Words of the book's own")
struct OwnWordsTests {
    private let words = OwnWords(["Ilse Fenn", "Jones", "Marx", "Brandt", "Anne-Marie", "O’Brennic", "Straußl", "vlenn", "de Vosk"])

    @Test("The name, each of its words, its possessives and its plurals, with either apostrophe", arguments: [
        "Ilse Fenn", "Ilse", "Fenn", "Ilse’s", "Ilse's", "Fenn’ll", "Fenns", "Fenns’", "Fenns'", "Ilse Fenn’s",
        "Jones", "Jones’", "Jones’s", "Joneses", "Joneses’", "Marxes", "Brandts", "Anne-Marie’s", "O'Brennic", "O’Brennics",
        "FENN", "FENN’S", "FENNS", "ILSE FENN", "JONESES", "STRAUSSL", "O'BRENNIC", "vlenn", "Vlenn", "VLENN", "vlenns", "De", "Vosk",
    ])
    func forms(_ word: String) { #expect(words.contains(word)) }

    @Test("Small letters, other letters and endings that are none stay as they are", arguments: [
        "", "s", "’s", "’", "ilse", "fenns", "Fen", "Fennn", "Fennes", "Fenn’x", "Joness", "Marxs", "Ilsa", "Anne", "VLEN", "FeNN", "Brennic",
    ])
    func slips(_ word: String) { #expect(!words.contains(word)) }

    @Test("It says which word it means, as that was given")
    func origin() {
        #expect(words.known(as: "O'BRENNIC'S") == ["O’Brennic"])
        #expect(words.known(as: "Vlenn’s") == ["vlenn"])
        #expect(OwnWords(["Fenn", "fenn"]).known(as: "FENNS") == ["Fenn", "fenn"])
        #expect(OwnWords([]).known(as: "Fenn") == [])
    }
}
