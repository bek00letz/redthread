import Foundation

/// Sorts what an author said. It never fails: what could not be sorted is left over, with the reason.
public struct IdeaReader: Sendable {
    /// The ways of asking that the trial compares.
    public enum Way: String, Codable, Sendable, CaseIterable { case atOnce, inSteps, byPiece }

    private let model: (any IdeaModel)?
    private let way: Way
    /// About as many words as Apple's model sorts well at once.
    private let most: Int

    public init(model: (any IdeaModel)?, way: Way = .inSteps, most: Int = 300) {
        (self.model, self.way, self.most) = (model, way, most)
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
        reading.people = sorter.cards(.person)
        reading.places = sorter.cards(.place)
        let times = await times(of: sorter, &reading)
        reading.scenes = sorter.ordered(times)
        reading.chapters = await chapters(of: reading)
        reading.gaps += sorter.gaps + reading.scenes.filter { $0.order == .unsure }.map { .init(piece: $0.pieces.min()!, kind: .order) }
        reading.matches = await matches(of: reading, known)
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
            var answer: IdeaAnswer
            switch way {
            case .atOnce: answer = try await ask(.everything(pieces))
            case .byPiece: answer = try await ask(.labels(pieces))
            case .inSteps:
                answer = try await ask(.peopleAndPlaces(pieces))
                answer.scenes = try await ask(.scenes(pieces)).scenes
            }
            sorter.add(answer, from: part)
            // Gaps are extra. Without them the cards are still good.
            if let gaps = try? await ask(.gaps(pieces)) { sorter.add(gaps: gaps.gaps, from: part) }
        } catch IdeaProblem.tooLong where part.count > 1 {
            let middle = (part.lowerBound + part.upperBound) / 2
            await sort(part.lowerBound..<middle, into: &sorter, &reading)
            await sort(middle..<part.upperBound, into: &sorter, &reading)
        } catch {
            reading.unread.append(.init(pieces: part, problem: error as? IdeaProblem ?? .failed))
        }
    }

    private func times(of sorter: Sorter, _ reading: inout IdeaReading) async -> [IdeaAnswer.Time] {
        if way != .inSteps { return sorter.times }
        guard sorter.scenes.count > 1 else { return [] }
        return (try? await ask(.order(sorter.scenes.map { sorter.words(of: $0.pieces) })).times)
            ?? sorter.scenes.map { _ in .init(.notSaid) }
    }

    /// Only with enough scenes, and only if every chapter gets at least two.
    private func chapters(of reading: IdeaReading) async -> [Range<Int>] {
        guard reading.scenes.count >= 6,
              let answer = try? await ask(.chapters(reading.scenes.map(reading.title))) else { return [] }
        let count = reading.scenes.count
        let starts = [0] + Set(answer.chapters.map { $0 - 1 }).filter { (1..<count).contains($0) }.sorted()
        let runs = zip(starts, starts.dropFirst() + [count]).map { $0..<$1 }
        return runs.count > 1 && runs.allSatisfy { $0.count > 1 } ? runs : []
    }

    /// A shared name is found by plain search. The model may add others, such as "his sister" for Ilse.
    private func matches(of reading: IdeaReading, _ known: [KnownCard]) async -> [IdeaReading.Match] {
        guard !known.isEmpty else { return [] }
        let new = reading.known
        guard !new.isEmpty else { return [] }
        func subject(_ index: Int) -> IdeaReading.Subject {
            if index < reading.people.count { return .person(index) }
            let index = index - reading.people.count
            return index < reading.places.count ? .place(index) : .scene(index - reading.places.count)
        }
        func line(_ card: KnownCard) -> String { "\(card.kind.rawValue): \(card.title) (\(card.words.prefix(160)))" }
        var matches: [IdeaReading.Match] = []
        for (index, card) in new.enumerated() where card.kind != .scene {
            for (other, old) in known.enumerated() where old.kind == card.kind && Sorter.shareAName(card.title, old.title) {
                matches.append(.init(new: subject(index), known: other, sharesWords: true))
            }
        }
        let pairs = (try? await ask(.same(new: new.map(line), known: known.map(line))).pairs) ?? []
        for pair in pairs where new.indices.contains(pair.new - 1) && known.indices.contains(pair.known - 1) {
            let (one, two) = (pair.new - 1, pair.known - 1)
            guard new[one].kind == known[two].kind, !matches.contains(where: { $0.new == subject(one) }) else { continue }
            matches.append(.init(new: subject(one), known: two, sharesWords: false))
        }
        return matches
    }

    private func ask(_ question: IdeaQuestion) async throws -> IdeaAnswer {
        guard let model else { throw IdeaProblem.noModel }
        return try await model.answer(question)
    }
}
