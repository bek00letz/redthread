import Foundation
import ProjectModel

/// What the author does on the pinboard. Every call is one undo, however many pins it moves, and nothing of it counts as
/// writing: the board is where things come in from outside, and no text of the book.
extension ProjectSession {
    /// - Parameter files: the pictures and PDFs that come along.
    @discardableResult
    public func addPin(
        _ content: Pin.Content, at place: PinPlace, size: PinSize? = nil, belongingTo subjects: [Subject] = [],
        bringing files: [AssetName: Data] = [:]
    ) throws -> PinID? {
        var new: PinID?
        try change("Pin", bringing: files) { project, ids in
            new = project.addPin(content, at: place, size: size, belongingTo: subjects, ids: &ids)
            return nil
        }
        return new
    }

    public func movePins(_ places: [PinID: PinPlace]) throws {
        try change(places.count == 1 ? "Move pin" : "Move pins") { project, _ in
            try project.movePins(places)
            return nil
        }
    }

    /// Another content, size or place, such as the words of a note or the page of a PDF that shows.
    public func updatePin(_ id: PinID, bringing files: [AssetName: Data] = [:], _ change: (inout Pin) -> Void) throws {
        try self.change("Change pin", bringing: files) { project, _ in
            try project.updatePin(id, change)
            return nil
        }
    }

    public func bringPinsToFront(_ pins: Set<PinID>) throws {
        try change("Bring to front") { project, _ in
            try project.bringPinsToFront(pins)
            return nil
        }
    }

    /// What is picked on the board goes together: the pins with their threads, and threads by themselves.
    public func takeOffBoard(_ pins: Set<PinID>, threads: Set<PinThreadID> = []) throws {
        let name = pins.isEmpty ? threads.count == 1 ? "Remove thread" : "Remove threads" : pins.count == 1 ? "Remove pin" : "Remove pins"
        try change(name) { project, _ in
            if !threads.isEmpty { try project.removeThreads(threads) }
            if !pins.isEmpty { try project.removePins(pins) }
            return nil
        }
    }

    @discardableResult
    public func tiePins(_ from: PinID, _ to: PinID) throws -> PinThreadID? {
        var thread: PinThreadID?
        try change("Tie thread") { project, ids in
            thread = try project.tiePins(from, to, ids: &ids)
            return nil
        }
        return thread
    }

    public func givePin(_ id: PinID, to subject: Subject) throws {
        try change("Belongs to") { project, _ in
            try project.givePin(id, to: subject)
            return nil
        }
    }

    public func takePin(_ id: PinID, from subject: Subject) throws {
        try change("No longer belongs to") { project, _ in
            try project.takePin(id, from: subject)
            return nil
        }
    }
}
