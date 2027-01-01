import LanguageModels
import ProjectModel
import Testing
@testable import Wording

@Suite("What may be shown of an answer")
struct WordingAskerTests {
    private static let quay = "Ysmay went down to the quay, and then she went to where the boats were."

    private func versions(_ lines: String..., of text: String = quay, in book: Book? = nil) async throws -> [String] {
        let book = try book ?? Book(text), model = Invented((["wrong | It says one thing twice."] + lines.map { "version | \($0)" }).joined(separator: "\n"))
        guard case .help(_, let versions) = try await WordingAsker(model).ask(about: try book.select(text)) else { return [] }
        return versions.map(\.text)
    }

    @Test("A remark and up to three versions, from one question")
    func help() async throws {
        let model = Invented("""
            Sure, here you go:
            wrong | “Went” is there twice. Both halves say she walks. And there is more to say about it.
            version | Ysmay went down to the quay, to where the boats were.
            version | Ysmay went down to the quay where the boats were.
            - version | Ysmay walked down to the quay, and then to where the boats were.
            version | Ysmay went to the quay, to the boats.
            """)
        let answer = try await WordingAsker(model).ask(about: try Book(Self.quay).select(Self.quay))
        guard case .help(let remark, let versions) = answer else { Issue.record("no help"); return }
        #expect(remark == "“Went” is there twice. Both halves say she walks.")
        #expect(versions.count == 3 && versions[0].text == "Ysmay went down to the quay, to where the boats were." && model.asked.count == 1)
    }

    @Test("Nothing wrong is an answer, and one nobody can read is none")
    func fine() async throws {
        let words = try Book(Self.quay).select(Self.quay)
        for answer in ["fine", "Fine.", "**fine**\n"] { #expect(try await WordingAsker(Invented(answer)).ask(about: words) == .nothingWrong) }
        for answer in ["", "I think this is lovely.", "version | Ysmay went down to the quay where the boats were."] {
            await #expect(throws: ModelProblem.self) { try await WordingAsker(Invented(answer)).ask(about: words) }
        }
        let silent = Invented("fine", trouble: .failed)
        await #expect(throws: ModelProblem.self) { try await WordingAsker(silent).ask(about: words) }
        #expect(silent.asked.isEmpty)
    }

    @Test("If every version breaks a rule, there is a remark and none of them")
    func tooWeak() async throws {
        let answer = try await WordingAsker(Invented("wrong | It is long.\nversion | Brannoch and Ysmay went to the quay.")).ask(about: try Book(Self.quay).select(Self.quay))
        #expect(answer.hasNoVersions)
    }

    @Test("Longer than a little is not shown")
    func length() async throws {
        #expect(try await versions("Ysmay went down to the quay, and then, since the light was going and the wind was up, she went to where the boats were.").isEmpty)
        #expect(WordingRules.most(4) == 24 && WordingRules.most(500) == 600)
    }

    @Test("Nobody new comes in, whether the book knows them or not, and no number", arguments: [
        "Ysmay went down to the quay with Brannoch, to where the boats were.",
        "Ysmay went down to the quay, to where Oswin and the boats were.",
        "Ysmay went down to Tollen Quay, to where the boats were.",
        "Ysmay went down to the quay, to where the three boats were.",
        "Ysmay went down to the quay, to where the 3 boats were.",
    ])
    func nobodyNew(_ version: String) async throws { #expect(try await versions(version).isEmpty) }

    @Test("In German every noun has a capital, and that makes it no name")
    func german() async throws {
        let text = "Sie ging hinunter zum Kai und ging dann dorthin, wo die Boote lagen."
        let book = try Book(text, language: "de")
        #expect(try await versions("Sie ging hinunter zum Kai, dorthin, wo die Schiffe lagen.", of: text, in: book).count == 1)
        #expect(try await versions("Sie ging mit Brannoch zum Kai, wo die Boote lagen.", of: text, in: book).isEmpty)
    }

    @Test("The same language, and the same letters")
    func language() async throws {
        #expect(try await versions("Ysmay descendit vers le quai, là où se trouvaient les bateaux.").isEmpty)
        #expect(try await versions("Ysmay пошла вниз к причалу, где были лодки.").isEmpty)
    }

    @Test("What hardly has a word of the author's is a text of its own")
    func ofItsOwn() async throws {
        #expect(try await versions("Slowly, gulls wheeling overhead, Ysmay sought out those moored hulls.").isEmpty)
        // For one word there is only another word.
        #expect(try await versions("quickly", of: "slowly", in: try Book("She went slowly home.")) == ["quickly"])
    }

    @Test("Whoever speaks goes on speaking, in their own way")
    func speech() async throws {
        let text = "“I ain't going down there, and you can't make me go down there,” said Ysmay."
        #expect(try await versions("“I ain't going down there, and you can't make me,” said Ysmay.", of: text) == ["“I ain't going down there, and you can't make me,” said Ysmay."])
        #expect(try await versions("“I am not going down there, and you cannot make me,” said Ysmay.", of: text).isEmpty)
        #expect(try await versions("Ysmay said she ain't going down there, and they can't make her.", of: text).isEmpty)
        let stiff = "“I shall not go down to the water, and I shall not go home,” said Ysmay."
        #expect(try await versions("“I won't go down to the water, and I won't go home,” said Ysmay.", of: stiff).isEmpty)
        // A piece of what somebody says, and a line in a script, are spoken too.
        let inside = try Book("“You ain't seen nothing like it, and you ain't going to,” he said.")
        #expect(try inside.select("you ain't going to").parts[0].isInSpeech)
        #expect(try await versions("you are not going to", of: "you ain't going to", in: inside).isEmpty)
        #expect(try Book("I am going now.", kind: .dialogue).select("I am going").parts[0].isInSpeech)
    }

    @Test("The marks are the author's, and so are the capital and the full stop")
    func fitted() async throws {
        #expect(try await versions("\"Come down to the boats,\" said Ysmay.", of: "“Come on down to the boats,” said Ysmay.") == ["“Come down to the boats,” said Ysmay."])
        #expect(try await versions("“Walked to the quay.”", of: "went down to the quay", in: try Book("Ysmay went down to the quay and waited.")) == ["walked to the quay"])
        #expect(try await versions("she didn’t wait", of: "she didn't stay", in: try Book("It's late, so she didn't stay long.")) == ["she didn't wait"])
        // A name has its capital anywhere.
        #expect(try await versions("Ysmay and the boats", of: "the boats and Ysmay", in: try Book("They saw the boats and Ysmay.")) == ["Ysmay and the boats"])
    }

    @Test("Lines and holes stay, in their order")
    func signs() async throws {
        let text = "She wore [which coat?] and then a hat.\u{2028}It was very late."
        #expect(try await versions("She wore [1] and a hat. ⏎ It was late.", of: text) == ["She wore [which coat?] and a hat.\u{2028}It was late."])
        #expect(try await versions("She wore [1] and a hat. It was late.", "She wore a hat. ⏎ It was late.", "She wore a red coat and a hat. ⏎ It was late.", of: text).isEmpty)
    }

    @Test("What was written, and the same twice, are no versions")
    func same() async throws {
        #expect(try await versions(Self.quay, "Ysmay went to the quay where the boats were.", "Ysmay went to the quay where the boats were.").count == 1)
    }
}
