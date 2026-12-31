import Foundation

extension SectionRole {
    /// Counted when there can be many of them: chapter 3, act 2.
    public var isCounted: Bool { [.part, .chapter, .story, .essay, .poem, .script, .act, .spread].contains(self) }
}

extension Project {
    /// The number of every counted section that has its place. Chapters are counted through the whole body, across parts,
    /// the way books number them.
    public var sectionNumbers: [SectionID: Int] {
        var numbers: [SectionID: Int] = [:]
        for zone in OutlineZone.allCases where zone != .unplaced {
            var counts: [SectionRole: Int] = [:]
            for id in outline.sections(in: zone) {
                guard let role = sections[id]?.header.role, role.isCounted else { continue }
                counts[role, default: 0] += 1
                numbers[id] = counts[role]
            }
        }
        return numbers
    }
}

extension SectionRole {
    /// What a book itself says above the title of a part of it: "Chapter 3", "Prologue". The writing page and printed
    /// pages both show this. Nil where a book says nothing, or where the title says it already.
    ///
    /// The app only knows English words. A book in another language has the number alone, and no English word in it.
    /// - Parameter number: from `Project.sectionNumbers`.
    public func lineAboveTitle(_ title: String, number: Int?, language: LanguageTag) -> String? {
        if !title.isEmpty, HeadingWords.isSaid(in: title, as: self, language: language) { return nil }
        let isEnglish = language.isEnglish
        if [.part, .chapter, .act].contains(self), let number {
            return isEnglish ? "\(name.string.capitalized) \(number)" : "\(number)"
        }
        guard isEnglish, [.prologue, .epilogue, .foreword, .acknowledgements, .notes].contains(self) else { return nil }
        return name.string.capitalized
    }
}

extension LanguageTag {
    /// The app has words of its own for a page only in English, such as "Chapter".
    public var isEnglish: Bool { Locale.Language(identifier: name.string).languageCode?.identifier == "en" }
}
