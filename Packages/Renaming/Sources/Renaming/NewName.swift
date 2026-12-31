import ProjectModel
import StoryMemory

/// One way a person or place is written, and what it becomes.
public struct NameForm: Hashable, Sendable {
    public enum Role: Hashable, Sendable {
        case full, first, last
        /// "Mrs. Vance", "Captain Marta"
        case titled
        /// A nickname, or anything else. Nobody but the author knows what becomes of it.
        case other
    }

    public var role: Role
    public var old: String
    /// Nil keeps it as it is.
    public var new: String?

    public init(_ role: Role, _ old: String, to new: String?) {
        self.role = role
        self.old = old
        self.new = new.flatMap { $0 == old || $0.allSatisfy(\.isWhitespace) ? nil : $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    }
}

/// A person or place and its new names. Start from the suggestion and let the author change every line.
public struct NewName: Hashable, Sendable {
    public var item: ItemID
    public var forms: [NameForm]

    public init(_ item: ItemID, _ forms: [NameForm]) {
        self.item = item
        self.forms = forms
    }

    /// Suggests what the other names become from the new full name. A nickname is kept until the author says otherwise.
    /// - Parameter record: who else is in the book, and what counts as a title there.
    public init(for entity: StoryEntity, in record: StoryRecord, to name: String) {
        item = entity.id
        func parts(_ text: String) -> Parts { Parts(text, record.titleWords) }
        let old = parts(entity.names.map(\.text).max { parts($0).core.count < parts($1).core.count } ?? ""), new = parts(name)
        // Only a person has a first name and a surname. Of a name nobody can place, just the whole one is suggested, and
        // the author fills in the rest.
        let isPerson = switch entity.kind { case .known(.person): true; case .known(.place), .unknown: false }
        var forms: [NameForm] = []
        func add(_ role: NameForm.Role, _ text: String, _ new: String?) {
            if !text.isEmpty, !forms.contains(where: { $0.old == text }) { forms.append(NameForm(role, text, to: new)) }
        }
        let full = new.core.joined(separator: " "), last = new.last
        for written in [old.text] + entity.names.map(\.text) {
            let own = parts(written), title = own.titles.map { $0 + " " }.joined()
            if own.core == old.core, !own.core.isEmpty {
                add(own.titles.isEmpty ? .full : .titled, written, own.titles == old.titles ? name : title + full)
            } else if isPerson, own.core.count == 1, own.core[0] == old.core.first {
                add(own.titles.isEmpty ? .first : .titled, written, title + (new.core.first ?? name))
            } else if isPerson, old.last != nil, own.core.joined(separator: " ") == old.last {
                add(own.titles.isEmpty ? .last : .titled, written, last.map { title + $0 })
            } else {
                add(.other, written, nil)
            }
        }
        if isPerson, let oldLast = old.last {
            // "Mrs. John Vance" is John's wife, and nobody calls her John.
            let isHusbands = old.titles.contains { LanguageRules.titlesWithHisName.contains(Parts.plain($0)) } && (
                PersonName(old.text, titleWords: record.titleWords)?.husband != nil
                    || record.entities.contains { $0.id != entity.id && $0.world == entity.world && $0.names.contains { parts($0.text).core == old.core } }
            )
            if !isHusbands { add(.first, old.core[0], new.core.first) }
            add(.last, oldLast, last)
        }
        self.forms = forms
    }

    /// A name without its title and "Jr."
    private struct Parts {
        var text: String
        var titles: [String]
        var core: [String]

        static func plain(_ word: String) -> String { word.lowercased().filter(\.isLetter) }

        init(_ text: String, _ titleWords: Set<String>) {
            self.text = text
            let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
            titles = Array(words.prefix { titleWords.contains(Self.plain($0)) })
            core = Array(words.dropFirst(titles.count))
            if core.count > 1, LanguageRules.suffixes.contains(Self.plain(core.last!)) { core.removeLast() }
        }

        /// The surname with what belongs to it: "van Dell".
        var last: String? {
            guard core.count > 1 else { return nil }
            let from = core.indices.dropFirst().first { core[$0].first!.isLowercase } ?? core.count - 1
            return core[from...].joined(separator: " ")
        }
    }
}
