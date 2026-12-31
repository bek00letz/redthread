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
}

/// Which model it is.
public struct ModelCard: Hashable, Sendable {
    public var name: String
    /// Changes when the model may be another one under the same name.
    public var version: String

    public init(name: String, version: String) {
        self.name = name
        self.version = version
    }

    /// Kept beside every answer. Another model, or another way of asking, makes another one, and old answers are not
    /// taken for new ones. Files on people's Macs hold these, so its shape must stay.
    /// - Parameter way: what changes with the instructions of a job, or with how its answers are read.
    public func fingerprint(asking way: String) -> String { "\(name)/\(way)/\(version)" }
}
