import Foundation
import IdeaReader

/// How a reading compares with the marks.
public struct Score: Codable, Sendable {
    public struct Count: Codable, Sendable {
        public var found = 0, wrong = 0, missed = 0
        public static func + (one: Count, two: Count) -> Count {
            Count(found: one.found + two.found, wrong: one.wrong + two.wrong, missed: one.missed + two.missed)
        }
    }

    public var people = Count(), places = Count(), scenes = Count()
    /// Pairs of found scenes in the right order, out of all pairs of found scenes.
    public var pairsRight = 0, pairs = 0
    /// Pairs in the wrong order that were not shown as unsure. The kind that misleads.
    public var pairsWrongAndSure = 0
    public var leftOver = 0, pieces = 0
    public var notes: [String] = []

    public init(_ reading: IdeaReading, _ idea: PracticeIdea) {
        people = count(reading.people.map(reading.title), idea.people, idea, "person")
        places = count(reading.places.map(reading.title), idea.places, idea, "place")
        leftOver = reading.leftOver.count
        pieces = reading.told.pieces.count
        scoreScenes(reading, idea)
    }

    private mutating func count(_ titles: [String], _ marks: [[String]], _ idea: PracticeIdea, _ what: String) -> Count {
        var result = Count(), seen: Set<Int> = []
        for title in titles {
            if let mark = marks.firstIndex(where: { $0.contains { Self.same($0, title) } }) {
                if seen.insert(mark).inserted { result.found += 1 } else { result.wrong += 1; notes.append("\(what) twice: \(title)") }
            } else if !idea.optional.contains(where: { Self.same($0, title) }) {
                result.wrong += 1
                notes.append("wrong \(what): \(title)")
            }
        }
        for (index, mark) in marks.enumerated() where !seen.contains(index) {
            result.missed += 1
            notes.append("missed \(what): \(mark[0])")
        }
        return result
    }

    private mutating func scoreScenes(_ reading: IdeaReading, _ idea: PracticeIdea) {
        var stands: [Int: Int] = [:]
        let cores = idea.scenes.map { core in
            let place = reading.told.text.range(of: core)!
            return Set(reading.told.pieces.indices.filter { reading.told.pieces[$0].overlaps(place) })
        }
        for (position, scene) in reading.scenes.enumerated() {
            let held = cores.indices.filter { !cores[$0].isDisjoint(with: scene.pieces) && stands[$0] == nil }
            if let first = held.first { stands[first] = position } else {
                scenes.wrong += 1
                notes.append("extra scene: \(reading.title(scene))")
            }
        }
        scenes.found = stands.count
        for index in cores.indices where stands[index] == nil {
            scenes.missed += 1
            notes.append("missed scene: \(idea.scenes[index])")
        }
        let line = idea.order.filter { stands[$0] != nil }
        for (position, one) in line.enumerated() {
            for two in line[(position + 1)...] where !idea.unsure.contains(one) && !idea.unsure.contains(two) {
                pairs += 1
                if stands[one]! < stands[two]! { pairsRight += 1; continue }
                let isSure = reading.scenes[stands[one]!].order != .unsure && reading.scenes[stands[two]!].order != .unsure
                if isSure { pairsWrongAndSure += 1 }
                notes.append("wrong order\(isSure ? ", shown as sure" : ""): \(idea.scenes[one]) < \(idea.scenes[two])")
            }
        }
        for index in idea.unsure {
            if let place = stands[index], reading.scenes[place].order != .unsure { notes.append("should be unsure: \(idea.scenes[index])") }
        }
    }

    /// Capitals and a leading article make no difference to a title.
    static func same(_ one: String, _ two: String) -> Bool {
        func plain(_ text: String) -> [String] {
            var words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            if words.count > 1, ["a", "an", "the", "this", "un", "une", "la", "le", "l"].contains(words[0]) { words.removeFirst() }
            return words
        }
        return plain(one) == plain(two)
    }

    public static let heading = """
        | Idea | People: found, wrong, missed | Places | Scenes | Order right | Wrong but sure | Left over |
        |---|--:|--:|--:|--:|--:|--:|
        """
    public func row(_ name: String) -> String {
        func cell(_ count: Count) -> String { "\(count.found), \(count.wrong), \(count.missed)" }
        return "| \(name) | \(cell(people)) | \(cell(places)) | \(cell(scenes)) | \(pairsRight) of \(pairs) | \(pairsWrongAndSure) | \(leftOver) of \(pieces) |"
    }

    public static func total(_ scores: [Score]) -> Score? {
        guard var sum = scores.first else { return nil }
        for score in scores.dropFirst() {
            sum.people = sum.people + score.people
            sum.places = sum.places + score.places
            sum.scenes = sum.scenes + score.scenes
            sum.pairs += score.pairs
            sum.pairsRight += score.pairsRight
            sum.pairsWrongAndSure += score.pairsWrongAndSure
            sum.leftOver += score.leftOver
            sum.pieces += score.pieces
        }
        return sum
    }
}
