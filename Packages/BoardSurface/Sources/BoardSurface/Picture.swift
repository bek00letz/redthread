import Accelerate
import AppKit

/// What a picture is drawn for: how sharp the screen is, and its colours.
struct Sheet: Equatable {
    var screen: CGFloat
    var space: CGColorSpace
}

/// A picture of the board as large as the view, in the pixels of the screen, that knows what it shows and what is missing.
@MainActor
final class Picture {
    private(set) var context: CGContext?
    private(set) var camera: Camera?
    private var pixels: Pixels?
    private var sheet: Sheet?
    /// Parts of the view that aren't drawn yet.
    private var missing: [CGRect] = []
    /// Parts of the board that changed since, for whoever draws them later.
    var stale: [CGRect] = []
    /// Drawn once. Parts of it may be out of date.
    var isUsable = false

    func forget() { (camera, stale, isUsable) = (nil, [], false) }

    /// Its memory too. A large window takes 20 MB for each picture.
    func giveBack() {
        forget()
        (context, pixels, sheet) = (nil, nil, nil)
    }

    // MARK: Where it is

    /// Where the top left corner is, counted in pixels from the middle of the board.
    private static func corner(_ camera: Camera, _ screen: CGFloat) -> CGPoint {
        CGPoint(
            x: (camera.viewport.center.x * camera.zoom - camera.size.width / 2) * screen,
            y: (camera.viewport.center.y * camera.zoom - camera.size.height / 2) * screen
        )
    }

    /// The same view, not more than half a pixel away, so a picture can move without being drawn again.
    static func onWholePixels(_ camera: Camera, _ screen: CGFloat) -> Camera {
        var camera = camera
        let corner = corner(camera, screen)
        camera.viewport.center.x = (corner.x.rounded() / screen + camera.size.width / 2) / camera.zoom
        camera.viewport.center.y = (corner.y.rounded() / screen + camera.size.height / 2) / camera.zoom
        return camera
    }

    /// Memory of the right size, with anything in it.
    /// - Returns: whether it is still the same.
    @discardableResult
    func prepare(_ camera: Camera, _ new: Sheet) -> Bool {
        let width = Int((camera.size.width * new.screen).rounded(.up)), height = Int((camera.size.height * new.screen).rounded(.up))
        let isSame = context?.width == width && context?.height == height && sheet == new
        (self.camera, sheet) = (camera, new)
        if isSame { return true }
        let row = (width * 4 + 63) / 64 * 64, memory = Pixels(count: row * height)
        pixels = memory
        context = CGContext.forScreen(width, height, new.space, memory.start, row)
        return false
    }

    /// Moves what is there to where it is seen now. What came into sight is missing.
    func move(to new: Camera, _ sheet: Sheet) {
        let old = camera, all = CGRect(origin: .zero, size: new.size)
        guard prepare(new, sheet), let old, old.size == new.size, old.zoom == new.zoom, let context, let pixels else { return missing = [all] }
        let from = Self.corner(old, sheet.screen), to = Self.corner(new, sheet.screen), width = context.width, height = context.height
        let wayX = (to.x - from.x).rounded(), wayY = (to.y - from.y).rounded()
        guard abs(wayX) < CGFloat(width), abs(wayY) < CGFloat(height) else { return missing = [all] }
        let x = Int(wayX), y = Int(wayY)
        guard x != 0 || y != 0 else { return }
        let bytes = pixels.start, row = context.bytesPerRow, length = (width - abs(x)) * 4
        // From the end that is written over first.
        for step in 0..<(height - abs(y)) {
            let target = y >= 0 ? step : height - 1 - step
            memmove(bytes + target * row + max(-x, 0) * 4, bytes + (target + y) * row + max(x, 0) * 4, length)
        }
        missing = missing.map { $0.offsetBy(dx: -wayX / sheet.screen, dy: -wayY / sheet.screen).intersection(all) }.filter { !$0.isEmpty }
        let size = CGSize(width: CGFloat(width) / sheet.screen, height: CGFloat(height) / sheet.screen)
        let across = CGFloat(abs(x)) / sheet.screen, down = CGFloat(abs(y)) / sheet.screen
        if x != 0 { missing.append(CGRect(x: x > 0 ? size.width - across : 0, y: 0, width: across, height: size.height)) }
        if y != 0 { missing.append(CGRect(x: x < 0 ? across : 0, y: y > 0 ? size.height - down : 0, width: size.width - across, height: down)) }
    }

