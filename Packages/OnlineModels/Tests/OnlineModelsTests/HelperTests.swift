import Foundation
import OnlineHelper
import OnlineModels
import Testing

/// Nothing leaves without a yes, and nobody can go round the helper.
struct HelperTests {
    let network = InventedNetwork(.init(body: Invented.message("Wenna")))
    let notebook = InventedNotebook()

    @Test func nothingLeavesWithoutAYes() async {
        let helper = await helper(network, notebook)
        #expect(await helper.reply(to: Invented.ask(Invented.anthropic)) == .problem(.noYes))
        #expect(network.sent.isEmpty)
        #expect(notebook.names.isEmpty, "What wasn't sent isn't noted as sent")
    }

    @Test func aYesIsForOneBookAndOneService() async {
        let helper = await helper(network, notebook, yesTo: Invented.anthropic)
        #expect(await helper.reply(to: Invented.ask(Invented.anthropic, for: Errand(book: "book-2", job: "ties"))) == .problem(.noYes))
        #expect(await helper.reply(to: Invented.ask(Invented.openAI)) == .problem(.noYes))
        // The name is only what the author reads. The address decides.
        var disguised = Invented.anthropic
        disguised.address = Invented.copy.address
        #expect(await helper.reply(to: Invented.ask(disguised)) == .problem(.noYes))
        #expect(network.sent.isEmpty)

        // Another job, and another model of the same service, don't ask again.
        let other = OnlineRequest.ask(Invented.question, Invented.anthropic, Invented.key(Invented.anthropic), model: OnlineCard(id: "lamp-2"), for: Errand(book: "book-1", job: "facts"))
        #expect(await helper.reply(to: other) == .answer("Wenna", Used(read: 25, written: 7)))
        #expect(network.sent.count == 1)
    }

    @Test func noBookIsNoYes() async {
        let helper = await helper(network, notebook)
        _ = await helper.reply(to: .sayYes(book: "", Invented.anthropic, words: 1_000))
        #expect(await helper.reply(to: Invented.ask(Invented.anthropic, for: Errand(book: "", job: "ties"))) == .problem(.noYes))
        #expect(network.sent.isEmpty)
    }

    @Test func aYesCanBeTakenBackAndStaysOtherwise() async {
        let first = await helper(network, notebook, yesTo: Invented.anthropic)
        #expect(await first.reply(to: .yeses(book: "book-1")) == .yeses([Yes(book: "book-1", address: Invented.anthropic.address, given: Invented.day, most: 2_000)]))
        // The helper is started anew by macOS all the time.
        let second = Helper(network, notebook)
        #expect(await second.reply(to: Invented.ask(Invented.anthropic)) == .answer("Wenna", Used(read: 25, written: 7)))
        #expect(await second.reply(to: .takeBack(book: "book-1", Invented.anthropic.address)) == .done)
        #expect(await second.reply(to: Invented.ask(Invented.anthropic)) == .problem(.noYes))
        #expect(network.sent.count == 1)
    }

