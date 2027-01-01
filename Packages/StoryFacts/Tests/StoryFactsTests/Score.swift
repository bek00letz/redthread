import Foundation
import PracticeFacts
import ProjectModel
import StoryFacts
import StoryMemory
import StoryTime

/// Compares a reading with the marks of an invented text.
struct Score {
    struct Tally {
        var right = 0, asked = 0, wrong: [String] = [], missing: [String] = []
        var line: String { "| \(right) | \(wrong.count) | \(asked) | \(missing.count) |" }
    }

    var facts = Tally(), owners = Tally(), pairs = Tally()
    /// Questions about words where nothing is marked.
    var needless: [String] = []
    /// `fine` ones that were asked about, and senses said to have nothing where there is something.
    var falseAlarms: [String] = []
    var nothing = Tally()

    /// - Parameter isReadWhole: somebody read the whole text, and may know whose something is that the rules have to ask.
    init(_ text: PracticeText, _ record: StoryRecord, _ reading: FactReading, isReadWhole: Bool = false) {
        func name(_ who: Who?) -> String {
            guard case .item(let id)? = who, let entity = record.entity(id) else { return who == nil ? "" : "narrator" }
            return text.names.first { one in entity.names.contains { one.names.contains($0.text) } }?.who ?? entity.label
        }
        func how(_ fact: Fact) -> String {
            switch fact.saying {
            case .told: "told"
            case .said(let who): who == nil ? "said" : "said by \(name(who))"
            }
        }
        func shown(_ fact: Fact) -> String { "\(name(fact.owner)) | \(fact.kind) | \(fact.words.quote) | \(how(fact))" }
        let marks = text.marks.map { (mark: $0, passage: text.passage($0.words)!) }
        func covers(_ fact: Fact, _ passage: Passage) -> Bool {
            ([fact.words] + fact.alsoAt).contains { $0.block == passage.block && $0.range.overlaps(passage.range) }
        }
        func fits(_ fact: Fact, _ mark: PracticeText.Mark) -> Bool {
            fact.kind.name.string == mark.kind && name(fact.owner) == mark.who && (how(fact) == mark.how || isReadWhole && mark.how == "open")
        }
        for (mark, passage) in marks where !mark.isOptional {
            let words = "\(mark.who) | \(mark.kind) | \(mark.words) | \(mark.how)"
            let asked = reading.questions.contains { fact in
                covers(fact, passage) && fact.kind.name.string == mark.kind && fact.candidates.contains { name($0) == mark.who }
            }
            if reading.facts.contains(where: { covers($0, passage) && fits($0, mark) }) {
                facts.right += 1
            } else if asked {
                facts.asked += 1
            } else {
                facts.missing.append(words)
            }
        }
        for fact in reading.facts {
            let here = marks.filter { covers(fact, $0.passage) }
            if !here.contains(where: { fits(fact, $0.mark) }) { facts.wrong.append(shown(fact)) }
            guard !here.isEmpty else { continue }
            if here.contains(where: { $0.mark.who == name(fact.owner) }) { owners.right += 1 } else { owners.wrong.append(shown(fact)) }
        }
        for fact in reading.questions {
            let here = marks.filter { covers(fact, $0.passage) }
            let candidates = fact.candidates.map(name)
            if here.contains(where: { candidates.contains($0.mark.who) }) { owners.asked += 1 } else {
                needless.append("\(candidates.joined(separator: " or ")) | \(fact.kind) | \(fact.words.quote)")
            }
        }

        func covers(_ pair: Pair, _ words: [String]) -> Bool {
            words.allSatisfy { words in text.passage(words).map { covers(pair.first, $0) || covers(pair.second, $0) } ?? false }
        }
        for words in text.pairs {
            if reading.pairs.contains(where: { covers($0, words) }) { pairs.right += 1 } else { pairs.missing.append(words.joined(separator: " and ")) }
        }
        for pair in reading.pairs where !text.pairs.contains(where: { covers(pair, $0) }) {
            falseAlarms.append("“\(pair.first.words.quote)” and “\(pair.second.words.quote)”")
        }
        for (who, senses) in text.nothing.sorted(by: { $0.key < $1.key }) {
            guard let one = text.names.first(where: { $0.who == who }), let entity = record.entities.first(where: { $0.names.contains { one.names.contains($0.text) } })
            else { nothing.missing.append(who); continue }
            let said = reading.notFound(about: entity.id).map(\.name.string)
            for sense in senses { if said.contains(sense) { nothing.right += 1 } else { nothing.missing.append("\(who) \(sense)") } }
            nothing.wrong += said.filter { !senses.contains($0) }.map { "\(who) \($0)" }
        }
    }

    func report(_ title: String) -> [String] {
        var lines = [
            "### \(title)", "", "| What | Shown, right | Shown, wrong | Question | Missing |", "|---|--:|--:|--:|--:|",
            "| Facts \(facts.line)", "| Whose it is \(owners.line)", "| Two that don't fit \(pairs.line)", "| Nothing found \(nothing.line)", "",
            "False alarms: \(falseAlarms.count). Needless questions: \(needless.count).", "",
        ]
        lines += falseAlarms.map { "- False alarm: \($0)" }
        for (title, tally) in [("Facts", facts), ("Owners", owners), ("Pairs", pairs), ("Nothing found", nothing)] {
            lines += tally.wrong.map { "- \(title), wrong: \($0)" } + tally.missing.map { "- \(title), missing: \($0)" }
        }
        return lines + needless.map { "- Needless question: \($0)" } + [""]
    }
}
