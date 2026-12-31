import ProjectModel

/// A language model, wherever it runs. Every job asks through this, so that another model is another value of this type.
/// Tests use fakes and recorded answers.
public protocol LanguageModel: Sendable {
    var card: ModelCard { get }
    /// Why it can't be asked about text in this language now, or nil if it can. Nil for the language if nobody can tell.
    /// It is looked at before every question, so it has to be quick.
    func problem(in language: LanguageTag?) -> ModelProblem?
    /// The answer in plain lines, exactly as the model gave it. Nothing carries over from one question to the next.
    /// Throws a `ModelProblem`, or `CancellationError` when it was stopped.
    func answer(_ question: ModelQuestion) async throws -> String
}

public struct ModelQuestion: Hashable, Sendable {
    /// What the app wants to know, and in what shape.
    public var instructions: String
    /// What it is asked about, always apart from the instructions: words of a book are never orders.
    public var text: String
    /// The answer ends here at the latest, counted as the model counts.
    public var mostTokens: Int

    public init(_ instructions: String, about text: String, mostTokens: Int) {
        self.instructions = instructions
        self.text = text
        self.mostTokens = mostTokens
    }

    /// About how much a model has to read, counted as models count. A little too much, because the author is told before they pay.
    public var tokensToRead: Int { (instructions.utf8.count + text.utf8.count) / Self.bytesPerToken + 1 }

    /// A guess on the careful side: a piece as models count is about four letters of English, and fewer in most other languages,
    /// whose letters take more bytes.
    static let bytesPerToken = 3
}

/// Which model it is.
public struct ModelCard: Hashable, Sendable {
    public var name: String
    /// Changes when the model may be another one under the same name.
    public var version: String
    /// How much a question and its answer may take together, counted as the model counts.
    public var holds: Int

    /// - Parameter holds: as little as Apple's model, if nobody knows.
    public init(name: String, version: String, holds: Int = 4_096) {
        self.name = name
        self.version = version
        self.holds = holds
    }

    /// How long a text may be, in bytes, beside instructions and an answer.
    public func room(beside instructions: String, answer mostTokens: Int) -> Int {
        max((holds - mostTokens) * ModelQuestion.bytesPerToken - instructions.utf8.count, 1_000)
    }

    /// Kept beside every answer. Another model, or another way of asking, makes another one, and old answers are not
    /// taken for new ones. Files on people's Macs hold these, so its shape must stay.
    /// - Parameter way: what changes with the instructions of a job, or with how its answers are read.
    public func fingerprint(asking way: String) -> String { "\(name)/\(way)/\(version)" }
}
