import Foundation
import OnlineModels
import Testing

struct ServiceTests {
    @Test(arguments: [
        ("https://api.example.com/v1", "https://api.example.com/v1"), ("api.example.com/v1/", "https://api.example.com/v1"),
        (" HTTPS://API.Example.com:443/V1 ", "https://api.example.com/V1"), ("https://api.example.com:8443", "https://api.example.com:8443"),
    ]) func onePlaceHasOneAddress(_ typed: String, _ address: String) { #expect(ServiceAddress(typed)?.description == address) }

    @Test(arguments: [
        "", "http://api.example.com", "ftp://api.example.com", "https://", "https://name:word@api.example.com", "https://api.example.com/?key=1",
        "https://api.example.com/#a", "https://api.example.com/v1 x", "file:///etc/hosts",
    ]) func whatIsNoSecureAddress(_ typed: String) {
        #expect(ServiceAddress(typed) == nil)
        #expect(throws: (any Error).self) { try JSONDecoder().decode([ServiceAddress].self, from: JSONEncoder().encode([typed])) }
    }

    @Test func theKnownServices() {
        #expect(Set(Service.known.map(\.address)).count == Service.known.count)
        for service in Service.known {
            for page in [service.keysPage, service.creditPage, service.limitsPage, service.pricesPage, service.privacyPage] { #expect(page?.scheme == "https", "\(service.name)") }
        }
        #expect(Service.known.map(\.name) == ["Anthropic", "OpenAI", "Google"])
    }

    /// Whoever adds a service is told here what is still missing.
    @Test(arguments: Service.known) func aKnownServiceHasAllItsWords(_ service: Service) throws {
        let words = try #require(service.words)
        #expect(!words.models.isEmpty && words.lookedUp > Date(timeIntervalSince1970: 1_790_000_000))
        for text in [words.cost, words.payment, words.promise, words.toCheck, words.wrongKey, words.notAllowed].compactMap(\.self) {
            #expect(text.hasSuffix(".") && !text.contains("!") && text.first?.isUppercase == true, "\(text)")
        }
        #expect(!words.keyStarts.isEmpty)
        for start in words.keyStarts {
            #expect(start == start.lowercased())
            #expect(Service.owner(ofKey: start.uppercased() + "invented") == service, "No other service has keys that begin like that")
        }
        #expect(Service.known(at: service.address) == service)
    }

    @Test(arguments: Service.onThisMac) func aProgramHasAllItsWords(_ service: Service) throws {
        let words = try #require(service.words), program = try #require(service.program)
        for text in [words.payment, words.promise, program.empty, program.notAllowed] { #expect(text.hasSuffix(".") && !text.contains("!"), "\(text)") }
        #expect(service.way.isForThisMac && service.address.isOnThisMac && program.page.scheme == "https" && service.privacyPage?.scheme == "https")
        #expect(Service.known(at: service.address) == service)
        #expect(try JSONDecoder().decode(Service.self, from: JSONEncoder().encode(service)) == service)
    }

    /// "localhost" is a name as well, and whoever can change a file of this Mac decides where it leads.
    @Test(arguments: [
        "http://localhost:11434", "http://ollama.local:11434", "http://127.0.0.1.example.com:11434", "http://127.1:11434", "http://[::1]:11434", "http://0.0.0.0:11434",
        "http://192.168.1.20:11434", "http://127.0.0.1:11434@example.com", "http://127.0.0.1:11434/v1", "http://127.0.0.1", "http://127.0.0.1:99999", "http://name@127.0.0.1:11434",
    ]) func onlyTheNumberOfThisMacIsThisMac(_ text: String) {
        #expect(throws: (any Error).self) { try JSONDecoder().decode([ServiceAddress].self, from: JSONEncoder().encode([text])) }
        #expect(ServiceAddress(text) == nil)
    }

    @Test func anAddressOnThisMacCantBeTyped() throws {
        let address = ServiceAddress.onThisMac(port: 11_434)
        #expect(ServiceAddress(address.description) == nil)
        #expect(try JSONDecoder().decode([ServiceAddress].self, from: JSONEncoder().encode([address])) == [address])
        // A secure address isn't one either, wherever it leads.
        #expect(ServiceAddress("https://127.0.0.1:11434")?.isOnThisMac == false)
    }

    /// Somebody typed it in before the app knew it.
    @Test(arguments: Service.known) func oneThatWasTypedInBecomesTheKnownOne(_ service: Service) throws {
        let typed = #"{"name":"Mine","address":"\#(service.address)","way":"like-openai"}"#
        #expect(try JSONDecoder().decode(Service.self, from: Data(typed.utf8)) == service)
        #expect(try JSONDecoder().decode(Service.self, from: JSONEncoder().encode(service)) == service)
        #expect(try JSONDecoder().decode(Service.self, from: JSONEncoder().encode(Invented.copy)) == Invented.copy)
    }

    /// A build from before there was Google knows three ways, and would forget every model over a fourth.
    @Test func anOlderBuildCanReadIt() throws {
        struct Old: Decodable { var way: String }
        for service in Service.known { #expect(["anthropic", "openai", "like-openai"].contains(try JSONDecoder().decode(Old.self, from: JSONEncoder().encode(service)).way)) }
    }

    @Test func whatOnlyGooglesKeysNeed() {
        #expect(OnlineProblem.wrongKey.words(Invented.google, model: "").text.contains("can take a minute"))
        #expect(OnlineProblem.notAllowed.words(Invented.google, model: "Lamp 1").text.contains("paid plan"))
        #expect(!OnlineProblem.wrongKey.words(Invented.openAI, model: "").text.contains("minute"))
    }

    /// Short, plain, and always with something to do, unless it goes on by itself.
    @Test func everyProblemHasWords() {
        let all: [OnlineProblem] = [
            .noKey, .keyNotRead, .wrongKey, .notAllowed, .noCredit, .ownLimit, .serviceLimit, .offline, .nobodyThere, .busy(wait: nil), .busy(wait: 200), .tooSlow, .refused,
            .modelGone, .tooLong, .cutOff, .unreadable, .noYes, .amountReached, .otherAddress, .notNoted, .noHelper, .failed, .notOpen, .noRoom, .keyOfAnotherBuild,
        ]
        // Nobody is told of a key where there is none.
        for service in Service.onThisMac { for problem in all where ![.noKey, .keyNotRead, .keyOfAnotherBuild].contains(problem) {
            let (text, steps) = problem.words(service, model: "Lamp 1")
            #expect(text.hasSuffix(".") && !text.contains("key") && !text.contains("Check the address") && !steps.contains(.pasteKey), "\(text)")
            #expect(!problem.isStanding || !steps.isEmpty, "\(problem)")
        } }
        for problem in all {
            let (text, steps) = problem.words(Invented.anthropic, model: "Lamp 1")
            #expect(text.contains("Anthropic") || text.contains("api.anthropic.com") || text.contains("Lamp 1") || text.contains("this Mac") || text.contains("This Mac"), "\(problem)")
            #expect(text.hasSuffix(".") && !text.contains("!"), "\(problem)")
            #expect(!problem.isStanding || !steps.isEmpty, "\(problem)")
        }
        #expect(OnlineProblem.busy(wait: 200).words(Invented.anthropic, model: "").text == "Anthropic is busy. Trying again in 4 minutes.")
        #expect(OnlineProblem.busy(wait: nil).words(Invented.anthropic, model: "", gaveUp: true).steps == [.goOn, .anotherModel])
    }
}
