import Foundation
@testable import OnlineClient
import OnlineHelper
import OnlineModels
import Testing

/// A key never stands in a file, a log or an error, and never goes to another address than its own.
struct KeyTests {
    let key = Invented.key(Invented.anthropic)

    @Test func itIsNeverShown() {
        var dumped = ""
        dump(key, to: &dumped)
        dump(OnlineRequest.models(Invented.anthropic, key), to: &dumped)
        let shown = ["\(key)", String(reflecting: key), String(describing: Optional(key)), "\([key.address: key])", "\(Invented.ask(Invented.anthropic))", dumped]
        for text in shown { #expect(!text.contains(Invented.secret), "\(text)") }
        // Otherwise it would only take one careless line to write it into a file.
        #expect(!((key as Any) is any Encodable))
        #expect(!((Invented.ask(Invented.anthropic) as Any) is any Encodable))
    }

    @Test(arguments: ["", "  ", "two words", "line\nX-Other: 1", "pass\u{0}word", "schlüssel"]) func whatIsNoKey(_ typed: String) {
        #expect(ServiceKey(typed, for: Invented.anthropic.address) == nil)
    }

    @Test func pastedWithALineBreak() { #expect(ServiceKey(" \(Invented.secret)\n", for: Invented.anthropic.address) == key) }

    @Test func itGoesToNoOtherAddress() async {
        let network = InventedNetwork(.init(body: Invented.completion("Wenna")))
        let helper = await helper(network, yesTo: Invented.openAI)
        for request in [
            OnlineRequest.models(Invented.openAI, key), .tryOut(Invented.openAI, key, model: Invented.model),
            .ask(Invented.question, Invented.openAI, key, model: Invented.model, for: Invented.errand),
        ] { #expect(await helper.reply(to: request) == .problem(.otherAddress)) }
        #expect(network.sent.isEmpty)
    }

    @Test func itStandsInOnePlaceOfTheRequest() async {
        let network = InventedNetwork(.init(body: Invented.message("Wenna")))
        _ = await helper(network, yesTo: Invented.anthropic).reply(to: Invented.ask(Invented.anthropic))
        let request = network.sent[0]
        #expect(request.allHTTPHeaderFields?.filter { $0.value.contains(Invented.secret) }.keys.sorted() == ["Authorization"])
        #expect(!request.url!.absoluteString.contains(Invented.secret))
        #expect(!network.bodies[0].contains(Invented.secret))
    }

    /// Some services repeat a part of the key in their answer to a wrong one.
    @Test func itIsInNoAnswerAndNoFile() async throws {
        let notebook = InventedNotebook()
        for answer in [
            InventedNetwork.Answer(status: 401, body: TalkingTests.openAI("invalid_request_error", code: "invalid_api_key", "Incorrect API key provided: \(Invented.secret)")),
            .init(status: 400, body: TalkingTests.openAI("new", code: "new", Invented.page + Invented.secret)), .init(status: 302, headers: ["Location": "https://elsewhere.example/?key=\(Invented.secret)"]),
            .init(body: "{\"error\":\"\(Invented.secret)\"}"), .init(error: .timedOut), .init(body: Invented.completion("Wenna")),
        ] {
            let helper = await helper(InventedNetwork(answer), notebook, yesTo: Invented.openAI)
            for request in [Invented.ask(Invented.openAI), .models(Invented.openAI, Invented.key(Invented.openAI)), .sent(book: "book-1"), .yeses(book: "book-1")] {
                let reply = await helper.reply(to: request)
                let text = "\(reply)" + String(decoding: try JSONEncoder().encode(reply), as: UTF8.self)
                #expect(!text.contains(Invented.secret) && !text.contains("Corin"), "\(text)")
            }
        }
        #expect(!notebook.names.isEmpty)
        #expect(!notebook.text.contains(Invented.secret))
    }

    /// The real keychain is compiled and never used here: macOS could ask whoever runs this for a password.
    @Test func noTestTouchesTheKeychain() throws {
        let package = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let tests = try FileManager.default.contentsOfDirectory(at: package.appending(path: "Tests/OnlineModelsTests"), includingPropertiesForKeys: nil)
        for file in tests { #expect(try !String(contentsOf: file, encoding: .utf8).contains("import " + "KeychainKeys")) }
        let manifest = try String(contentsOf: package.appending(path: "Package.swift"), encoding: .utf8)
        let testTarget = try #require(manifest.split(separator: "\n").first { $0.contains(".testTarget") })
        #expect(!testTarget.contains("KeychainKeys"))
    }
}
