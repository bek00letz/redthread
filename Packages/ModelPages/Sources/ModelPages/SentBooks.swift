import Foundation
import Observation
import OnlineModels
import ProjectModel

/// Which books went where, from the helper's own notes. It is asked each time somebody looks.
@MainActor @Observable
final class SentBooks {
    /// A book and a service.
    struct Entry: Identifiable, Hashable {
        var book: Book
        var service: String
        var address: ServiceAddress
        /// The author's yes still holds.
        var isAllowed: Bool
        /// It holds for words they select and ask about, and for no chapter.
        var isOnlyForWords = false
        var lines: [SentLine]
        /// Not all that went is in the list, because an older part of it can't be read.
        var isWhole = true
        var id: String { "\(book.id) \(address)" }

        var below: String {
            let sum = SentLine.words(lines.reduce(0) { $0 + $1.words }, maybe: lines.reduce(0) { $0 + $1.maybeWords }).map { "\($0) so far" } ?? "nothing so far"
            return isAllowed && isOnlyForWords ? "Only words you ask about, to \(service), \(sum)" : isAllowed ? "To \(service), \(sum)" : "No longer to \(service), \(sum)"
        }
    }

    private(set) var entries: [Entry]?
    private(set) var problem: String?
    /// Something that was noted earlier is gone. The author has to know that the list isn't everything.
    private(set) var missing: [String] = []
    @ObservationIgnored private let models: Models

    init(_ models: Models) { self.models = models }

    func look() async {
        // Nothing was ever sent, so the helper isn't even started for whoever only looks at the settings.
        guard models.hasAdded || !models.books.isEmpty else { return }
        guard case .yeses(let yeses, let areYesesWhole)? = try? await models.helper.send(.yeses(book: nil)), case .sent(let sent, let isSentWhole)? = try? await models.helper.send(.sent(book: nil)) else {
            if !Task.isCancelled { problem = "The list of what was sent can’t be read just now." }
            return
        }
        problem = nil
        missing = []
        if !isSentWhole { missing.append(Self.listIsCut) }
        // As soon as one is given anew, whoever asks was told.
        if yeses.isEmpty, !areYesesWhole || models.books.values.contains(where: \.hasYes) {
            missing.append("The note of which books may be sent can’t be found on this Mac. So each one asks again before anything goes.")
        }
        struct Place: Hashable { var book: String, address: ServiceAddress }
        let onlyForWords = Set(yeses.filter { $0.only == Job.wording.rawValue }.map { Place(book: $0.book, address: $0.address) })
        let allowed = Set(yeses.map { Place(book: $0.book, address: $0.address) }), lines = Dictionary(grouping: sent) { Place(book: $0.errand.book, address: $0.address) }
        entries = allowed.union(lines.keys).map { place in
            let known = Service.known(at: place.address)?.name ?? lines[place]?.last?.service ?? models.choices.added.first { $0.service.address == place.address }?.service.name
                ?? place.address.url.host() ?? ""
            let book = models.books[place.book]
            return Entry(
                book: Book(id: place.book, title: book?.title ?? "", form: FormID(name: ExactString(book?.form ?? FormID.novel.name.string))), service: known, address: place.address, isAllowed: allowed.contains(place), isOnlyForWords: onlyForWords.contains(place),
                lines: SentLine.all(lines[place] ?? []), isWhole: isSentWhole
            )
        }
        .sorted { ($0.book.title.lowercased(), $0.id) < ($1.book.title.lowercased(), $1.id) }
    }

    static let listIsCut = "An earlier part of this list couldn’t be read, so it isn’t shown. The old file is still on this Mac."

    /// The yes is taken back. The list of what went stays.
    func stop(_ entry: Entry) async {
        let isNoted = await models.takeBack(entry.book.id, entry.address)
        if !isNoted { problem = "This Mac couldn’t note that. Check that there is room on the disk, and try again." }
        // Whatever is under way finds out with its next question. This only lets it be told at once where the reading is.
        models.goOn(entry.address)
        await look()
    }
}

/// What went on one day, for one job and to one model.
struct SentLine: Hashable, Identifiable {
    var day: Date
    var job: String
    var model: String
    var chapters: Int
    var questions: Int
    var words: Int
    /// They were under way when the line broke, so nobody knows.
    var maybeWords = 0
    var read: Int?
    var written: Int?
    var id: String { "\(day.timeIntervalSince1970) \(job) \(model)" }

    static func all(_ sent: [Sent], _ calendar: Calendar = .current) -> [SentLine] {
        struct Same: Hashable { var day: Date, job: String, model: String }
        func sum(_ numbers: [Int?]) -> Int? { numbers.contains { $0 != nil } ? numbers.reduce(0) { $0 + ($1 ?? 0) } : nil }
        return Dictionary(grouping: sent) { Same(day: calendar.startOfDay(for: $0.first), job: $0.errand.job, model: $0.model) }.map { same, lines in
            SentLine(
                day: same.day, job: Job(rawValue: same.job)?.name ?? "Something else", model: OnlineCard(id: same.model).bareID, 
                // A few words of a chapter aren't the chapter.
                chapters: same.job == Job.wording.rawValue ? 0 : Set(lines.flatMap(\.errand.chapters)).count,
                questions: lines.reduce(0) { $0 + $1.questions }, words: lines.reduce(0) { $0 + $1.words }, maybeWords: lines.reduce(0) { $0 + $1.maybeWords }, read: sum(lines.map(\.used.read)), written: sum(lines.map(\.used.written))
            )
        }
        .sorted { ($1.day, $0.job, $0.model) < ($0.day, $1.job, $1.model) }
    }

    /// "Ties between people, 41 chapters"
    func title(in book: Book) -> String { chapters == 0 ? job : "\(job), \(book.counted(chapters))" }

    /// "392 words, and maybe 120 more". Nil if nothing went.
    static func words(_ words: Int, maybe: Int) -> String? {
        func counted(_ count: Int) -> String { "\(count.formatted()) \(count == 1 ? "word" : "words")" }
        switch (words, maybe) {
        case (0, 0): return nil
        case (_, 0): return counted(words)
        case (0, _): return "maybe \(counted(maybe))"
        default: return "\(counted(words)), and maybe \(maybe.formatted()) more,"
        }
    }

    var below: String {
        var parts = ["\(Self.words(words, maybe: maybeWords) ?? "Nothing") to \(model)"]
        if read != nil || written != nil { parts.append("\(((read ?? 0) + (written ?? 0)).formatted()) tokens, as the service counted") }
        return parts.joined(separator: " · ")
    }
}
