import Foundation

/// Sorts what an author said. It never fails: what could not be sorted is left over, with the reason.
public struct IdeaReader: Sendable {
    private let model: (any IdeaModel)?
    /// About as many words as Apple's model sorts well at once.
    private let most: Int

    public init(model: (any IdeaModel)?, most: Int = 300) {
        (self.model, self.most) = (model, most)
    }

    /// `known` is what the project already has, when the author tells more later.
    public func read(_ text: String, known: [KnownCard] = []) async -> IdeaReading {
        var reading = IdeaReading(told: Told(text))
        let all = reading.told.pieces.indices
        guard !reading.told.words.isEmpty else { return reading }
        do {
            guard let model else { throw IdeaProblem.noModel }
            try model.check(text)
        } catch {
            reading.unread = [.init(pieces: all, problem: error as? IdeaProblem ?? .failed)]
            return reading
        }
        var sorter = Sorter(told: reading.told)
        for part in parts(of: reading.told) { await sort(part, into: &sorter, &reading) }
        reading.places = sorter.cards(.place)
        // The model sometimes lists a hotel among the people too.
        let places = Set(reading.places.map { Told.plain(reading.title($0)) })
        reading.people = sorter.cards(.person).filter { !places.contains(Told.plain(reading.title($0))) }
        reading.scenes = sorter.ordered()
        reading.chapters = await chapters(of: reading)
        reading.gaps += sorter.gaps + reading.scenes.filter { $0.order == .unsure }.map { .init(piece: $0.pieces.min()!, kind: .order) }
        reading.matches = matches(of: reading, known)
        reading.doubles = doubles(of: reading.people.map(reading.title), IdeaReading.Subject.person)
            + doubles(of: reading.places.map(reading.title), IdeaReading.Subject.place)
        reading.dropped = sorter.dropped
        return reading
    }

    /// Long tellings are read a part at a time, cut where a piece ends.
    private func parts(of told: Told) -> [Range<Int>] {
        var parts: [Range<Int>] = [], start = 0, count = 0
        let sizes = Dictionary(grouping: told.words, by: \.piece).mapValues(\.count)
        for piece in told.pieces.indices {
            let size = sizes[piece] ?? 0
            if count + size > most, piece > start {
                parts.append(start..<piece)
                (start, count) = (piece, 0)
            }
            count += size
        }
        return parts + [start..<told.pieces.count]
    }

    private func sort(_ part: Range<Int>, into sorter: inout Sorter, _ reading: inout IdeaReading) async {
        let pieces = part.map(reading.told.said)
        do {
            // These answers are needed before any is used, so a part is read whole or left over whole.
            let people = try await ask(.people(pieces)).things
            let places = try await ask(.places(pieces)).things, events = try await ask(.events(pieces)).things
            // These are extra. Without them the cards are still good.
            let more = try? await ask(.morePeople(pieces, listed: people.map(\.words))).things
            let open = try? await ask(.open(pieces)).things
            sorter.add(people, .person, from: part)
            sorter.add((more ?? []).filter { new in !people.contains { Told.plain($0.words) == Told.plain(new.words) } }, .person, from: part)
            sorter.add(places, .place, from: part)
            sorter.add(events: events, from: part)
            sorter.add(open: open ?? [], from: part)
            // A few events are a few scenes. Asked about those, the model puts the whole story into one.
            if sorter.events.count >= 8, let runs = try? await ask(.together(sorter.events.map { sorter.words(of: $0.pieces) })).runs {
                sorter.join(runs)
            }
            sorter.closePart()
        } catch IdeaProblem.tooLong where part.count > 1 {
            let middle = (part.lowerBound + part.upperBound) / 2
            await sort(part.lowerBound..<middle, into: &sorter, &reading)
            await sort(middle..<part.upperBound, into: &sorter, &reading)
        } catch {
            reading.unread.append(.init(pieces: part, problem: error as? IdeaProblem ?? .failed))
        }
    }

    /// Only with enough scenes, and only if every chapter gets at least two.
    private func chapters(of reading: IdeaReading) async -> [Range<Int>] {
        guard reading.scenes.count >= 8,
              let answer = try? await ask(.chapters(reading.scenes.map(reading.title))) else { return [] }
        let count = reading.scenes.count
        let starts = [0] + Set(answer.starts.map { $0 - 1 }).filter { (1..<count).contains($0) }.sorted()
        let runs = zip(starts, starts.dropFirst() + [count]).map { $0..<$1 }
        return runs.count > 1 && runs.allSatisfy { $0.count > 1 } ? runs : []
    }

    /// A new card that shares a name with one already there, or whose title is among the words of its card.
    private func matches(of reading: IdeaReading, _ known: [KnownCard]) -> [IdeaReading.Match] {
        func matches(_ card: IdeaReading.Card, _ kind: KnownCard.Kind, _ subject: IdeaReading.Subject) -> [IdeaReading.Match] {
            let title = reading.title(card), old = known.indices.filter { known[$0].kind == kind }
            let named = old.filter { Told.shareAName(title, known[$0].title) }
            let words = Set(Told.words(in: title).map(\.plain))
            let found = named.isEmpty ? old.filter { words.isSubset(of: Told.words(in: known[$0].words).map(\.plain)) } : named
            return found.map { .init(new: subject, known: $0) }
        }
        return reading.people.enumerated().flatMap { matches($1, .person, .person($0)) }
            + reading.places.enumerated().flatMap { matches($1, .place, .place($0)) }
    }

    private func doubles(of titles: [String], _ subject: (Int) -> IdeaReading.Subject) -> [IdeaReading.Double] {
        titles.indices.flatMap { one in
            titles.indices.filter { $0 > one && Told.shareAName(titles[one], titles[$0]) }.map { .init(one: subject(one), other: subject($0)) }
        }
    }

    private func ask(_ question: IdeaQuestion) async throws -> IdeaAnswer {
        guard let model else { throw IdeaProblem.noModel }
        return try await model.answer(question)
    }
}
