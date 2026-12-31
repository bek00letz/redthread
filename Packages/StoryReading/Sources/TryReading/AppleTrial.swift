import AppleReading
import Foundation
import ProjectModel
import ProjectSession
import StoryReading

/// Reads a short invented story with Apple's model, stops in the middle, goes on, and reads one change.
@MainActor enum AppleTrial {
    private static let chapters = [
        """
        Mara Voss had red hair and a dented flask that had been her mother's. She kept the lamps at Larkhouse, and nobody in Fennick could say since when.
        “You never said he was coming,” said Tobin Hale. He was the harbour master, a small man with grey eyes.
        In 1911 Tobin had left Fennick for good, or so he had told everyone. Two years later he was back, and he never spoke of it.
        """,
        """
        The kitchen at Larkhouse smelled of tar and old rope. Mara walked through it without a light.
        “Is that you, Maisie?” called Ilse Brandt from the stairs. Ilse was the only one who called her that.
        Her brother Oskar carried a pocket watch that did not go. He had been a glazier once, in Upper Sallow.
        """,
        """
        On the morning of the auction Hale stood by the sea wall. Oskar Brandt came down from Upper Sallow with the ledger under his arm.
        “It was never yours,” Tobin said. The gulls kept their distance.
        Mara had black hair in the photograph, and she did not look at it twice.
        """,
    ]

    static func run() async throws {
        var ids = IdentityMaker(), project = Project(id: ids.make(), title: "The Lamp House")
        for (number, text) in chapters.enumerated() {
            let id = try project.addSection(role: .chapter, title: ExactString("Chapter \(number + 1)"), ids: &ids)
            for line in text.split(separator: "\n") {
                let end = project.sections[id]!.length - 1
                try project.type(String(line), replacing: end..<end, in: id, ids: &ids)
                try project.splitBlock(at: project.sections[id]!.length - 1, in: id, ids: &ids)
            }
        }
        let desk = Desk(), clock = ContinuousClock.now
        func say(_ text: String) { print("\((clock.duration(to: .now).inMilliseconds / 1000).formatted(.number.precision(.fractionLength(1)))) s  \(text)") }
        func say(_ reader: BookReader) {
            guard let reading = reader.reading else { return say("nothing yet") }
            say("\(reading.record.entities.count) people and places, \(reading.facts.facts.count) facts, \(reader.questions.count) questions, \(reading.gaps.count) passages to read, model \(reading.model)")
        }
        func watch(_ reader: BookReader, _ owner: AnyObject) {
            reader.observe(owner) { change in
                if change == .reading { say(reader) } else if let progress = reader.progress {
                    say("\(progress.fraction.formatted(.percent.precision(.fractionLength(0)))), about \(progress.timeLeft.formatted(.units())) left")
                }
            }
        }
        let owner = NSObject(), end = ContinuousClock.now + .seconds(240)
        let session = try desk.open(project), first = BookReader(session, model: .apple)
        watch(first, owner)
        // Time for an answer or two. What the next launch says first shows that they were kept.
        try await Task.sleep(for: .seconds(4))
        await session.close()
        say("closed, \(first.reading?.isComplete == true ? "after the end" : "in the middle")")

        let again = try desk.open(project), reader = BookReader(again, model: .apple)
        watch(reader, owner)
        try await wait { reader.reading?.isComplete == true || ContinuousClock.now > end }
        say("typing one sentence")
        try again.change("Typing") { project, ids in
            try project.type("Oskar had a limp. ", replacing: 0..<0, in: project.outline.all[2], ids: &ids)
            return nil
        }
        try await wait { reader.isCurrent && reader.reading!.isComplete || ContinuousClock.now > end }
        guard let reading = reader.reading else { return }
        for id in reading.order {
            guard let entity = reading.entity(id) else { continue }
            let kind = switch entity.kind { case .known(let kind): kind.rawValue; case .unknown: "person or place" }
            print("\n\(kind): \(entity.names.map(\.text).joined(separator: ", ")) (\(entity.mentions.count))")
            for fact in reading.facts(about: id) { print("  \(fact.kind): “\(fact.words.quote)” \(fact.saying == .told ? "" : "(said)")") }
        }
        print("\nQuestions:")
        for question in reader.questions { print("  \(question.id.prefix(8)) \(question.passages.map { "“\($0.quote)”" }.joined(separator: " and ")) \(question.replies)") }
        await again.close()
    }
}
