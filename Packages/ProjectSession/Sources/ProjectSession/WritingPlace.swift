import Foundation
import ProjectFile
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

    /// The same place with nothing selected, so that the next letter replaces nothing. The caret stands where the selection
    /// ended.
    public func caretAlone(in project: Project) -> WritingPlace {
        var place = self
        place.selected = 0
        if selected > 0, let section = SectionID(section).flatMap({ project.sections[$0] }), let start = section.position(of: caret) {
            place.caret = section.spot(at: min(start + selected, max(start, section.length - 1)))
        }
        return place
    }
}

extension Range<Int> {
    /// Where these characters are after others were replaced, or nil if they were among them.
    /// - Parameter growth: how many more there are now.
    public func moved(byReplacing old: Range<Int>, growth: Int) -> Range<Int>? {
        if lowerBound >= old.upperBound { return (lowerBound + growth)..<(upperBound + growth) }
        return upperBound > old.lowerBound ? nil : self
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

/// The other one of two pages side by side, which is not the one the author writes in.
public struct SecondPage: Codable, Hashable, Sendable {
    public var place: WritingPlace
    /// It stands to the left of the page the author writes in.
    public var isOnTheLeft: Bool
    /// The author closed it. Opening a second page brings this one back.
    public var isClosed: Bool

    public init(place: WritingPlace, isOnTheLeft: Bool = false, isClosed: Bool = false) {
        self.place = place
        self.isOnTheLeft = isOnTheLeft
        self.isClosed = isClosed
    }
}

/// The middle of what was in sight on the pinboard, in points of the board, and how close.
public struct PinboardPlace: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var zoom: Double

    public init(x: Double, y: Double, zoom: Double) { (self.x, self.y, self.zoom) = (x, y, zoom) }
}

/// Where somebody stood on a board that draws itself, when the author last looked at it. The author didn't put them there, so it
/// is no part of the book.
public struct StoodAt: Codable, Hashable, Sendable {
    public var person: UUID
    /// What they are called, because somebody the book doesn't have yet is found by it after the text has changed.
    public var name: String
    /// "mother", for somebody who is only known as this person's.
    public var relative: String?
    public var x: Double
    public var y: Double
    /// Among those who had to do with nobody. Once they do, they go there.
    public var isStranger: Bool

    public init(person: UUID, name: String, relative: String?, x: Double, y: Double, isStranger: Bool = false) {
        (self.person, self.name, self.relative, self.x, self.y, self.isStranger) = (person, name, relative, x, y, isStranger)
    }
}

/// What the window remembers about a project between launches.
public struct WindowMemory: Codable, Hashable, Sendable {
    /// On the page the author writes in.
    public var place: WritingPlace?
    /// The page beside it. Nil if there never was one.
    public var second: SecondPage?
    /// How much of the room for two pages the left one has.
    public var leftShare = 0.5
    /// What the author opened and closed in the sidebar.
    public var folding = Folding()
    /// The author opened their note in the panel on the right. It is closed at first.
    public var isInspectorOpen = false
    /// Where the author last looked on the pinboard. Nil until they have moved.
    public var pinboard: PinboardPlace?
    /// The same on the board of people, and where everybody stood whom the author didn't move.
    public var people: PinboardPlace?
    public var stood: [StoodAt] = []
    /// Where the author last looked on the board of scenes, and which of the boards they had open.
    public var scenes: PinboardPlace?
    public var board = ""
    /// The same on the board of storylines.
    public var storylines: PinboardPlace?
    /// What the author was asked lately when they wanted to be asked something, the last one at the end. Only so that it isn't
    /// the same again: nobody counts them.
    public private(set) var asked: [String] = []
    /// The scenes worked on lately, newest first.
    public internal(set) var recent: [WorkedOn] = []
    /// The author sent away the line about a long absence, which began on this day.
    var absencePutAway = ""
    /// The last state of the file of which this Mac had read everything (`ProjectPackage.wholeState`).
    var wholeState = ""
    /// Parts of the project that the author stopped waiting for (`ProjectPackage.keepWhatIsHere`).
    var passedOver: [PassedOver] = []
    /// What landed on one of them since (`ProjectPackage.landed`).
    var landed: [PassedOver] = []
    /// Pictures the author removed for good, while something may still come that shows them (`ProjectPackage.takeRemovals`).
    var removed: [Removed] = []

    struct PassedOver: Codable, Hashable, Sendable {
        /// The address of the project's file. A copy of the project can be in another state.
        var file: String
        var path: String
        /// The fingerprint of the one that was to come, or that landed.
        var expected: String
        /// The fingerprint of what this Mac wrote there last.
        var mine: String?
    }

    struct Removed: Codable, Hashable, Sendable {
        /// The address of the project's file.
        var file: String
        /// The names of their files.
        var pictures: [String]
    }

    public init() {}

    public mutating func wasAsked(_ question: String) {
        asked = asked.filter { $0 != question }.suffix(199) + [question]
    }

    /// Tells a file that was just opened what the author decided about it, and what this Mac had read of it.
    /// - Parameter address: of the project's file.
    func decide(for package: inout ProjectPackage, at address: String?) {
        func here(_ all: [PassedOver]) -> [String: String] {
            Dictionary(all.filter { $0.file == address }.map { ($0.path, $0.expected) }) { _, new in new }
        }
        package.passOver(here(passedOver), landed: here(landed))
        package.settle(knowingWhole: wholeState)
    }

    /// Remembers that for the file.
    mutating func note(_ package: ProjectPackage, at address: String) {
        func new(_ all: [PassedOver], _ here: [String: String]) -> [PassedOver] {
            all.filter { $0.file != address } + here.sorted { $0.key < $1.key }.map {
                PassedOver(file: address, path: $0.key, expected: $0.value, mine: package.ownMark($0.key))
            }
        }
        passedOver = new(passedOver, package.passedOver)
        landed = new(landed, package.landed)
    }

    /// What this Mac wrote last in these parts, by its fingerprint.
    func lastMarks(at address: String) -> [String: String] {
        Dictionary((passedOver + landed).filter { $0.file == address }.compactMap { part in part.mine.map { (part.path, $0) } }) { _, new in new }
    }

    /// The Finder moved or renamed the file, and all of it is still so.
    mutating func move(from old: String, to new: String) {
        for index in passedOver.indices where passedOver[index].file == old { passedOver[index].file = new }
        for index in landed.indices where landed[index].file == old { landed[index].file = new }
        for index in removed.indices where removed[index].file == old { removed[index].file = new }
    }

    static func read(_ url: URL) -> WindowMemory? {
        RememberedFile.read(from: url)
    }

    func write(to url: URL) throws { try RememberedFile.write(self, to: url) }
}

extension WindowMemory: Remembered {
    static var usual: WindowMemory { WindowMemory() }

    // A new field in one of these needs nothing more here than its value in the initialiser.
    static var usualParts: [String: any Encodable] {
        let nowhere = WritingPlace.Spot(block: BlockID(UUID()), offset: 0)
        let place = WritingPlace(section: SectionID(UUID()), caret: nowhere)
        return ["place": place, "place.top": nowhere, "second": SecondPage(place: place), "second.place.top": nowhere, "pinboard": PinboardPlace(x: 0, y: 0, zoom: 1), "people": PinboardPlace(x: 0, y: 0, zoom: 1), "scenes": PinboardPlace(x: 0, y: 0, zoom: 1), "storylines": PinboardPlace(x: 0, y: 0, zoom: 1)]
    }
}
