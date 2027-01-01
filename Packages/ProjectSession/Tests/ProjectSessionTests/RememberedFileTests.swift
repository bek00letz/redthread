import Foundation
import ProjectModel
import Testing
@testable import ProjectSession

@Suite("What the app remembers, across versions of the app")
struct RememberedFileTests {
    private static func memory() -> WindowMemory {
        var memory = WindowMemory()
        let spot = WritingPlace.Spot(block: BlockID(UUID()), offset: 7)
        memory.place = WritingPlace(section: SectionID(UUID()), caret: spot, selected: 3, top: spot, topDistance: 4.5)
        memory.second = memory.place.map { SecondPage(place: $0, isOnTheLeft: true, isClosed: true) }
        memory.leftShare = 0.4
        memory.pinboard = PinboardPlace(x: -120.5, y: 80, zoom: 1.5)
        memory.people = PinboardPlace(x: 3, y: 4, zoom: 0.5)
        memory.scenes = PinboardPlace(x: 5, y: 6, zoom: 0.5)
        memory.board = "scenes"
        memory.storylines = PinboardPlace(x: 7, y: 8, zoom: 0.5)
        memory.stood = [StoodAt(person: UUID(), name: "Mara", relative: "mother", x: 1, y: 2, isStranger: true)]
        memory.folding.choose(.section(SectionID(UUID())), isOpen: false)
        memory.isInspectorOpen = true
        memory.recent = [WorkedOn(section: "s", scene: "c", spot: spot, day: "2031-04-02")]
        memory.absencePutAway = "2031-04-02"
        return memory
    }

    private static func entry() -> LibraryEntry {
        LibraryEntry(
            project: "p", bookmark: Data([1]), path: "/x", movedFrom: "/y", opened: .now,
            details: .init(title: "t", author: "a", form: "novel", words: 3, changed: .now, sections: ["x": "y"], stamp: "s"),
            place: "x", noted: "s", isChangedElsewhere: true
        )
    }

    /// Every field, on its own, as an older version that did not know it would have left it out.
    private func check<Value: Remembered & Hashable>(_ value: Value) throws {
        let desk = try Desk(), url = desk.url.appending(path: "memory.json")
        func object(_ json: Any?) -> [String: Any] { json as? [String: Any] ?? [:] }
        let full = object(try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)))

        func paths(_ object: [String: Any], _ start: [String]) -> [[String]] {
            object.flatMap { key, value in [start + [key]] + paths(value as? [String: Any] ?? [:], start + [key]) }
        }
        func changing(_ object: [String: Any], _ path: ArraySlice<String>, _ change: (inout [String: Any], String) -> Void) -> [String: Any] {
            var object = object
            guard let key = path.first else { return object }
            if path.count == 1 { change(&object, key) } else {
                object[key] = changing(object[key] as? [String: Any] ?? [:], path.dropFirst(), change)
            }
            return object
        }
        func read(_ object: [String: Any]) throws -> [String: Any] {
            try JSONSerialization.data(withJSONObject: object).write(to: url)
            let value: Value = try #require(RememberedFile.read(from: url), "\(object)")
            return try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any] ?? [:]
        }
        func leaves(_ object: [String: Any]) -> [String: String] {
            Dictionary(uniqueKeysWithValues: paths(object, []).compactMap { path in
                var value: Any? = object
                for key in path { value = (value as? [String: Any])?[key] }
                if value is [String: Any] { return nil }
                // A set has no order.
                let text = (value as? [String]).map { "\($0.sorted())" } ?? "\(value ?? "")"
                return (path.joined(separator: "."), text)
            })
        }
        for path in paths(full, []) {
            let name = path.joined(separator: ".")
            for broken in [changing(full, path[...]) { $0[$1] = nil }, path.count == 1 ? changing(full, path[...]) { $0[$1] = ["?": [1]] } : full] {
                let result = leaves(try read(broken))
                for (key, text) in leaves(full) where key != name && !key.hasPrefix(name + ".") {
                    #expect(result[key] == text, "Without \(name), \(key) is lost")
                }
            }
        }

        // From a newer version: unknown fields at every level are there after this version has written.
        var newer = full
        for part in [""] + Value.usualParts.keys {
            newer = changing(newer, (part.split(separator: ".").map(String.init) + ["later"])[...]) { $0[$1] = ["kept": 1] }
        }
        try JSONSerialization.data(withJSONObject: newer).write(to: url)
        try RememberedFile.write(value, to: url)
        let written = object(try JSONSerialization.jsonObject(with: Data(contentsOf: url)))
        #expect(leaves(written) == leaves(newer))
        // What was taken away does not come back because of them.
        try RememberedFile.write(Value.usual, to: url)
        #expect(RememberedFile.read(from: url) == Value.usual)
        #expect(object(try JSONSerialization.jsonObject(with: Data(contentsOf: url)))["later"] != nil)
    }

    @Test("A field that is missing, or makes no sense, costs only itself, and unknown ones are kept")
    func everyField() throws {
        try check(Self.memory())
        try check(Self.entry())
        let desk = try Desk(), url = desk.url.appending(path: "memory.json")
        #expect(RememberedFile.read(WindowMemory.self, from: url) == nil)
        try Data("not json".utf8).write(to: url)
        #expect(RememberedFile.read(WindowMemory.self, from: url) == nil)
        try RememberedFile.write(Self.memory(), to: url)
        #expect(RememberedFile.read(WindowMemory.self, from: url) != nil)
    }
}
