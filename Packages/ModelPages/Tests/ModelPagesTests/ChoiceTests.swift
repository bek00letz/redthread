import Foundation
import LanguageModels
import OnlineModels
import StoryReading
import Testing
@testable import ModelPages

@MainActor struct ChoiceTests {
    @Test func whoeverNeverAddsOneHasApples() {
        let choices = ModelChoices()
        #expect(choices.doing(.names) == .apple)
        #expect(choices.doing(.ties) == .nobody, "Apple’s was measured and isn’t good enough")
        #expect(choices.line == "Names by Apple’s model, ties and facts by plain rules")
        let model = Bench().models.readingModel(for: { "book-1" })
        #expect(model.names != nil && model.ties == nil && model.facts == nil && !model.access(for: .names).waitsForAuthor)
    }

    @Test func theFirstOneDoesEverythingAndTheNextStandsReady() {
        var choices = ModelChoices()
        choices.add(Invented.sonnet)
        #expect(Job.allCases.allSatisfy { choices.doing($0) == .added(Invented.sonnet.id) })
        #expect(choices.line == "Read by Claude Sonnet 5.6")
        choices.add(Invented.small)
        #expect(choices.everything == .added(Invented.sonnet.id))
        #expect(choices.reading == [Invented.sonnet])

        choices.choose(.apple, for: .names)
        #expect(choices.line == "Names by Apple’s model, ties and facts by Claude Sonnet 5.6")
        // Whatever everything else is, this stays until the author says "Same as above".
        choices.everything = .nobody
        #expect((choices.doing(.names), choices.doing(.ties)) == (.apple, .nobody))
        choices.choose(nil, for: .names)
        #expect(choices.line == "Read by plain rules only")
    }

    @Test func oneThatIsNotGoodEnoughReadsChaptersOnlyWhenToldTo() {
        var choices = ModelChoices()
        choices.add(Invented.small)
        #expect(Job.reading.map(choices.doing) == [.added(Invented.small.id), .nobody, .nobody])
        choices.choose(.added(Invented.small.id), for: .ties)
        #expect(choices.doing(.ties) == .added(Invented.small.id) && choices.doing(.facts) == .nobody)
        #expect(choices.line == "Names and ties by GPT small, facts by plain rules")
    }

    /// What is on people's Macs says it with the word for ties.
    @Test func choicesOfAnOlderBuildAreRead() throws {
        var choices = ModelChoices()
        choices.add(Invented.small)
        let text = String(decoding: try JSONEncoder().encode(choices), as: UTF8.self)
        #expect(text.contains(#""isGoodForTies":false"#))
        #expect(try JSONDecoder().decode(ModelChoices.self, from: Data(text.utf8)) == choices)
    }

    @Test func removingOneNeverChoosesAnotherPaidOne() async throws {
        let bench = Bench(Invented.sonnet, Invented.small), models = bench.models
        try await bench.keys.keep(ServiceKey(Invented.secret, for: Invented.anthropic.address)!)
        models.choose(.added(Invented.sonnet.id), for: .ties)
        await models.remove(Invented.sonnet)
        #expect(models.choices.everything == .apple && models.choices.own(.ties) == nil)
        #expect(await bench.keys.all.isEmpty, "Nothing needs the key any more")
    }

    /// Whoever adds it again one day is asked again.
    @Test func theYesesOfAServiceGoWithItsLastModel() async throws {
        let other = AddedModel(OnlineCard(id: "claude-small"), at: Invented.anthropic), bench = Bench(Invented.sonnet, other, Invented.small)
        for service in [Invented.anthropic, Invented.openAI] {
            _ = try await bench.helper.send(.sayYes(book: "book-1", service, words: 100))
            bench.models.remember(Invented.book, service.address, for: [.names])
        }
        #expect(await bench.models.remove(other) == [])
        #expect(await bench.helper.yeses.count == 2, "The other one still needs it")
        #expect(await bench.models.remove(Invented.sonnet) == [])
        #expect(await bench.helper.yeses.map(\.address) == [Invented.openAI.address])
        #expect(bench.models.books["book-1"]?.yeses == [Invented.openAI.address])
        bench.helper.isFull = true
        #expect(await bench.models.remove(Invented.small) == .yeses, "It is said if that can't be noted")
    }

    @Test func aKeyThatCantBeTakenOutIsSaid() async throws {
        let bench = Bench(Invented.sonnet)
        await bench.keys.fail(.notAllowed)
        #expect(await bench.models.remove(Invented.sonnet) == .key)
        #expect(!bench.models.hasAdded)
    }

    @Test func theKeyStaysAsLongAsAnotherModelNeedsIt() async throws {
        let other = AddedModel(OnlineCard(id: "claude-small"), at: Invented.anthropic), bench = Bench(Invented.sonnet, other)
        try await bench.keys.keep(ServiceKey(Invented.secret, for: Invented.anthropic.address)!)
        await bench.models.remove(other)
        #expect(await bench.keys.all.count == 1)
    }

    @Test func choicesAreThereAfterTheNextStart() {
        let bench = Bench(Invented.sonnet)
        bench.models.choose(.apple, for: .names)
        #expect(bench.again().choices == bench.models.choices)
        bench.defaults.set(Data("[".utf8), forKey: "Models")
        #expect(bench.again().choices == ModelChoices(), "What can’t be read is as if nothing was chosen")
    }

