import AppKit
import ImageIO
import ProjectFile
import ProjectModel

/// The pictures of the section on the page. They are read and made small away from the main thread, so neither
/// opening nor typing waits for them.
@MainActor
final class PictureShelf {
    enum State {
        case loading
        /// The picture, not larger than any page needs, and its size in points.
        case shown(NSImage, NSSize)
        case unreadable
        /// Taken out of the file for good, which is no mistake.
        case removed
    }

    /// Reads the bytes of a picture. Called away from the main thread.
    typealias Reader = @Sendable (AssetName) throws -> Data

    /// The files as they are now.
    var reader: () -> Reader
    /// Whether a picture was taken out of every version. Asked each time, because Undo can bring back its place.
    var isRemoved: (AssetName) -> Bool = { _ in false }
    /// A picture is there, or can't be read.
    var onArrival: (AssetName) -> Void = { _ in }

    private var states: [AssetName: State] = [:]
    /// Known sizes stay, so that a section opened again has the right room from the start.
    private var sizes: [AssetName: NSSize] = [:]

    init(reader: @escaping () -> Reader) { self.reader = reader }

    func size(of name: AssetName) -> NSSize? { sizes[name] }

    func isUnreadable(_ name: AssetName) -> Bool { if case .unreadable? = states[name] { true } else { false } }

    /// Whether there are only words to show in its place.
    func hasNothingToShow(_ name: AssetName) -> Bool { isRemoved(name) || isUnreadable(name) }

    /// What to show now. Asking for the first time starts reading.
    func state(of name: AssetName) -> State {
        if isRemoved(name) {
            states[name] = nil
            return .removed
        }
        if let known = states[name] { return known }
        states[name] = .loading
        let read = reader()
        Task { [weak self] in
            let picture = await Self.load(name, read)
            guard let self, self.states[name] != nil else { return }
            if let picture {
                self.sizes[name] = picture.size
                self.states[name] = .shown(NSImage(cgImage: picture.image, size: picture.size), picture.size)
            } else {
                self.states[name] = .unreadable
            }
            self.onArrival(name)
        }
        return .loading
    }

    /// Lets go of all but these, and gives those that could not be read another chance.
    func keep(_ names: Set<AssetName>) {
        states = states.filter { name, state in
            if case .unreadable = state { return false }
            return names.contains(name)
        }
    }

    private struct Loaded: @unchecked Sendable {
        var image: CGImage
        var size: NSSize
    }

    /// Larger than the widest column on the sharpest screen.
    private nonisolated static let longestEdge = 3000

    private nonisolated static func load(_ name: AssetName, _ read: @escaping Reader) async -> Loaded? {
        await Task.detached(priority: .userInitiated) {
            guard let data = try? read(name), let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = facts[kCGImagePropertyPixelWidth] as? Double, let height = facts[kCGImagePropertyPixelHeight] as? Double,
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: longestEdge, kCGImageSourceShouldCacheImmediately: true,
                  ] as CFDictionary)
            else { return nil }
            // Orientations from 5 on lie on their side.
            let isTurned = (facts[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
            let density = facts[kCGImagePropertyDPIWidth] as? Double ?? 72, scale = density > 72 ? 72 / density : 1
            let size = NSSize(width: (isTurned ? height : width) * scale, height: (isTurned ? width : height) * scale)
            return Loaded(image: image, size: size)
        }.value
    }
}
