import NaturalLanguage
import StoryMemory
import Testing

/// Without word data for a language nobody may be told anything about its words.
struct WordTaggerTests {
    /// Says the same about every word, as a Mac without the data does: "other" in some languages, a noun in others.
    final class Same: WordTagger {
        let answer: NLTag?
        init(_ answer: NLTag?) { self.answer = answer }
        func tag(at position: Int, in text: String, _ scheme: NLTagScheme, language: String) -> NLTag? { answer }
    }

    @Test(arguments: [NLTag.otherWord, .noun, .verb, nil])
    func anAnswerThatIsAlwaysTheSameIsNoWordData(_ answer: NLTag?) {
        for language in KnownWord.table.keys {
            #expect(!Same(answer).hasWordData(language))
            #expect(Same(answer).words(.verb, in: "The boy walked.", language: language) == nil)
        }
    }

    @Test func aLanguageNobodyCheckedCountsAsUnknown() {
        #expect(!Same(.verb).hasWordData("tr"))
        #expect(!Same(.verb).hasWordData("en", asking: []))
    }

    /// Whether this Mac has the data or not, both answers are honest.
    @Test func theMacSaysWhereTheVerbsAreOrThatItCannotTell() {
        let verbs = MacTagger().words(.verb, in: "The boy walked home.", language: "en")
        #expect(verbs == nil || verbs == [8])
        #expect(MacTagger().words(.verb, in: "Мальчик шёл домой.", language: "ru") == nil)
    }
}
