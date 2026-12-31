/// The lines of an answer. Every job that asks for lines reads them through this.
public enum AnswerLines {
    /// Far more than any job asks for. A model that repeats itself, or one that wants to be a nuisance, writes without end, and
    /// each line is looked for in the text.
    public static let most = 300
    /// In characters. A line is a name, a few words, or a sentence.
    public static let longest = 1_000

    /// Without empty ones. What is beyond the limits is as if it had never been said.
    public static func read(_ answer: String) -> [Substring] {
        answer.split(maxSplits: most, whereSeparator: \.isNewline).prefix(most).filter { $0.utf8.count <= longest * 4 && $0.count <= longest }
    }
}
