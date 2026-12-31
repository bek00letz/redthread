import ProjectModel
import StoryMemory

/// Somebody or somewhere that gets other names everywhere, for the time until the book is read again.
///
/// The next reading waits for the author's hands to rest, and longer in a long book or on an empty battery. Until then
/// nobody should be shown under a name that is no longer in the book.
public struct NewNames: Sendable {
    let item: ItemID
    /// What was called what, the main name first.
    let forms: [(old: String, new: String)]
    /// One paragraph of the change, as it read before and after. An undo or a redo brings back exactly one of the two.
    let block: BlockID, before: ExactString, after: ExactString

    /// - Returns: nil if nothing in the text changes. Then the reading stays right.
    public init?(_ item: ItemID, _ forms: [(old: String, new: String)], _ changes: [Project.NameChange]) {
        for change in changes {
            guard case .block(let block) = change.place else { continue }
            let words = Passage(block: block, range: 0..<change.was.length, quote: change.was)
            (self.item, self.forms, self.block, before, after) = (item, forms, block, change.was, words.following([change]).quote)
            return
        }
        return nil
    }

    /// Whether the paragraph has the new names. Nil when it reads otherwise by now: writing on in it changes no name.
    func isIn(_ project: Project) -> Bool? {
        let words = project.passage(in: block, 0..<Int.max)?.quote
        return words == after ? true : words == before ? false : nil
    }
}

/// Keeps a reading's names the ones the text has, also after an undo and a redo, and everybody findable by every identity they had.
struct NameKeeper {
    private struct Change {
        let names: NewNames
        var isInText = false, isRead = false
        /// Who they are in the last reading, and what the text calls them.
        var now: ItemID, name: String
        /// Another name brings another identity. A menu that is open, or a list, still has the one from before.
        var identities: Set<ItemID>
    }

    private var all: [Change] = []

    /// The change is about to be made.
    mutating func expect(_ names: NewNames) {
        all.append(Change(names: names, now: names.item, name: names.forms.first?.old ?? "", identities: [names.item]))
    }

    /// - Returns: whether the text has other names than before.
    mutating func follow(_ project: Project) -> Bool {
        var isNews = false
        for index in all.indices {
            guard let isIn = all[index].names.isIn(project), isIn != all[index].isInText else { continue }
            all[index].isInText = isIn
            isNews = true
        }
        return isNews
    }

    /// The book was read as it is now.
    /// - Returns: the reading, in which those who got another name are still found by the identities they had.
    mutating func read(_ new: BookReading) -> BookReading {
        var result = new
        for index in all.indices {
            all[index].isRead = all[index].isInText
            guard let now = new.found(all[index].now, called: all[index].name), let entity = new.record.entity(now) else { continue }
            (all[index].now, all[index].name) = (now, entity.label)
            all[index].identities.insert(now)
            // One that somebody has now is theirs.
            for old in all[index].identities where new.record.entity(old) == nil { result.successors[old] = now }
        }
        return result
    }

    /// The last reading with the names of the text.
    mutating func naming(_ reading: BookReading) -> BookReading {
        var result = reading
        for change in all.reversed() where change.isRead && !change.isInText { result.call(change.names.item, change.names.forms.map { ($0.new, $0.old) }) }
        for change in all where change.isInText && !change.isRead { result.call(change.names.item, change.names.forms) }
        for index in all.indices { all[index].name = result.record.entity(all[index].now)?.label ?? all[index].name }
        return result
    }
}

extension BookReading {
    fileprivate mutating func call(_ id: ItemID, _ forms: [(old: String, new: String)]) {
        guard let main = forms.first, let now = found(id, called: main.old), let index = record.entities.firstIndex(where: { $0.id == now }) else { return }
        let new = Dictionary(forms.map { ($0.old, $0.new) }) { first, _ in first }
        var entity = record.entities[index], seen: Set<String> = []
        for number in entity.names.indices { entity.names[number].text = new[entity.names[number].text] ?? entity.names[number].text }
        entity.names.removeAll { !seen.insert($0.text).inserted }
        // They are looked for by these words. Where they stand is known again after the next reading.
        for number in entity.mentions.indices {
            if let name = new[entity.mentions[number].passage.quote.string] { entity.mentions[number].passage.quote = ExactString(name) }
        }
        record.entities[index] = entity
        for number in families.indices {
            if families[number].one == now { families[number].answer.one = new[families[number].answer.one] ?? families[number].answer.one }
            if families[number].two == now { families[number].answer.two = new[families[number].answer.two] ?? families[number].answer.two }
        }
    }
}
