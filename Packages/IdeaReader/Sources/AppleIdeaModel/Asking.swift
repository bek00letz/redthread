import FoundationModels
import IdeaReader

/// The instructions. None of them holds a name or an example that could turn up in an answer.
enum Ask {
    private static let start = """
        An author is telling you an idea for a story in loose words, the way you tell a friend. \
        It is cut into numbered pieces. You only sort the pieces by their numbers. You never add anything. \

        """
    private static let things = """
        List the people in the story and the places in it. \
        For each, copy the author's shortest words for them exactly: a name if there is one, otherwise words such as a job or a family tie. \
        Then give the numbers of all pieces about them. \
        Someone who has a name and is also described in other words is one person: list them once, under the name. \
        When the author takes something back, list only what they settled on. \
        Do not list people or places that are only a comparison, or things, times, moods or titles.
        """
    private static let scenes = """
        List the scenes. A scene is something that happens at one time and place, and could be watched. \
        Pieces that only say who someone is, what a place is like, what the mood is, or what the author thinks of the idea are not scenes. \
        If nothing happens, there are no scenes. \
        For each scene give the numbers of its pieces, and a title of two to six words copied exactly from those pieces.
        """
    private static let when = """
        For each scene say when it happens in the story, next to the scene told just before it: \
        after it, before it, first of all, last of all, or not said. \
        Authors often remember an earlier scene late. Copy the author's words that say when, or leave that empty if there are none.
        """
    static let everything = start + things + " " + scenes + " " + when
    static let peopleAndPlaces = start + things
    static let scenesOnly = start + scenes
    static let order = """
        An author told the scenes of a story in loose words. They are numbered in the order they were told, \
        which may not be the order they happen in. \

        """ + when
    static let labels = start + """
        Go through the pieces one by one and label each. \
        event: something happens that could be watched. person: who someone is. place: what a place is like. \
        other: a mood, a thought about the idea, or talk that is not part of the story. \
        Name the people and the place in each piece with the author's words, always the same words for the same one. \
        For an event, say whether it starts a new scene, and when that scene happens next to the scene told before it.
        """
    static let gaps = start + """
        Find up to three pieces that leave open something the story needs, and say what is missing: \
        who, where, when, why, or what happens. Do not choose something that is said in another piece. If nothing important is open, give none.
        """
    static let same = """
        An author told you about a story before, and now tells you more. \
        You get the people, places and scenes that are already there, and new ones. \
        Give the pairs that are probably the same person, the same place or the same scene. \
        Most new ones are really new. If there are no pairs, give none.
        """
    static let chapters = """
        These are the scenes of a story in order. Give the numbers of the scenes where a new chapter should begin. \
        A chapter holds several scenes that belong together.
        """
}

@Generable struct SaidThing {
    @Guide(description: "The author's shortest words for this one, copied exactly")
    var words: String
    @Guide(description: "The numbers of the pieces about this one")
    var pieces: [Int]
    var thing: IdeaAnswer.Thing { .init(words, pieces) }
}

@Generable struct SaidThings {
    @Guide(description: "Each person once. May be empty.")
    var people: [SaidThing]
    @Guide(description: "Each place once. May be empty.")
    var places: [SaidThing]
}

@Generable struct SaidScene {
    @Guide(description: "The numbers of the pieces of this scene")
    var pieces: [Int]
    @Guide(description: "Two to six words copied exactly from those pieces")
    var title: String
}

@Generable struct SaidScenes {
    @Guide(description: "In the order they were told. Empty if nothing happens.")
    var scenes: [SaidScene]
}

@Generable enum Happens: String {
    case first, before, after, last, notSaid
    var when: IdeaAnswer.When { .init(rawValue: rawValue)! }
}

@Generable struct SaidTimedScene {
    @Guide(description: "The numbers of the pieces of this scene")
    var pieces: [Int]
    @Guide(description: "Two to six words copied exactly from those pieces")
    var title: String
    @Guide(description: "The author's words that say when it happens, copied exactly, or empty")
    var clue: String
    @Guide(description: "When it happens, next to the scene told just before it")
    var happens: Happens
}

@Generable struct SaidEverything {
    @Guide(description: "Each person once. May be empty.")
    var people: [SaidThing]
    @Guide(description: "Each place once. May be empty.")
    var places: [SaidThing]
    @Guide(description: "In the order they were told. Empty if nothing happens.")
    var scenes: [SaidTimedScene]
}

@Generable struct SaidTime {
    var number: Int
    @Guide(description: "The author's words that say when it happens, copied exactly, or empty")
    var clue: String
    @Guide(description: "When it happens, next to the scene told just before it")
    var happens: Happens
}

@Generable struct SaidOrder {
    @Guide(description: "One for each scene")
    var scenes: [SaidTime]
}

@Generable enum About: String { case event, person, place, other }

@Generable struct SaidLabel {
    var number: Int
    var about: About
    @Guide(description: "The people in this piece, in the author's words. Often empty.")
    var people: [String]
    @Guide(description: "The place in this piece, in the author's words, or empty")
    var place: String
    @Guide(description: "Whether an event starts a new scene")
    var startsScene: Bool
    @Guide(description: "When the scene happens, next to the scene told before it")
    var happens: Happens
}

@Generable struct SaidLabels {
    @Guide(description: "One for each piece, in order")
    var pieces: [SaidLabel]

    /// The labels put together: the same words are the same one, and a scene runs until the next begins.
    var answer: IdeaAnswer {
        var answer = IdeaAnswer()
        func add(_ words: String, _ number: Int, to list: inout [IdeaAnswer.Thing]) {
            guard !words.isEmpty else { return }
            if let index = list.firstIndex(where: { $0.words.lowercased() == words.lowercased() }) {
                list[index].pieces.append(number)
            } else {
                list.append(.init(words, [number]))
            }
        }
        for piece in pieces {
            for person in piece.people { add(person, piece.number, to: &answer.people) }
            add(piece.place, piece.number, to: &answer.places)
            guard piece.about == .event else { continue }
            if piece.startsScene || answer.scenes.isEmpty {
                answer.scenes.append(.init("", []))
                answer.times.append(.init(piece.happens.when))
            }
            answer.scenes[answer.scenes.count - 1].pieces.append(piece.number)
        }
        return answer
    }
}

@Generable enum SaidMissing: String {
    case who, place, time, why, whatHappens
    var missing: Missing {
        switch self {
        case .who: .who
        case .place: .where
        case .time: .when
        case .why: .why
        case .whatHappens: .whatHappens
        }
    }
}

@Generable struct SaidGap {
    var piece: Int
    var missing: SaidMissing
}

@Generable struct SaidGaps {
    @Guide(.maximumCount(3))
    var gaps: [SaidGap]
}

@Generable struct SaidPair {
    @Guide(description: "The number of the new one")
    var new: Int
    @Guide(description: "The number of the one already there")
    var known: Int
}

@Generable struct SaidPairs {
    @Guide(description: "Often empty")
    var pairs: [SaidPair]
}

@Generable struct SaidChapters {
    @Guide(description: "The numbers of the scenes that begin a chapter")
    var starts: [Int]
}
