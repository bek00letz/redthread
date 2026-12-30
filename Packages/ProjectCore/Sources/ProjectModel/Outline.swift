import Foundation

/// A section's place in the project. A part holds its chapters as children.
public struct OutlineNode: Hashable, Sendable {
    public var section: SectionID
    public var children: [OutlineNode]
    public var extras: JSONObject

    public init(_ section: SectionID, children: [OutlineNode] = [], extras: JSONObject = JSONObject()) {
        self.section = section
        self.children = children
        self.extras = extras
    }

    package var all: [SectionID] { [section] + children.flatMap(\.all) }
}

public enum OutlineZone: String, CaseIterable, Hashable, Sendable {
    case front, body, back
    /// Holds what has no home yet, and what was taken out. Never exported.
    case unplaced
}

public struct Outline: Hashable, Sendable {
    package var zones: [OutlineZone: [OutlineNode]]
    public var extras: JSONObject

    public init() {
        zones = [:]
        extras = JSONObject()
    }

    public package(set) subscript(zone: OutlineZone) -> [OutlineNode] {
        get { zones[zone] ?? [] }
        // An empty zone and a missing one are the same thing.
        set { zones[zone] = newValue.isEmpty ? nil : newValue }
    }

    /// Every section, in reading order.
    public var all: [SectionID] { OutlineZone.allCases.flatMap { self[$0].flatMap(\.all) } }

    /// Every section of one zone, in reading order.
    public func sections(in zone: OutlineZone) -> [SectionID] { self[zone].flatMap(\.all) }

    /// The zone a section is in, however deep.
    public func zone(of id: SectionID) -> OutlineZone? {
        OutlineZone.allCases.first { sections(in: $0).contains(id) }
    }

    /// Changes the list of siblings that holds a section. The closure gets the list and the section's index in it.
    package mutating func changeSiblings(of id: SectionID, _ change: (inout [OutlineNode], Int) -> Void) -> Bool {
        for zone in OutlineZone.allCases {
            var nodes = self[zone]
            if Self.change(id, in: &nodes, change) {
                self[zone] = nodes
                return true
            }
        }
        return false
    }

    private static func change(
        _ id: SectionID, in nodes: inout [OutlineNode], _ change: (inout [OutlineNode], Int) -> Void
    ) -> Bool {
        if let index = nodes.firstIndex(where: { $0.section == id }) {
            change(&nodes, index)
            return true
        }
        for index in nodes.indices where Self.change(id, in: &nodes[index].children, change) { return true }
        return false
    }

    public func parent(of id: SectionID) -> SectionID? {
        func search(_ nodes: [OutlineNode], _ parent: SectionID?) -> SectionID?? {
            for node in nodes {
                if node.section == id { return .some(parent) }
                if let found = search(node.children, node.section) { return found }
            }
            return nil
        }
        for zone in OutlineZone.allCases {
            if let found = search(self[zone], nil) { return found }
        }
        return nil
    }

    public func node(_ id: SectionID) -> OutlineNode? {
        func search(_ nodes: [OutlineNode]) -> OutlineNode? {
            for node in nodes {
                if node.section == id { return node }
                if let found = search(node.children) { return found }
            }
            return nil
        }
        for zone in OutlineZone.allCases {
            if let found = search(self[zone]) { return found }
        }
        return nil
    }
}

extension OutlineNode: Storable {
    public init(json: JSON, place: String) throws {
        var fields = try FieldReader(json, place: place)
        section = try fields.requiredIdentity("section")
        children = try fields.list("children")
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        fields.set("section", section)
        fields.set("children", children)
        return fields.finish(extras)
    }
}

extension Outline: Storable {
    public init(json: JSON, place: String) throws {
        self.init()
        var fields = try FieldReader(json, place: place)
        for zone in OutlineZone.allCases {
            self[zone] = try fields.list(ExactString(zone.rawValue))
        }
        extras = fields.rest
    }

    public var json: JSON {
        var fields = FieldWriter()
        for zone in OutlineZone.allCases { fields.set(ExactString(zone.rawValue), self[zone]) }
        return fields.finish(extras)
    }
}
