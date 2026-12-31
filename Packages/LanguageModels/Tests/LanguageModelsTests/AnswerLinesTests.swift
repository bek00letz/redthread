import LanguageModels
import Testing

struct AnswerLinesTests {
    @Test func linesWithoutEmptyOnes() { #expect(AnswerLines.read("one\n\n two\r\nthree\n") == ["one", " two", "three"]) }

    @Test func anEndlessAnswerIsCut() {
        #expect(AnswerLines.read(String(repeating: "person: Wenna\n", count: 20_000)).count == AnswerLines.most)
        #expect(AnswerLines.read("one\n" + String(repeating: "x", count: 100_000) + "\ntwo") == ["one", "two"])
    }
}
