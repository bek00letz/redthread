import ProjectModel
import StoryMemory
import Testing

@Suite("Names another text doesn't have")
struct StrangeNamesTests {
    @Test("Somebody of the book, somebody new, and nobody", arguments: [
        ("Ysmay went home.", []),
        ("She met Brannoch.", ["Brannoch"]),
        ("Brannoch went home.", ["Brannoch"]),
        ("She met Oswin.", ["Oswin"]),
        ("The boats went home.", []),
        ("Old boats went home, and I saw them.", []),
        ("They went to the Lantern.", ["Lantern"]),
    ] as [(String, [String])])
    func found(_ text: String, _ expected: [String]) {
        #expect(StrangeNames.find(in: text, given: "Ysmay went.", names: ["Ysmay", "Old Brannoch", "The Lantern"], language: "en") == expected)
    }

    @Test("Where every noun has a capital, only what the book knows or the Mac takes for a name")
    func german() {
        #expect(StrangeNames.find(in: "Sie sah die Boote am Ufer.", given: "Sie ging.", names: ["Brannoch"], language: "de").isEmpty)
        #expect(StrangeNames.find(in: "Sie sah Brannoch am Ufer.", given: "Sie ging.", names: ["Brannoch"], language: "de") == ["Brannoch"])
    }
}
