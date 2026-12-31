import AppKit

/// Many things that move together. Each frame is put together from pictures that only slide:
/// the ground with the threads that stay, the threads that move along, the things that stay, and the things that move.
/// Only threads between one that moves and one that stays are drawn every time.
@MainActor
final class Flock {
    /// So few are quicker to draw than to put together, and what lies on top of what stays exact.
    static let few = 24

    private let ground = Picture(), threads = Picture(), things = Picture(), moving = Picture()
    private var ids: Set<BoardID> = []
    private var expected: Set<BoardID> = []
    private var isPrepared = false

    func forget() {
        [ground, threads, things, moving].forEach { $0.forget() }
        isPrepared = false
    }

    func expect(_ ids: Set<BoardID>) {
        expected = ids.count > Self.few ? ids : []
        if expected != self.ids { isPrepared = false }
        if expected.isEmpty { [ground, threads, things, moving].forEach { $0.giveBack() } }
    }

    var isWaiting: Bool { !expected.isEmpty && !isPrepared }

    /// Draws a little of what a drag would need.
    func prepare(_ camera: Camera, _ sheet: Sheet, _ painter: Painter, within time: Duration) {
        take(expected)
        isPrepared = fill(.zero, camera, sheet, painter, within: time)
    }

    private func take(_ new: Set<BoardID>) {
        guard ids != new else { return }
        ids = new
        forget()
    }

    /// The whole frame, as if everything had been drawn anew.
    func compose(_ ids: Set<BoardID>, _ by: CGVector, _ camera: Camera, _ sheet: Sheet, _ painter: Painter, onto stage: Picture) {
        take(ids)
        isPrepared = fill(by, camera, sheet, painter, within: nil)
        stage.prepare(camera, sheet)
        stage.copy(ground)
        stage.lay(threads)
        painter.crossing(ids, camera, sheet, into: stage)
        stage.lay(things)
        stage.lay(moving)
    }

    private func fill(_ by: CGVector, _ camera: Camera, _ sheet: Sheet, _ painter: Painter, within time: Duration?) -> Bool {
        // What moves was drawn where it was. Seen from there, the view went the other way.
        var back = camera
        back.viewport.center.x -= by.dx
        back.viewport.center.y -= by.dy
        back = Picture.onWholePixels(back, sheet.screen)
        let pictures: [(Picture, Painter.Layer, Camera)] = [
            (ground, .groundWithout(ids), camera), (threads, .threadsWithin(ids), back), (things, .thingsWithout(ids), camera), (moving, .things(ids), back),
        ]
        for (picture, layer, place) in pictures {
            picture.move(to: place, sheet)
            // Everything is where it is seen now already, so what is missing is drawn for the view as it is.
            guard picture.fill(within: time, { painter.paint($0, camera, sheet, into: $1, layer) }) else { return false }
        }
        return true
    }
}
