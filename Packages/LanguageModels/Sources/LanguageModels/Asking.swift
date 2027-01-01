import Foundation

/// What a job says about a question besides the question itself. A model never gets it. An online one notes it down, so that
/// the author can see later what was sent.
public enum Asking {
    /// The chapters the words are from, by their identities.
    @TaskLocal public static var chapters: [String] = []

    /// Whether anybody still wants the answer. Whoever sends a question away asks this right before, because the author may have
    /// paused, closed the book or chosen another model while it stood in line.
    @TaskLocal public static var mayGo: @Sendable () -> Bool = { true }

    /// How many words a text has, also where nobody puts spaces between them. Whoever counts what was sent counts the same way.
    public static func words(in text: String) -> Int {
        var count = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in count += 1 }
        return count
    }
}
