import ProjectModel
import StoryReading

extension ThroughTheBook {
    /// The last few up to where the author is working, because that is what they go on from. Before the first one they are in, the first few.
    func latest(_ count: Int, at point: SectionID?, in order: StoryOrder) -> ArraySlice<Stop> {
        let placed = stops.prefix { !$0.scene.isLoose }
        guard !placed.isEmpty else { return stops.suffix(count) }
        let end = placed.lastIndex { !order.isAfter($0.scene.section, point) }.map { $0 + 1 } ?? 0
        return placed[max(0, end - count)..<min(placed.count, max(end, count))]
    }
}
