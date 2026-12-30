import Foundation
import ProjectModel

/// Where the author was: the chapter, the caret, and the exact line at the top of the window.
/// It belongs to this Mac, not to the project, and may name things that are gone by now.
public struct WritingPlace: Codable, Hashable, Sendable {
    /// A character, named by its paragraph so that changes elsewhere do not move it.
    public struct Spot: Codable, Hashable, Sendable {
        public var block: String
        public var offset: Int

        public init(block: BlockID, offset: Int) {
            self.block = block.description
            self.offset = offset
        }
    }

    public var section: String
    public var caret: Spot
    /// How many characters are selected from the caret on.
    public var selected: Int
    /// The first line in view, and how far it was from the top edge.
    public var top: Spot?
    public var topDistance: Double

    public init(section: SectionID, caret: Spot, selected: Int = 0, top: Spot? = nil, topDistance: Double = 0) {
        self.section = section.description
        self.caret = caret
        self.selected = selected
        self.top = top
        self.topDistance = topDistance
    }
}

extension ProjectSection {
    /// The position a spot names, or nil if its paragraph is no longer in this section.
    public func position(of spot: WritingPlace.Spot) -> Int? {
        guard let id = BlockID(spot.block), let start = position(of: id), let block = block(id) else { return nil }
        return start + min(max(spot.offset, 0), block.length)
    }

    public func spot(at position: Int) -> WritingPlace.Spot {
        let place = location(at: position)
        return WritingPlace.Spot(block: place.block, offset: place.offset)
    }
}

/// What the window remembers about a project between launches.
public struct WindowMemory: Codable, Hashable, Sendable {
    public var place: WritingPlace?
    /// Parts and chapters the author folded in the sidebar.
    public var folded: Set<String> = []

    public init() {}

    static func read(_ url: URL) -> WindowMemory? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WindowMemory.self, from: data)
    }

    func write(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
