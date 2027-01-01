import ProjectModel
import StoryMemory

/// One way a person or place is written, and what it becomes.
public struct NameForm: Hashable, Sendable {
    public enum Role: Hashable, Sendable {
        case full, first, last
        /// "Marta Vance", where the full name is "Marta Ann Vance"
        case short
        /// Any of them with words around it that aren't the name: "Mrs. Vance", "old Marta", "Marta the elder"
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

    /// Suggests what the other names become from the new full name. Words that stand around the name stay, so "old Marta"
    /// becomes "old Wilma". A nickname is kept until the author says otherwise.
    /// - Parameter record: who else is in the book, and which words are not the name there.
    public init(for entity: StoryEntity, in record: StoryRecord, to name: String) {
        item = entity.id
        func parts(_ text: String) -> NameParts { NameParts(text, record.nameWords) }
        func isShouted(_ text: String) -> Bool { text == text.uppercased() && text != text.lowercased() }
        // The author gives a new one for the longest name, with as little around it as there is. If nobody is ever anything
        // but "Old Tom", that is the name.
        let written = entity.names.map(\.text)
        let main = written.min { one, other in
            let (one, other) = (parts(one), parts(other))
            return (other.name.count, one.before.count + one.after.count) < (one.name.count, other.before.count + other.after.count)
        } ?? ""
        let old = parts(main), new = parts(name)
        // Only a person has a first name and a surname. Of a name nobody can place, just the whole one is suggested, and
        // the author fills in the rest.
        let isPerson = switch entity.kind { case .known(.person): true; case .known(.place), .unknown: false }
        var forms: [NameForm] = []
        func add(_ role: NameForm.Role, _ text: String, _ new: String?) {
            if !text.isEmpty, !forms.contains(where: { $0.old == text }) { forms.append(NameForm(role, text, to: new)) }
        }
        let whole = new.name.isEmpty ? name : new.text, first = new.name.first ?? name, last = new.family
        func isSame(_ one: String?, _ other: String?) -> Bool { one != nil && one?.lowercased() == other?.lowercased() }
        add(.full, main, name)
        for text in written where text != main {
            let own = parts(text), isBare = own.before.isEmpty && own.after.isEmpty
            /// With the same words around it, and in capitals if they are.
            func add(_ role: NameForm.Role, as new: String?) {
                let dressed = new.map { (own.before + [$0] + own.after).joined(separator: " ") }
                forms.append(NameForm(isBare ? role : .titled, text, to: isShouted(text) && !(isBare && isShouted(main)) ? dressed?.uppercased() : dressed))
            }
            if forms.contains(where: { $0.old == text }) { continue }
            if own.isSameName(as: old) {
                add(.full, as: isBare ? name : whole)
            } else if isPerson, own.name.count > 1, isSame(own.name.first, old.name.first), isSame(own.family, old.family) {
                add(.short, as: last.map { first + " " + $0 } ?? whole)
            } else if isPerson, own.name.count == 1, isSame(own.name.first, old.name.first) {
                add(.first, as: first)
            } else if isPerson, !own.name.isEmpty, isSame(own.text, old.family) {
                add(.last, as: last)
            } else {
                forms.append(NameForm(.other, text, to: nil))
            }
        }
        if isPerson {
            /// Whether the memory has somebody else whose name this is, with nothing said of them or something else.
            let isAnothers = record.entities.contains { $0.id != entity.id && $0.world == entity.world && $0.names.contains { parts($0.text).isSameName(as: old) } }
            // "Mrs. John Vance" is John's wife, and nobody calls her John.
            let isHusbands = old.titles.contains(where: LanguageRules.titlesWithHisName.contains)
                && (isAnothers || PersonName(main, nameWords: record.nameWords)?.husband != nil)
            if let first = old.name.first {
                if old.family != nil {
                    if !isHusbands {
                        add(.short, old.text, whole)
                        add(.first, first, new.name.first ?? name)
                    }
                } else if !isAnothers {
                    // Whoever is "old Tom" wherever the memory knows them is Tom all the same, unless that is another one.
                    add(.first, first, whole)
                }
            }
            if let family = old.family { add(.last, family, last) }
        }
        self.forms = forms
    }

    /// What they are called in full, and the new name for it.
    public var full: NameForm? { forms.first { $0.role == .full } }
}