    /// One question at a time for each model, whatever book or job it is for.
    @Test func booksShareTheLineOfAModel() {
        let models = Bench(Invented.sonnet).models, one = models.readingModel(for: { "book-1" }), two = models.readingModel(for: { "book-2" })
        #expect(one.access(for: .names).line === two.access(for: .names).line && ReadingJob.allCases.allSatisfy { one.access(for: $0).line === one.access(for: .names).line })
        #expect(ReadingJob.allCases.allSatisfy { one.access(for: $0).waitsForAuthor })
        #expect(one.names?.fingerprint == two.names?.fingerprint)
    }

    /// The helper stops at twice what the author was told, so both have to count alike.
    @Test func whatIsShownIsCountedLikeWhatIsSent() {
        for text in ["", "Wenna climbed the well-worn stairs.", "他们在灯塔上等着。", TryOut.page] { #expect(Asking.words(in: text) == OnlineQuestion.words(in: text)) }
        #expect(Asking.words(in: "他们在灯塔上等着。") > 1)
    }

    @Test func aTryOutShowsWhetherAModelIsGoodForChapters() {
        func result(_ answer: String) -> TryOutResult { TryOutResult(answer, after: .milliseconds(4_200)) }
        let good = result(Invented.good.replacing("\\n", with: "\n"))
        #expect(good.isGoodForChapters)
        #expect(good.words == "Tried on a page we made up, in 4 seconds. It found 3 ties, and every quote stands in the text. Nothing of yours was sent.")
        #expect(!result("Corin | brother | Wenna Tarrow | Her brother Corin").isGoodForChapters)
        #expect(!result("Corin | brother | Wenna Tarrow | Her brother Corin\nIsolde Pask | wife | Corin | his dear wife\nWenna | works for | Captain Drewe | He paid Wenna").isGoodForChapters)
        #expect(result("I would be happy to help.").words.contains("didn’t say who is what"))
    }

    /// Somebody typed Google's address in before the app knew it. Key, yes, choices and answers all go by what stays as it was.
    @Test func aGoogleThatWasTypedInIsGoogle() async throws {
        let address = Invented.google.address, bench = Bench(Invented.sonnet)
        let model = AddedModel(OnlineCard(id: "models/gemini-9-lamp"), at: Service("My Gemini", at: address))
        bench.models.change { $0.add(model) }
        bench.models.choose(.added(model.id), for: .names)
        try await bench.keys.keep(ServiceKey(Invented.secret, for: address)!)
        _ = try await bench.helper.send(.sayYes(book: "book-1", model.service, words: 100))
        bench.models.remember(Invented.book, address, for: [.names])

        let models = bench.again()
        #expect(models.choices.added.map(\.service) == [Invented.anthropic, Invented.google])
        #expect(models.choices.added.map(\.id) == [Invented.sonnet.id, model.id])
        #expect(models.choices.line == "Names by gemini-9-lamp, ties and facts by Claude Sonnet 5.6")
        #expect(models.books["book-1"]?.yeses == [address])
        #expect(await bench.helper.yeses.map(\.address) == [address])
        #expect(await bench.keys.all[address]?.secret == Invented.secret)

        // Added again, from a list that writes it the other way, it is still the same one.
        models.change { $0.add(AddedModel(OnlineCard(id: "gemini-9-lamp", holds: 200_000), at: Invented.google)) }
        #expect(models.choices.added.map(\.id) == [Invented.sonnet.id, model.id])
        #expect(models.choices.doing(.names) == .added(model.id) && models.choices.model(model.id)?.card.holds == 200_000)
    }

    @Test(arguments: Service.known) func theQuestionSaysWhatAServiceDoes(_ service: Service) throws {
        let words = try #require(service.words)
        let consent = Consent(Invented.book, to: AddedModel(OnlineCard(id: "lamp"), at: service), for: [.ties], Invented.waiting[.ties]!)
        let page = Shown(ConsentPage(consent, Invented.waiting, Bench().models, example: { nil }, onDone: { _ in }, onCancel: {}))
        #expect(page.says(words.payment) && page.says(words.promise) && page.says("Looked up on"))
        #expect(page.says("Read it on their site"))
        #expect(page.says("Open the page for keys") == (words.toCheck != nil))
        if let check = words.toCheck { #expect(page.says(check)) }
    }

    /// The app can't see which kind of key it is.
    @Test func googlesQuestionSpeaksOfUnpaidKeys() {
        let consent = Consent(Invented.book, to: AddedModel(OnlineCard(id: "lamp"), at: Invented.google), for: [.ties], Invented.waiting[.ties]!)
        for words in ["With an unpaid key", "people may read it", "European Economic Area", "can’t see which kind", "“Plan”"] { #expect(consent.promise.text.contains(words)) }
        #expect(consent.tokens.contains("With a paid key you pay Google"))
        #expect(Consent(Invented.book, to: AddedModel(OnlineCard(id: "lamp"), at: Invented.copy), for: [.ties], Invented.waiting[.ties]!).promise.text.hasPrefix("We don’t know"))
    }
}
