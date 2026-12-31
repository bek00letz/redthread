/// Everything the reading knows about one language. Another language is another value of this type, not more code, as long
/// as it puts who before the verb and describing words before the thing, as English does.
public struct FactLanguage: Sendable {
    /// The first part of the language tag, such as "en".
    public var code: String
    /// Words by class, each with a value. All in lower case. `English.swift` says what every class is for.
    public var words: [String: [String: String]]
    /// What one person or place can only have one of, so two different values are worth a question.
    public var contrasts: [Contrast]

    public init(code: String, words: [String: [String: String]], contrasts: [Contrast]) {
        self.code = code
        self.words = words
        self.contrasts = contrasts
    }

    /// "Green eyes" and "brown eyes": the same thing with two values that have nothing in common.
    public struct Contrast: Sendable {
        /// The things it is about, by the value of their class: "eye".
        public var things: Set<String>
        /// The words that must also be there: a scar has a side only together with a cheek or an arm.
        public var beside: Set<String>
        /// Each value and the families it belongs to. Two values clash only when they share none, so "hazel" fits both
        /// "green" and "brown".
        public var values: [String: Set<String>]
        /// Words that may say the thing was changed, such as "turned". They count in a sentence that also names the thing.
        public var changedBy: Set<String>
        /// Words that can hardly be about anything else, such as "wig". They count in every paragraph with this person.
        public var alwaysChangedBy: Set<String>
        /// Families that come with time, such as grey hair. They never clash.
        public var comesWithTime: Set<String>

        public init(
            things: Set<String>, beside: Set<String> = [], values: [String: Set<String>], changedBy: Set<String> = [],
            alwaysChangedBy: Set<String> = [], comesWithTime: Set<String> = []
        ) {
            self.things = things
            self.beside = beside
            self.values = values
            self.changedBy = changedBy
            self.alwaysChangedBy = alwaysChangedBy
            self.comesWithTime = comesWithTime
        }
    }

    func value(_ name: String, _ word: String) -> String? { words[name]?[word] }
    func has(_ name: String, _ word: String) -> Bool { words[name]?[word] != nil }
}
