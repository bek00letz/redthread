import StoryReading
import StoryTime

/// In how many scenes somebody is, and with whom, as every board says it. Two boards side by side must not seem to contradict each
/// other, so there is one place that counts, and one that has the words.
public struct SharedScenes {
    private var scenes: [Who: Set<Int>] = [:]

    public init(_ all: [StoryScene]) {
        for (number, scene) in all.enumerated() {
            for one in scene.who { scenes[one, default: []].insert(number) }
        }
    }

    public func count(_ one: Who) -> Int { scenes[one]?.count ?? 0 }
    public func count(_ one: Who, with other: Who) -> Int { scenes[one].flatMap { mine in scenes[other].map { mine.intersection($0).count } } ?? 0 }

    /// "In 4 scenes". Nil for somebody who is in none.
    public func said(_ one: Who) -> String? { count(one) == 0 ? nil : "In \(Self.counted(count(one)))" }

    /// "2 scenes in common", or "Never together".
    public func said(_ one: Who, with other: Who) -> String {
        let common = count(one, with: other)
        return common == 0 ? "Never together" : "\(Self.counted(common)) in common"
    }

    public static func counted(_ count: Int) -> String { count == 1 ? "1 scene" : "\(count) scenes" }
}
