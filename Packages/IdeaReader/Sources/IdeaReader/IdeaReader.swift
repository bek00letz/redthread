import Foundation
import LanguageModels

/// Sorts what an author said. It never fails: what could not be sorted is left over, with the reason.
public struct IdeaReader: Sendable {
    /// About as many words as Apple's model sorts well. More is read a part at a time, with poorer scenes.
    public static let comfortable = 300

    private let model: (any IdeaModel)?
    private let words: any WordReader
    private let most: Int

    public init(model: (any IdeaModel)?, words: any WordReader = MacWords(), most: Int = comfortable) {
        (self.model, self.words, self.most) = (model, words, most)
    }

    /// `known` is what the project already has, when the author tells more later.
    public func read(_ text: String, known: [KnownCard] = []) async -> IdeaReading {
        var reading = IdeaReading(told: Told(text))
        let all = reading.told.pieces.indices
        guard !reading.told.words.isEmpty else { return reading }
        do {
            guard let model else { throw ModelProblem.noModel }
            try model.check(text)
        } catch {
            reading.unread = [.init(pieces: all, problem: error as? ModelProblem ?? .failed)]
            return reading
        }
        var sorter = Sorter(told: reading.told)
        for part in parts(of: reading.told) { await sort(part, into: &sorter, &reading) }
        sorter.dropPlacesAmongPeople()
        let people = sorter.joinDescriptions(.person), sites = sorter.joinDescriptions(.place)
        sorter.dropMoods(words.facts(about: text))
        reading.places = sorter.cards(.place)
        reading.people = sorter.cards(.person)
        reading.scenes = sorter.ordered()
        reading.gaps += sorter.gaps + reading.scenes.filter { $0.order == .unsure }.map { .init(piece: $0.pieces.min()!, kind: .order) }
        reading.matches = matches(of: reading, known)
        reading.doubles = doubles(of: reading.people.map(reading.title), people, IdeaReading.Subject.person)
            + doubles(of: reading.places.map(reading.title), sites, IdeaReading.Subject.place)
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
            // Asked who is in it, the model finds somebody in any idea, also "funny" and "forgiveness" in one that is
            // only a mood. Asked about each word, it knows better.
            let words = sorter.titles(in: part)
            if !words.isEmpty, let kinds = try? await ask(.kinds(pieces, words: words)).kinds { sorter.settle(kinds) }
            sorter.add(events: events, from: part)
            sorter.add(open: open ?? [], from: part)
            // A few events are a few scenes. Asked about those, the model puts the whole story into one.
            if sorter.events.count >= 8, let runs = try? await ask(.together(sorter.events.map { sorter.words(of: $0.pieces) })).runs {
                sorter.join(runs)
            }
            sorter.closePart()
        } catch ModelProblem.tooLong where part.count > 1 {
            let middle = (part.lowerBound + part.upperBound) / 2
            await sort(part.lowerBound..<middle, into: &sorter, &reading)
            await sort(middle..<part.upperBound, into: &sorter, &reading)
        } catch {
            reading.unread.append(.init(pieces: part, problem: error as? ModelProblem ?? .failed))
        }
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

    private func doubles(of titles: [String], _ found: [(Int, Int)], _ subject: (Int) -> IdeaReading.Subject) -> [IdeaReading.Double] {
        titles.indices.flatMap { one in
            titles.indices.filter { other in
                other > one && (Told.shareAName(titles[one], titles[other]) || found.contains { $0 == (one, other) })
            }.map { .init(one: subject(one), other: subject($0)) }
        }
    }

    private func ask(_ question: IdeaQuestion) async throws -> IdeaAnswer {
        guard let model else { throw ModelProblem.noModel }
        return try await model.answer(question)
    }
}
