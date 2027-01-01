import LanguageModels
import ProjectModel
import Testing
@testable import Wording

@Suite("What is sent")
struct SelectedWordsTests {
    @Test("Only the words, a little around them, and the names in that. Nothing else of the book")
    func nothingElse() throws {
        let far = "Brannoch had buried the lantern under the chapel, and nobody knew. "
        let book = try Book(String(repeating: far, count: 12), "Ysmay counted the boats. She went down to the quay slowly. The tide was out.", String(repeating: far, count: 12))
        let words = try book.select("She went down to the quay slowly."), question = WordingAsker(Invented()).question(about: words)
        #expect(words.text == "She went down to the quay slowly." && words.before == "Ysmay counted the boats." && words.after == "The tide was out.")
        #expect(words.names == ["Ysmay"])
        #expect(question.text == "Words:\nShe went down to the quay slowly.\n\nBefore them:\nYsmay counted the boats.\n\nAfter them:\nThe tide was out.\n\nNames:\nYsmay")
        #expect(!question.text.contains("Brannoch") && !question.text.contains("lantern"))
    }

    @Test("What is around the words is never long, also where a paragraph is one sentence")
    func aLittle() throws {
        let long = String(repeating: "and the rope went round the post ", count: 60)
        let words = try Book(long + "then it held fast " + long).select("then it held fast")
        #expect(words.before.count <= SelectedWords.around && words.after.count <= SelectedWords.around)
        #expect(words.before.count > 200 && words.after.count > 200 && words.after.hasPrefix("and the rope"))
        // At the edge of a paragraph the one beside it is read.
        #expect(try Book("The bell rang twice.", "Nobody came.").select("Nobody came.").before == "The bell rang twice.")
    }

    @Test("No help with an empty place, with a hole, with a heading or with a whole page")
    func refused() throws {
        let book = try Book("She wore [what kind of coat] and a hat.", "   ", String(repeating: "It rained on the quay. ", count: 7))
        #expect(throws: SelectedWords.Unsuited.nothing) { try SelectedWords(3..<3, in: book.id, of: book.project, names: []) }
        #expect(throws: SelectedWords.Unsuited.nothing) { try SelectedWords(try book.place("   "), in: book.id, of: book.project, names: []) }
        #expect(try book.refusal("kind of") == .hole)
        #expect(try book.refusal("[what kind of coat]") == .hole)
        #expect(try book.refusal(String(repeating: "It rained on the quay. ", count: 7)) == .tooLong)
        #expect(try Book(String(repeating: "and on ", count: 130)).refusal(String(repeating: "and on ", count: 130)) == .tooLong)
        #expect(try Book("The Lantern", kind: .heading).refusal("Lantern") == .notText)
        #expect(try Book("She drew an ⏎ in the sand.").refusal("She drew") == .notText)
    }

    @Test("Half a word becomes a whole one, and the spaces beside it stay out")
    func wholeWords() throws {
        #expect(try Book("The harbour was quiet.").select("bour was qui").text == "harbour was quiet")
        #expect(try Book("The harbour was quiet.").select(" harbour ").text == "harbour")
    }

    @Test("A hole and a line that ends with Shift-Return go as signs, and what the hole says stays at home")
    func signs() throws {
        let words = try Book("She wore [the red coat?] and a hat.\u{2028}It was late.").select("She wore [the red coat?] and a hat.\u{2028}It was late.")
        #expect(words.text == "She wore [1] and a hat. ⏎ It was late.")
        #expect(!WordingAsker(Invented()).question(about: words).text.contains("red coat"))
        // The author's own number is no sign.
        #expect(try Book("As he wrote [1], it [when?] rained.").select("As he wrote [1], it [when?] rained.").text == "As he wrote [1], it [2] rained.")
        #expect(try Book("It rained.", "Nobody came.").select("It rained.\nNobody came.").text == "It rained. ¶ Nobody came.")
    }
    @Test("A hole beside the words doesn't say what it is about either")
    func holeBeside() throws {
        let words = try Book("She wore [the red coat?] that day. It was late.").select("It was late.")
        #expect(!words.before.contains("red") && words.before.contains("She wore"))
    }
}
