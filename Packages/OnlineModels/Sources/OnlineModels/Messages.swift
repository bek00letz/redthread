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
    /// Which models a service has. Nothing but the key goes there.
    case models(Service, ServiceKey)
    /// Sends the page we invented (`TryOut`), and no word of the author's.
    case tryOut(Service, ServiceKey, model: OnlineCard)
    case ask(OnlineQuestion, Service, ServiceKey, model: OnlineCard, for: Errand)

    /// The author said yes to sending this book to this service, and saw how many words that is. Only their own click may
    /// lead here, and to `readOn`. Tools/PackageChecks/one_place.py looks after that.
    case sayYes(book: String, Service, words: Int)
    /// The author said yes before, and now wants so many words read. It is no yes by itself.
    case readOn(book: String, ServiceAddress, words: Int)
    case takeBack(book: String, ServiceAddress)
    /// Of one book, or of all if there is none named.
    case yeses(book: String?)
    case sent(book: String?)
}

public enum OnlineReply: Codable, Hashable, Sendable {
    case models([OnlineCard])
    case answer(String, Used)
    case yeses([Yes])
    case sent([Sent])
    case done
    case problem(OnlineProblem)
}

/// A model as its service lists it.
public struct OnlineCard: Codable, Hashable, Sendable {
    /// What it is asked for with.
    public var id: String
    public var name: String
    /// How much it takes at once, counted as it counts. Nil if the service doesn't say.
    public var holds: Int?
    public var mostTokens: Int?
    /// The day it ends, as the service writes it.
    public var ends: String?

    public init(id: String, name: String? = nil, holds: Int? = nil, mostTokens: Int? = nil, ends: String? = nil) {
        (self.id, self.name, self.holds, self.mostTokens, self.ends) = (id, name ?? id, holds, mostTokens, ends)
    }
}

/// What a question really used, as the service counts. Nil if it didn't say.
public struct Used: Codable, Hashable, Sendable {
    public var read: Int?
    public var written: Int?
    public init(read: Int? = nil, written: Int? = nil) { (self.read, self.written) = (read, written) }
}

/// The author's yes to one book and one service, by its address. It holds for every job and every model there.
public struct Yes: Codable, Hashable, Sendable {
    public var book: String
    public var address: ServiceAddress
    public var given: Date
    /// How many words may still go before the author is asked again: twice as many as they last saw, less what went since.
    public var left: Int

    public init(book: String, address: ServiceAddress, given: Date, left: Int) {
        (self.book, self.address, self.given, self.left) = (book, address, given, left)
    }

    /// Reading may need more than was shown, because the author goes on writing meanwhile. Twice as much is a mistake of ours.
    public static func most(shown words: Int) -> Int { max(words, 0).multipliedReportingOverflow(by: 2).overflow ? .max : max(words, 0) * 2 }
}

/// What went to a service on one day, for one job. No words of the book, and it goes nowhere.
public struct Sent: Codable, Hashable, Sendable {
    public var errand: Errand
    public var service: String
    public var address: ServiceAddress
    public var model: String
    public var first: Date
    public var last: Date
    public var questions = 0
    /// How many words of the book, counted each time they went.
    public var words = 0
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
