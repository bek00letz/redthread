@testable import AppleSuggester
import FoundationModels
import StoryMemory
import Testing

struct PlainLinesTests {
    let passage = "Inspector Quist opened the freezer. “Get Maud Ferrier out,” he said. Maud had seen. The inspector left St. Jude's on Monday, and Winnie cried."

    @Test func aLineIsKeptOnlyIfItsWordsAreInThePassage() throws {
        let names = try PlainLines.names(in: """
            Here are the names:
            - person: Inspector Quist
            person: "Maud Ferrier"
            person: Maud = Maud Ferrier
            person: the inspector = Inspector Quist
            person: his wife
            person: Eleanor
            person: Win
            place: St. Jude’s
            place: the freezer
            animal: Winnie
            Winnie is a person.
            """, of: passage)
        #expect(names == [
            .init("Inspector Quist", .person), .init("Maud Ferrier", .person), .init("Maud", .person, sameAs: "Maud Ferrier"),
            .init("The inspector", .person, form: .title, sameAs: "Inspector Quist"), .init("St. Jude's", .place),
        ])
    }

    @Test func aFullerNameThatWasNotListedIsAdded() throws {
        #expect(try PlainLines.names(in: "person: Maud = Maud Ferrier", of: passage).map(\.written) == ["Maud", "Maud Ferrier"])
        #expect(try PlainLines.names(in: "person: Maud = Maud Smith", of: passage) == [.init("Maud", .person)])
    }

    @Test func nobodyIsAnAnswerAndAnApologyIsARefusal() throws {
        #expect(try PlainLines.names(in: "none", of: passage).isEmpty)
        #expect(throws: SuggesterProblem.refused) { try PlainLines.names(in: "I’m sorry, but I can’t help with that.", of: passage) }
        #expect(throws: SuggesterProblem.unreadable) { try PlainLines.names(in: "What a story.", of: passage) }
        #expect(throws: SuggesterProblem.unreadable) { try PlainLines.names(in: "", of: passage) }
    }

    @Test func theSecondAnswerOnlyCountsForTheWordsAskedAbout() {
        let first: [Suggestion.Name] = [.init("Inspector Quist", .person), .init("Maud Ferrier", .person)]
        let names = PlainLines.adding(
            "Maud = Maud Ferrier  \nWinnie = person\nMonday: neither\nthe inspector = Inspector Quist\nJude: person\nSt. Jude's: place",
            about: ["Maud", "Winnie", "Monday", "the inspector", "St. Jude's"], to: first, of: passage
        )
        #expect(names.dropFirst(2) == [
            .init("Maud", .person, sameAs: "Maud Ferrier"), .init("Winnie", .person),
            .init("the inspector", .person, form: .title, sameAs: "Inspector Quist"), .init("St. Jude's", .place),
        ])
    }

    @Test func onlyAPlainNeitherSaysThatAWordIsNoName() {
        let words = ["Monday", "Winnie", "Maud", "The inspector", "Jude"]
        let no = PlainLines.notNames(in: "Monday: neither\nWinnie = neither\nMaud: neither of them\nThe inspector: neither\nEleanor: neither", about: words, beside: [])
        #expect(no == ["Monday", "Winnie"])
        #expect(PlainLines.notNames(in: "Winnie: person\nWinnie: neither", about: words, beside: [.init("Winnie", .person)]).isEmpty)
    }

    @Test func namesLeftOutAreAskedAbout() {
        let first: [Suggestion.Name] = [.init("Inspector Quist", .person), .init("Maud Ferrier", .person), .init("St. Jude's", .place)]
        let words = LeftOut.words(in: passage, after: first, language: "en")
        #expect(Set(words).isSuperset(of: ["Maud", "Winnie", "The inspector"]))
        #expect(!words.contains("Get") && !words.contains("Quist") && !words.contains("Jude"))
        #expect(LeftOut.words(in: "He met Mrs. Strake and Beth's brother.", after: [], language: "en") == ["Mrs. Strake", "Beth"])
        #expect(LeftOut.words(in: "it was quiet, and nobody came.", after: [], language: "en").isEmpty)
        // A very long run of capitals is not a list of names.
        #expect(LeftOut.words(in: "so " + (1...60).map { "Ab\($0), Cd\($0) and" }.joined(separator: " "), after: [], language: "en").count == 16)
    }

    @Test func aSafetyBlockIsARefusal() {
        func problem(_ error: any Error) -> SuggesterProblem? { AppleSuggester.problem(error) as? SuggesterProblem }
        let context = LanguageModelSession.GenerationError.Context(debugDescription: "May contain unsafe content")
        #expect(problem(LanguageModelSession.GenerationError.guardrailViolation(context)) == .refused)
        #expect(problem(LanguageModelSession.GenerationError.rateLimited(context)) == .unavailable)
        #expect(problem(LanguageModelSession.GenerationError.exceededContextWindowSize(context)) == .unreadable)
        #expect(problem(SuggesterProblem.refused) == .refused)
        #expect(AppleSuggester.problem(CancellationError()) is CancellationError)
    }
}