    // MARK: Drawing what is missing

    func askForAll() { if let camera { missing = [CGRect(origin: .zero, size: camera.size)] } }

    /// - Parameter parts: of the view.
    func ask(for parts: [CGRect]) {
        guard let camera else { return }
        let all = CGRect(origin: .zero, size: camera.size)
        missing += parts.map { $0.integral.intersection(all) }.filter { !$0.isEmpty }
    }

    /// - Parameter time: how long it may take, or nil to do all of it now.
    /// - Returns: whether nothing is missing any more.
    @discardableResult
    func fill(within time: Duration?, _ paint: (CGRect, CGContext) -> Void) -> Bool {
        guard let context, let camera, let sheet else { return false }
        let all = CGRect(origin: .zero, size: camera.size), start = ContinuousClock.now
        // Half done work is in small parts already.
        if time == nil || missing.count > 60 { missing = Self.joined(missing, in: all) }
        guard !missing.isEmpty else { return true }
        context.saveGState()
        context.scaleBy(x: sheet.screen, y: sheet.screen)
        let before = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        // Small enough that one never takes much longer than there is.
        let most = CGSize(width: (all.width / 6).rounded(.up), height: (all.height / 6).rounded(.up))
        while let part = missing.popLast() {
            if time != nil, part.width > most.width * 1.5 {
                let (left, right) = part.divided(atDistance: (part.width / 2).rounded(), from: .minXEdge)
                missing += [right, left]
            } else if time != nil, part.height > most.height * 1.5 {
                let (top, bottom) = part.divided(atDistance: (part.height / 2).rounded(), from: .minYEdge)
                missing += [bottom, top]
            } else {
                paint(part, context)
                if let time, start.duration(to: .now) > time { break }
            }
        }
        NSGraphicsContext.current = before
        context.restoreGState()
        return missing.isEmpty
    }

    /// Parts that share most of their room are drawn as one, and too many as everything. Each is drawn by itself, because
    /// cutting out a plain rectangle is far quicker than cutting out several at once.
    static func joined(_ parts: [CGRect], in all: CGRect) -> [CGRect] {
        func size(_ rect: CGRect) -> CGFloat { rect.width * rect.height }
        guard parts.count <= 200 else { return [all] }
        var result: [CGRect] = []
        for part in parts {
            var part = part
            while let index = result.firstIndex(where: { size($0.union(part)) <= (size($0) + size(part)) * 1.1 }) { part = part.union(result.remove(at: index)) }
            result.append(part)
        }
        return result.count > 60 || result.reduce(0) { $0 + size($1) } > size(all) ? [all] : result
    }

    // MARK: Putting pictures together

    private var buffer: vImage_Buffer? {
        guard let context, let pixels else { return nil }
        return vImage_Buffer(data: pixels.start, height: vImagePixelCount(context.height), width: vImagePixelCount(context.width), rowBytes: context.bytesPerRow)
    }

    /// The same picture.
    func copy(_ other: Picture) {
        guard let pixels, let from = other.pixels, pixels.count == from.count else { return }
        memcpy(pixels.start, from.start, pixels.count)
    }

    /// On top of what is here, which shows through where the other is empty.
    func lay(_ other: Picture) {
        guard var from = other.buffer, var to = buffer, from.height == to.height, from.width == to.width else { return }
        var under = to
        vImagePremultipliedAlphaBlend_BGRA8888(&from, &under, &to, vImage_Flags(kvImageNoFlags))
    }

