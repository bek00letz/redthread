import Foundation

/// One question about words of a book.
public struct OnlineQuestion: Codable, Hashable, Sendable {
    public var instructions: String
    /// Words of the book, always apart from the instructions.
    public var text: String
    /// As much answer as the job needs. What a model thinks before it answers comes on top.
    public var mostTokens: Int

    public init(_ instructions: String, about text: String, mostTokens: Int) {
        (self.instructions, self.text, self.mostTokens) = (instructions, text, mostTokens)
    }

    /// Also where nobody puts spaces between them. What the author is shown has to be counted the same way.
    public static func words(in text: String) -> Int {
        var count = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in count += 1 }
        return count
    }
}

/// What a question is for, so the author can see later what was sent. It has no words of the book.
public struct Errand: Codable, Hashable, Sendable {
    /// The book by its identity, never its title.
    public var book: String
    /// "ties"
    public var job: String
    /// Which chapters the words are from, by their identities.
    public var chapters: [String]

    public init(book: String, job: String, chapters: [String] = []) { (self.book, self.job, self.chapters) = (book, job, chapters) }
}

/// Everything the helper can be told. There is no way to send words except `ask`, and that needs a yes.
public enum OnlineRequest: Sendable {
    /// Which models a service has. Nothing but the key goes there. Programs on this Mac have none.
    case models(Service, ServiceKey?)
    /// Sends the page we invented (`TryOut`), and no word of the author's.
    case tryOut(Service, ServiceKey?, model: OnlineCard)
    case ask(OnlineQuestion, Service, ServiceKey?, model: OnlineCard, for: Errand)

    /// The author said yes to sending this book to this service, and saw how many words that is. Only their own click may
    /// lead here, and to `readOn`. Tools/PackageChecks/one_place.py looks after that.
    /// - Parameter only: the one job it is for, if they were asked about that job alone. Nothing else may go then.
    case sayYes(book: String, Service, words: Int, only: String? = nil)
    /// The author said yes before, and now wants so many words read. It is no yes by itself.
    case readOn(book: String, ServiceAddress, words: Int)
    /// There is a yes, and the author asks about a few words themselves. They come on top of what the yes is for, so that help
    /// with a sentence takes nothing from the reading. It is no yes by itself, and never more than `Yes.few`.
    case alsoThese(book: String, ServiceAddress, words: Int)
    /// Of one book, or of all if there is none named.
    case takeBack(book: String?, ServiceAddress)
    /// Of one book, or of all if there is none named.
    case yeses(book: String?)
    case sent(book: String?)
}

public enum OnlineReply: Codable, Hashable, Sendable {
    case models([OnlineCard])
    case answer(String, Used)
    /// - Parameter isWhole: false if an earlier list couldn't be read and was put aside. Then the author has to be told.
    case yeses([Yes], isWhole: Bool = true)
    case sent([Sent], isWhole: Bool = true)
    case done
    case problem(OnlineProblem)
}

/// A model as its service lists it.
public struct OnlineCard: Codable, Hashable, Sendable {
    /// What it is asked for with.
    public var id: String
    public var name: String
    /// How it is shown. Some services write "models/" before every one.
    public var title: String { Self.bare(name) }
    /// What it is called, with or without that.
    public var bareID: String { Self.bare(id) }
    private static func bare(_ name: String) -> String { name.hasPrefix("models/") && name.count > 7 ? String(name.dropFirst(7)) : name }

    /// How much it takes at once, counted as it counts. Nil if the service doesn't say.
    public var holds: Int?
    public var mostTokens: Int?
    /// The day it ends, as the service writes it.
    public var ends: String?
    /// Where it runs, for one of a program on this Mac. Nil is as good as online.
    public var place: Place?
    /// How large its file is.
    public var bytes: Int?
    /// It thinks before it answers, and can be told not to.
    public var thinks: Bool?

    public enum Place: String, Codable, Sendable {
        /// Nothing leaves this Mac.
        case thisMac
        /// Another computer of the author's may answer, and nobody says which one does.
        case thisMacOrAnother = "this-mac-or-another"
        case online
    }

