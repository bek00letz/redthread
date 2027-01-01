import Foundation
import LanguageModels

/// What came of asking about some words.
public enum WordingAnswer: Hashable, Sendable {
    /// A good answer, and not a rare one.
    case nothingWrong
    /// What gets in the way, and other ways to put the words. There are none if none could be shown.
    case help(String, versions: [WordingVersion])

    /// It said something, and not one of its versions kept to the words.
    public var hasNoVersions: Bool { if case .help(_, let versions) = self { versions.isEmpty } else { false } }
}

/// Asks a language model about words the author selected: what gets in the way, and at most three other ways to put them.
public struct WordingAsker: Sendable {
    private let model: any LanguageModel
    public static let mostVersions = 3
    /// One or two sentences.
    static let longestRemark = 300

    public init(_ model: any LanguageModel) { self.model = model }

    private static let instructions = """
        You help a writer with a few words of their own book. You get the words they selected, a little of the text around them, and the names in it. \
        Say what gets in the way when somebody reads the words, and then put them in another way. You never go on with the text, and you never add to it.
        Answer in lines of this form and nothing else:
        wrong | what gets in the way, in one or two short, plain sentences in English
        version | the same words put another way
        Write one line with "wrong", and one to three with "version". Each version is different, and stands on one line.
        If nothing gets in the way, write only this line:
        fine
        Plain words, short sentences and odd ones can be just what the writer wants. So "fine" is often the right answer.

        Each version takes the place of the selected words and of nothing else. So leave the text around them out of it. For each version:
        Say the same as the writer does. Add no person, place, number, event or detail, and leave none out.
        Keep the writer's language and voice. Don't make it grander, and don't explain.
        Don't make it longer.
        What stands between quotation marks is said by somebody. Keep it between them, and keep the way this person talks, mistakes and all.
        The sign ⏎ ends a line, and ¶ ends a paragraph. Numbers in brackets, such as [1], stand for something you can't see. Keep all of these signs, in the same order.

        For example, for:
        Words:
        Ysmay went down to the quay, and then she went to where the boats were going out.
        After them:
        Nobody waved.
        you write:
        wrong | "Went" and "going" stand close together, and both halves only say that she walks.
        version | Ysmay went down to the quay, where the boats were putting out.
        version | Ysmay walked down to the quay, to where the boats were leaving.
        """

    /// What is asked, exactly as it goes.
    public static func question(about words: SelectedWords) -> ModelQuestion {
        var text = "Words:\n\(words.text)"
        if words.parts.first?.isInSpeech == true { text += "\n\nSomebody in the book says these words." }
        if !words.before.isEmpty { text += "\n\nBefore them:\n\(words.before)" }
        if !words.after.isEmpty { text += "\n\nAfter them:\n\(words.after)" }
        if !words.names.isEmpty { text += "\n\nNames:\n\(words.names.joined(separator: ", "))" }
        // A remark, and three versions that may each be a little longer. Other languages take more tokens for a letter.
        let most = 200 + mostVersions * (WordingRules.most(words.text.utf8.count) / 2 + 20)
        return ModelQuestion(instructions, about: text, mostTokens: most)
    }

    /// Throws a `ModelProblem`, or `CancellationError` when nobody waits for it any more.
    public func ask(about words: SelectedWords) async throws -> WordingAnswer {
        if let problem = model.problem(in: words.language) { throw problem }
        return try Self.read(try await Asking.$chapters.withValue([words.section.description]) { try await model.answer(Self.question(about: words)) }, words)
    }

    /// Strict on purpose: a line of another shape is ignored, and a version that doesn't keep to the words is as if it had never come.
    static func read(_ answer: String, _ words: SelectedWords) throws -> WordingAnswer {
        var remark: String?, versions: [WordingVersion] = [], isFine = false
        for line in AnswerLines.read(answer) {
            let line = line.drop { !$0.isLetter }, parts = line.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            switch parts[0].trimmingCharacters(in: .whitespaces.union(.punctuationCharacters).union(.symbols)).lowercased() {
            case "fine" where parts.count == 1: isFine = true
            case "wrong" where parts.count == 2: remark = remark ?? Self.remark(String(parts[1]))
            case "version" where parts.count == 2:
                guard versions.count < mostVersions, let text = try? WordingRules.check(String(parts[1]), for: words), let version = WordingVersion(text, of: words),
                      !versions.contains(version) else { continue }
                versions.append(version)
            default: continue
            }
        }
        if let remark { return .help(remark, versions: versions) }
        // Versions without a reason are wording nobody can judge.
        guard isFine else { throw ModelProblem(notUnderstanding: answer) }
        return .nothingWrong
    }

    /// Two sentences at most, and no more than somebody reads at a glance.
    private static func remark(_ text: String) -> String? {
        var sentences: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in if let sentence { sentences.append(sentence) } }
        let short = sentences.prefix(2).joined().trimmingCharacters(in: .whitespaces)
        return short.contains(where: \.isLetter) && short.count <= longestRemark ? short : nil
    }
}
