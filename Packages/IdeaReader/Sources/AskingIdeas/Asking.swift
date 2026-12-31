import IdeaReader

/// The instructions, and how the lines that come back are read. A line that cannot be read is skipped. The small
/// example shows the shape of an answer. Words from it that turn up in one are thrown away, as they were not said.
enum Ask {
    private static let start = """
        An author is telling you an idea for a story in loose words, the way you tell a friend. \
        It is cut into numbered pieces. You only sort the pieces by their numbers. You never explain or translate anything.

        """

    private static let example = """


        Example:
        1. There's a clockmaker, Tilda,
        2. she can't stand noise.
        3. One night a clock speaks to her in the attic
        4. and she runs down to the harbour.
        5. I love that bit.
        6. Her uncle finds her there in the morning.
        7. No idea what he wants yet.

        Answer:

        """

    static let people = start + """
        List every person in the story, one line for each. Write the author's own shortest words for that person, then | \
        and the numbers of the pieces about that person. Use the name if there is one. \
        People without a name count too: use the author's words for them. \
        Someone with a name who is also described in other words gets one line, under the name. \
        Two people with the same name get two lines, with the words that tell them apart. \
        If the author takes someone back, leave that one out. If there is nobody, write only: none
        """ + example + """
        Tilda | 1, 2, 3, 4, 6
        Her uncle | 6, 7
        """

    static let morePeople = start + """
        Somebody has begun a list of the people in the story. Find those who are still missing: family, neighbours, helpers, strangers, \
        anyone who does something or is spoken of. One line for each: the author's own shortest words for that person, then | \
        and the numbers of the pieces about that person. Do not repeat anyone, also not under other words. If nobody is missing, write only: none
        """ + example.replacing("Answer:", with: "Already on the list: Tilda\n\nAnswer:") + """
        Her uncle | 6, 7
        """

    static let places = start + """
        List every place in the story, one line for each: towns, streets, buildings, rooms, landscapes. \
        Write the author's own shortest words for that place, then | and the numbers of the pieces about that place. \
        Times, things and moods are not places. If there is no place, write only: none
        """ + example + """
        attic | 3
        harbour | 4, 6
        """

    static let kinds = """
        An author is telling you an idea for a story in loose words. You get the idea and a numbered list of words from it. \
        Say what each of those words stands for in the idea. Write one line for each, with its number, in one of these three ways, and nothing else:
        1. word: person
        1. word: place
        1. word: neither
        A person is somebody in the story, with or without a name. An animal, a ghost or a machine that acts counts as a person too. \
        A place is somewhere the story can happen: a town, a building, a room, a landscape. \
        Neither is all the rest: feelings, themes, weather, times, things, and what the book should be like. In many ideas every word is neither.

        Example:
        Sad and slow, mostly about pride. There's a clockmaker, Tilda, and her deaf cat, up in the attic with the clocks. Maybe a diary. Long sentences.

        1. Sad
        2. pride
        3. Tilda
        4. her deaf cat
        5. attic
        6. clocks
        7. a diary
        8. Long sentences

        Answer:
        1. Sad: neither
        2. pride: neither
        3. Tilda: person
        4. her deaf cat: person
        5. attic: place
        6. clocks: neither
        7. a diary: neither
        8. Long sentences: neither
        """

    static let events = start + """
        List what happens in the story, in the order it was told, one line for each event. An event happens at one moment \
        and could be filmed. Copy the author's own two to six words that say what happens, then | and the numbers of its pieces. \
        Leave out every piece that only says who someone is, what a place is like, what always happens, or what the author thinks or feels. \
        Many ideas have only one or two events. If nothing happens, write only: none
        """ + example + """
        a clock speaks to her | 3, 4
        Her uncle finds her | 6
        """

    static let together = """
        These are the events of a story, numbered, in the author's loose words. A scene is what happens in one place without a break in time. \
        Put events that follow each other into one scene if they happen in the same place, one right after the other. \
        Write one line for each scene, with the numbers of its events.

        Example:
        1. A clock speaks to her in the attic.
        2. She drops the lamp.
        3. The next day her uncle comes to the harbour.
        4. He asks her about the clock
        5. and she lies.
        6. In winter she sells the shop.

        Answer:
        1, 2
        3, 4, 5
        6
        """

    static let open = start + """
        Find the places where the author says that they do not know something yet or have not decided it. \
        One line for each: the author's words that say so, then | and the number of the piece. Usually there are none. Then write only: none
        """ + example + """
        No idea what he wants yet | 7
        """

    // MARK: Reading the lines

    private static func fields(_ text: String) -> [[String]] {
        text.split(whereSeparator: \.isNewline).map { line in
            line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces.union(["\"", "“", "”", "*", "-"])) }
        }
    }

    /// "1, 4-6" is 1, 4, 5 and 6.
    static func numbers(_ text: String) -> [Int] {
        var result: [Int] = [], isRange = false
        let parts = text.replacing("–", with: "-").split { !$0.isNumber && $0 != "-" }.joined(separator: " ").replacing("-", with: " - ")
        for part in parts.split(separator: " ") {
            if part == "-" { isRange = true; continue }
            guard let number = Int(part), number < 10_000 else { continue }
            if isRange, let last = result.last, last < number { result += (last + 1)...number } else { result.append(number) }
            isRange = false
        }
        return result
    }

    static func things(_ text: String) -> [IdeaAnswer.Thing] {
        fields(text).compactMap { line in
            guard line.count > 1 else { return nil }
            // The model sometimes numbers its own lines.
            let words = line[0].replacing(/^\d+[.)]\s*/, with: "")
            return words.isEmpty ? nil : .init(words, numbers(line[1]))
        }
    }

    /// The number says which word is meant. The model shortens long ones.
    static func kinds(_ text: String, of words: [String]) -> [String: IdeaAnswer.Kind] {
        var kinds: [String: IdeaAnswer.Kind] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let number = Int(line.prefix { $0.isNumber }), words.indices.contains(number - 1), let colon = line.lastIndex(of: ":"),
                  let kind = IdeaAnswer.Kind(rawValue: line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces).lowercased()) else { continue }
            kinds[words[number - 1]] = kind
        }
        return kinds
    }

    static func runs(_ text: String) -> [[Int]] {
        text.split(whereSeparator: \.isNewline).map { numbers(String($0)) }.filter { !$0.isEmpty }
    }
}