    /// Where it belongs for another zoom, and nothing around it. Several bands at once, because a frame has no time for one
    /// after the other.
    /// - Parameter strength: less than 1 lets what is here show through.
    func lay(_ other: Picture, scaledTo camera: Camera, strength: CGFloat = 1) {
        if strength < 1, other.camera == camera, var from = other.buffer, var to = buffer, from.height == to.height, from.width == to.width {
            // Nothing to scale, which is far quicker.
            var under = to
            vImagePremultipliedConstAlphaBlend_ARGB8888(&from, UInt8((strength * 255).rounded()), &under, &to, vImage_Flags(kvImageNoFlags))
            return
        }
        guard let image = other.image, let pixels, let context, let old = other.camera, let sheet else { return }
        let scale = camera.zoom / old.zoom, there = camera.toView(old.visible)
        // In pixels. Those at the edge that it covers for the most part belong to it.
        let place = CGRect(
            x: there.minX * sheet.screen, y: there.minY * sheet.screen, width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale
        )
        let left = max(Int(place.minX.rounded()), 0), right = min(Int(place.maxX.rounded()), context.width)
        let top = max(Int(place.minY.rounded()), 0), bottom = min(Int(place.maxY.rounded()), context.height)
        guard right > left, bottom > top else { return }
        let count = min(12, bottom - top), row = context.bytesPerRow, width = context.width
        let work = Band.Work(memory: pixels.start, space: sheet.space)
        DispatchQueue.concurrentPerform(iterations: count) { number in
            let start = top + (bottom - top) * number / count, end = top + (bottom - top) * (number + 1) / count
            guard let band = CGContext.forScreen(width, end - start, work.space, work.memory + start * row, row) else { return }
            band.clip(to: CGRect(x: left, y: 0, width: right - left, height: end - start))
            band.interpolationQuality = scale == 1 ? .none : .low
            if strength < 1 { band.setAlpha(strength) } else { band.setBlendMode(.copy) }
            band.drawUpright(image, in: place.offsetBy(dx: 0, dy: -CGFloat(start)))
        }
    }

    private enum Band {
        /// Every band writes to rows of its own.
        struct Work: @unchecked Sendable { let memory: UnsafeMutableRawPointer, space: CGColorSpace }
    }

    func show(in view: CGContext) {
        guard let image, let sheet else { return }
        view.saveGState()
        view.interpolationQuality = .none
        // There is nothing to see through it.
        view.setBlendMode(.copy)
        view.drawUpright(image, in: CGRect(x: 0, y: 0, width: CGFloat(image.width) / sheet.screen, height: CGFloat(image.height) / sheet.screen))
        view.restoreGState()
    }

    /// Shows the pixels themselves and not a copy, which would cost more than everything else in a frame. So it is only
    /// good until something is drawn again.
    var image: CGImage? {
        guard let context, let pixels, let space = context.colorSpace else { return nil }
        let owner = Unmanaged.passRetained(pixels)
        guard let provider = CGDataProvider(dataInfo: owner.toOpaque(), data: pixels.start, size: pixels.count, releaseData: Pixels.letGo) else {
            owner.release()
            return nil
        }
        return CGImage(
            width: context.width, height: context.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: context.bytesPerRow, space: space,
            bitmapInfo: context.bitmapInfo, provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }
}

/// Memory that lives as long as anything shows it. It belongs to no thread, and nobody but its owner writes to it.
private final class Pixels: @unchecked Sendable {
    let start: UnsafeMutableRawPointer
    let count: Int

    /// The system lets go of a picture on a thread of its own, whenever it is done with it. A closure written inside `Picture`
    /// would belong to the main actor, and end the app there.
    static let letGo: CGDataProviderReleaseDataCallback = { owner, _, _ in
        owner.map { Unmanaged<Pixels>.fromOpaque($0).release() }
    }

    init(count: Int) {
        self.count = count
        start = .allocate(byteCount: count, alignment: 64)
        memset(start, 0, count)
    }

    deinit { start.deallocate() }
}
