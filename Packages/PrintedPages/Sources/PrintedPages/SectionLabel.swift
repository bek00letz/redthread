import Foundation
import ProjectModel

/// What stands above the title of a chapter.
enum SectionLabel {
    /// Nothing where the title says it already. The words are English, so in other languages only the number is there.
    static func words(for role: SectionRole, _ number: Int?, title: String, language: LanguageTag) -> String? {
        if !title.isEmpty, HeadingWords.isSaid(in: title, as: role, language: language) { return nil }
        let isEnglish = Locale.Language(identifier: language.name.string).languageCode?.identifier == "en"
        if [.part, .chapter, .act].contains(role), let number {
            return isEnglish ? "\(role.name.string.capitalized) \(number)" : "\(number)"
        }
        // Without these a reader would not know what they are reading.
        guard title.isEmpty, isEnglish, [.prologue, .epilogue, .foreword, .acknowledgements, .notes].contains(role) else { return nil }
        return role.name.string.capitalized
    }
}