    public init(id: String, name: String? = nil, holds: Int? = nil, mostTokens: Int? = nil, ends: String? = nil, place: Place? = nil, bytes: Int? = nil, thinks: Bool? = nil) {
        /// None at all is as good as not said.
        func some(_ number: Int?) -> Int? { number.map(Count.limited).flatMap { $0 > 0 ? $0 : nil } }
        (self.id, self.name, self.holds, self.mostTokens, self.ends) = (id, name ?? id, some(holds), some(mostTokens), ends)
        (self.place, self.bytes, self.thinks) = (place, bytes.flatMap { $0 > 0 ? $0 : nil }, thinks)
    }
}

/// What a question really used, as the service counts. Nil if it didn't say.
public struct Used: Codable, Hashable, Sendable {
    public private(set) var read: Int?
    public private(set) var written: Int?
    public init(read: Int? = nil, written: Int? = nil) { (self.read, self.written) = (read.map(Count.limited), written.map(Count.limited)) }

    public init(from decoder: any Decoder) throws {
        let parts = try decoder.container(keyedBy: CodingKeys.self)
        self.init(read: try parts.decodeIfPresent(Int.self, forKey: .read), written: try parts.decodeIfPresent(Int.self, forKey: .written))
    }

    public static func + (one: Used, other: Used) -> Used {
        func sum(_ one: Int?, _ other: Int?) -> Int? { one == nil && other == nil ? nil : (one ?? 0) + (other ?? 0) }
        return Used(read: sum(one.read, other.read), written: sum(one.written, other.written))
    }
}

/// The author's yes to one book and one service, by its address. It holds for every model there, and for every job unless they
/// were asked about one alone.
public struct Yes: Codable, Hashable, Sendable {
    public var book: String
    public var address: ServiceAddress
    public var given: Date
    /// How many words may go before the author is asked again: twice as many as they last saw.
    @Count public var most: Int
    /// How many went since, or may have.
    @Count public var gone: Int
    public var left: Int { max(most - gone, 0) }
    /// The one job it is for. Nil for all of them.
    public var only: String?
    public func holds(for job: String) -> Bool { only == nil || only == job }

    public init(book: String, address: ServiceAddress, given: Date, most: Int, gone: Int = 0, only: String? = nil) {
        (self.book, self.address, self.given, self.most, self.gone, self.only) = (book, address, given, most, gone, only)
    }

    /// What `alsoThese` can add at most: a few sentences and what stands around them, and no chapter.
    public static let few = 1_000

    /// Reading may need more than was shown, because the author goes on writing meanwhile. Twice as much is a mistake of ours.
    public static func most(shown words: Int) -> Int { Count.limited(Count.limited(words) * 2) }
}

/// What went to a service on one day, for one job. No words of the book, and it goes nowhere.
public struct Sent: Codable, Hashable, Sendable {
    public var errand: Errand
    public var service: String
    public var address: ServiceAddress
    public var model: String
    public var first: Date
    public var last: Date
    @Count public var questions = 0
    /// How many words of the book, counted each time they went.
    @Count public var words = 0
    /// These were on their way when the line broke, or the Mac went off. Nobody can tell whether they arrived.
    @Count public var maybeQuestions = 0
    @Count public var maybeWords = 0
    public var used = Used()

    public init(_ errand: Errand, to service: Service, model: String, at now: Date) {
        (self.errand, self.service, address, self.model, first, last) = (errand, service.name, service.address, model, now, now)
    }
}

/// A page we invented, to see whether a model can be used at all.
public enum TryOut {
    public static let page = """
        Wenna Tarrow climbed the lighthouse stairs with the lamp oil. Her brother Corin had gone down to the boats an hour before.
        “You’ll want the good rope,” said Isolde Pask. She had married Corin in the spring, and she still counted the steps aloud.
        Captain Drewe waited at the top. He paid Wenna on the first of every month, and never a day later.
        """

    public static let question = OnlineQuestion("""
        You read fiction. Say how the people in the passage are tied to each other. One tie on each line, in this form and nothing else:
        name | tie | name | words
        The first person is the tie of the second. The words are copied from the passage, exactly and from one place, and they say it.
        """, about: "Passage:\n" + page, mostTokens: 400)
}
