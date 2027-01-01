import AppleReading
import Foundation
import ProjectModel
import StoryFacts
import StoryReading

/// Reads a novel and writes down, as JSON, whom it found, what it would ask about who is who, and who is what to whom. The two
/// programs in Tools/WhoIsWho compare that with the right answers.
@MainActor enum People {
    private struct Trouble: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    /// Every model that can be measured, by the name it is asked for with. Another one is another row.
    private static let models: [String: @Sendable () -> ReadingModel] = ["apple": { ReadingModel(.apple, for: Set(ReadingJob.allCases)) }]

    private struct Found: Encodable {
        var cards: [Card] = []
        /// Is the first one of the others? By the places in `cards`.
        var questions: [[Int]] = []
        var family: [Tie] = []
    }

    private struct Card: Encodable {
        let label: String, kind: String, names: [String], mentions: Int
    }

    private struct Tie: Encodable {
        let relation: String, one: Int, two: Int, words: [String]
        /// On the cards, and not only asked about.
        let isShown: Bool

        init(_ tie: StoryFacts.Tie, _ one: Int, _ two: Int) {
            (relation, self.one, self.two, isShown) = (tie.relation.name.string, one, two, tie.isShown)
            words = (tie.basis == .name ? ["by name"] : []) + tie.quotes.map(\.quote.string)
        }
    }

    /// - Parameters:
    ///   - file: one paragraph per line, and a line that starts with # opens a chapter.
    ///   - name: which model reads as well. Nil for the rules alone.
    static func run(_ file: String, model name: String? = nil) async throws {
        let model = try name.map { name in
            guard let model = models[name] else { throw Trouble("There is no model called \(name), only \(models.keys.sorted().joined(separator: ", "))") }
            return model()
        }
        var ids = IdentityMaker(), project = Project(id: ids.make(), title: "Novel")
        for chapter in ("\n" + (try String(contentsOfFile: file, encoding: .utf8))).components(separatedBy: "\n# ").dropFirst() {
            let lines = chapter.split(separator: "\n").map(String.init)
            let id = try project.addSection(role: .chapter, title: ExactString(lines.first ?? ""), ids: &ids), header = project.sections[id]!.header
            let blocks = lines.dropFirst().map { TextBlock(id: ids.make(), text: ExactString($0)) }
            try project.setSection(ProjectSection(header: header, scenes: [ProjectScene(id: ids.make(), blocks: blocks)]))
        }
        let desk = Desk(), session = try desk.open(project), reader = BookReader(session, model: model, conditions: AnyMoment())
        // A model that can't be asked would be waited for without end.
        try await wait { model == nil ? reader.isCurrent : reader.isAtRest || reader.reading.map { $0.model != .ready } ?? false }
        if model != nil, let state = reader.reading?.model, state != .ready { throw Trouble("The model can’t be asked: \(state)") }
        guard let reading = reader.reading else { return }
        var found = Found()
        let places = Dictionary(uniqueKeysWithValues: reading.order.enumerated().map { ($1, $0) })
        for id in reading.order {
            let one = reading.entity(id)!
            let kind = if case .known(let kind) = one.kind { kind.rawValue } else { "unknown" }
            found.cards.append(Card(label: one.label, kind: kind, names: one.names.map(\.text), mentions: one.mentions.count))
        }
        for question in reading.questions {
            switch question.subject {
            case .who(let who):
                switch who.subject {
                case .same(let one, let two): found.questions.append([one, two].compactMap { places[$0] })
                case .which(let one, let options): found.questions.append(([one] + options).compactMap { places[$0] })
                case .kind, .shared, .meant, .inside: break
                }
            case .family(let tie):
                guard let one = places[tie.one], let two = places[tie.two] else { continue }
                found.family.append(Tie(tie, one, two))
            case .whose, .twoFacts, .dates, .countedFrom: break
            }
        }
        for tie in reading.ties {
            guard let one = places[tie.one], let two = places[tie.two] else { continue }
            found.family.append(Tie(tie, one, two))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        FileHandle.standardOutput.write(try encoder.encode(found))
        await session.close()
    }
}
