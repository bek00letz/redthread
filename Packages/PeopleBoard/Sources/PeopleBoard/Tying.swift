import AppKit
import BoardSurface
import PinboardPage
import ProjectEditor
import ProjectModel
import StoryFacts
import StoryReading

/// What the author says two people are to each other, where it is seen. It is the same answer as on their cards and kept in the
/// same place in the book, so it makes no difference where it was given.
extension PeopleBoardController {
    /// Who was there to begin with, and has a name to be known by from now on.
    private func person(_ id: BoardID) -> PeopleCast.Person? { people[current(id)].flatMap { $0.id.relative == nil && !$0.isOpen ? $0 : nil } }

    public func board(_ board: BoardView, mayTie from: BoardID, to: BoardID?) -> Bool {
        guard desk.session.isEditable, person(from) != nil else { return false }
        return to.map { $0 != from && person($0) != nil } ?? true
    }

    public func board(_ board: BoardView, didTie from: BoardID, to: BoardID) {
        guard let menu = tieMenu(from, to), let rect = board.place(of: current(to)) else { return }
        showMenu(menu, CGPoint(x: rect.minX, y: rect.maxY + 4))
    }

    /// The short list of what the first can be to the second. What they are already is ticked.
    func tieMenu(_ from: BoardID, _ to: BoardID) -> NSMenu? {
        guard let one = person(from)?.id.person, let two = person(to)?.id.person, let reading = desk.reader.reading, let world = reading.entity(one)?.world else { return nil }
        func name(_ id: ItemID) -> String { reading.entity(id).map { reading.called($0, desk.chapter) } ?? "" }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.items = [.sectionHeader(title: "\(name(one)) and \(name(two))")]
        for (title, relation) in [("Parent of \(name(two))", Relation.parent), ("Brother or sister", .siblings), ("Married", .married), ("Friends", .friends)] {
            let tie = Tie(one, two, relation, in: world, basis: .author), isSo = reading.ties.contains { $0.isSame(as: tie) }
            let item = NSMenuItem.doing(title) { [weak self] in if !isSo { self?.add(tie) } }
            item.state = isSo ? .on : .off
            menu.items.append(item)
        }
        menu.items += [.separator(), .doing("Own word…") { [weak self] in self?.askForWord(one, two, in: world, name(one), name(two), beside: to) }]
        return menu
    }

    private func askForWord(_ one: ItemID, _ two: ItemID, in world: WorldID, _ first: String, _ second: String, beside id: BoardID) {
        guard let rect = board.place(of: current(id))?.intersection(board.bounds), !rect.isNull else { return }
        panel.open(wordField(one, two, in: world, first, second), .beside(rect, of: board, .maxY))
    }

    func wordField(_ one: ItemID, _ two: ItemID, in world: WorldID, _ first: String, _ second: String) -> WordsField {
        WordsField("What \(first) is to \(second)", "", hint: "Such as “godmother”", refuses: { words in
            words.isEmpty || TieWord(words) != nil ? nil : "Up to four words, without numbers."
        }) { [weak self] words in
            self?.panel.close()
            guard let words, let word = TieWord(words) else { return }
            // A son is the second one of a parent and a child.
            self?.add(Tie(word.isOfSecond ? two : one, word.isOfSecond ? one : two, word.relation, in: world, word: word.word, basis: .author))
        }
    }

    private func add(_ tie: Tie) {
        say(tie, isTrue: true)
    }

    /// Nil if one of them isn't in the book any more. Whoever got another name while the menu or the paper was open is meant all
    /// the same, by the name they have now.
    func answer(_ tie: Tie, isTrue: Bool) -> FamilyAnswer? {
        guard let one = desk.reader.reading?.entity(tie.one), let two = desk.reader.reading?.entity(tie.two), one.id != two.id else { return nil }
        var tie = tie
        (tie.one, tie.two) = (one.id, two.id)
        return FamilyAnswer(tie, called: [one.label, two.label], isTrue: isTrue)
    }

    func say(_ tie: Tie, isTrue: Bool) {
        guard let answer = answer(tie, isTrue: isTrue) else { return NSSound.beep() }
        if isTrue { said = answer.tie }
        desk.session.attention.turned()
        attempt { try desk.reader.keep(answer) }
        refresh()
    }
}