    /// The page has eight words, and with ten shown there is room for two of them.
    @Test func itStopsAtTwiceTheAmountShown() async {
        let first = await helper(network, notebook), again = Invented.ask(Invented.anthropic)
        #expect(OnlineQuestion.words(in: Invented.page) == 8)
        #expect(await first.reply(to: .sayYes(book: "book-1", Invented.anthropic, words: 10)) == .done)
        for _ in 0..<2 { #expect(await first.reply(to: again) == .answer("Wenna", Used(read: 25, written: 7))) }
        #expect(await first.reply(to: again) == .problem(.amountReached))
        // A new start of the helper forgets nothing.
        let second = Helper(network, notebook, now: { Invented.day })
        #expect(await second.reply(to: again) == .problem(.amountReached))
        #expect(network.sent.count == 2)

        // The author saw the new amount. What was left doesn't add up.
        for _ in 0..<2 { #expect(await second.reply(to: .readOn(book: "book-1", Invented.anthropic.address, words: 4)) == .done) }
        #expect(await second.reply(to: again) == .answer("Wenna", Used(read: 25, written: 7)))
        #expect(await second.reply(to: again) == .problem(.amountReached))
        #expect(network.sent.count == 3)
    }

    @Test func readingOnIsNoYes() async {
        let helper = await helper(network, notebook, yesTo: Invented.anthropic)
        #expect(await helper.reply(to: .readOn(book: "book-1", Invented.openAI.address, words: 100)) == .problem(.noYes))
        #expect(await helper.reply(to: .readOn(book: "book-2", Invented.anthropic.address, words: 100)) == .problem(.noYes))
        #expect(await helper.reply(to: Invented.ask(Invented.openAI)) == .problem(.noYes))
        #expect(Yes.most(shown: -5) == 0 && Yes.most(shown: .max) == Count.most)
        #expect(network.sent.isEmpty)
    }

    @Test func aYesNobodyCanReadIsNone() async {
        notebook.put("[{\"book\":", "yeses")
        let helper = await helper(network, notebook)
        #expect(await helper.reply(to: Invented.ask(Invented.anthropic)) == .problem(.noYes))
        #expect(network.sent.isEmpty)
        #expect(notebook.names == ["yeses aside"])
    }

    @Test func theTryOutAndTheListHaveNoWordOfTheAuthor() async throws {
        let network = InventedNetwork(.init(body: #"{"data":[{"id":"lamp-1"}],"has_more":false}"#), .init(body: Invented.message("Corin")))
        let helper = await helper(network)
        let key = Invented.key(Invented.anthropic)
        #expect(await helper.reply(to: .models(Invented.anthropic, key)) == .models([OnlineCard(id: "lamp-1")]))
        #expect(await helper.reply(to: .tryOut(Invented.anthropic, key, model: Invented.model)) == .answer("Corin", Used(read: 25, written: 7)))
        #expect(network.sent[0].httpBody == nil)
        let sent = try #require(try JSONSerialization.jsonObject(with: network.sent[1].httpBody!) as? [String: Any])
        #expect(sent["system"] as? String == TryOut.question.instructions)
        #expect((sent["messages"] as? [[String: String]])?.map { $0["content"] } == [TryOut.question.text])
    }

    @Test func whatIsSentIsNotedFirst() async throws {
        let helper = await helper(network, notebook, yesTo: Invented.anthropic)
        notebook.isFull = true
        #expect(await helper.reply(to: Invented.ask(Invented.anthropic)) == .problem(.notNoted))
        #expect(network.sent.isEmpty)

        notebook.isFull = false
        _ = await helper.reply(to: Invented.ask(Invented.anthropic))
        _ = await helper.reply(to: Invented.ask(Invented.anthropic))
        var line = Sent(Invented.errand, to: Invented.anthropic, model: "lamp-1", at: Invented.day)
        (line.questions, line.words, line.used) = (2, 16, Used(read: 50, written: 14))
        #expect(await helper.reply(to: .sent(book: "book-1")) == .sent([line]))
        #expect(await helper.reply(to: .sent(book: "book-2")) == .sent([]))
        #expect(!notebook.text.contains("Wenna"), "The list keeps no word of the book")
    }

    @Test func whatIsPaidForIsCountedAlsoWhenItIsOfNoUse() async {
        let network = InventedNetwork(.init(body: Invented.message("", stop: "refusal")))
        let helper = await helper(network, notebook, yesTo: Invented.anthropic)
        #expect(await helper.reply(to: Invented.ask(Invented.anthropic)) == .problem(.refused))
        guard case .sent(let lines, _) = await helper.reply(to: .sent(book: "book-1")) else { return #expect(Bool(false)) }
        #expect(lines.map(\.used) == [Used(read: 25, written: 7)])
    }

    @Test func aYesThatCouldNotBeWrittenIsNone() async {
        notebook.isFull = true
        let helper = await helper(network, notebook)
        #expect(await helper.reply(to: .sayYes(book: "book-1", Invented.anthropic, words: 1_000)) == .problem(.notNoted))
        #expect(await helper.reply(to: Invented.ask(Invented.anthropic)) == .problem(.noYes))
        #expect(network.sent.isEmpty)
    }

    @Test func filesInTheHelpersOwnFolder() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let notebook = FileNotebook(in: folder)
        #expect(try notebook.read("yeses") == nil)
        try notebook.write(Data("[]".utf8), "yeses")
        #expect(try notebook.read("yeses") == Data("[]".utf8))
        try notebook.setAside("yeses")
        #expect(try notebook.read("yeses") == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 1)
    }
}
