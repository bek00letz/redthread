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
    }

    /// Short, plain, and always with something to do, unless it goes on by itself.
    @Test func everyProblemHasWords() {
        let all: [OnlineProblem] = [
            .noKey, .keyNotRead, .wrongKey, .notAllowed, .noCredit, .ownLimit, .serviceLimit, .offline, .nobodyThere, .busy(wait: nil), .busy(wait: 200), .tooSlow, .refused,
            .modelGone, .tooLong, .cutOff, .unreadable, .noYes, .otherAddress, .notNoted, .noHelper, .failed,
        ]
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
