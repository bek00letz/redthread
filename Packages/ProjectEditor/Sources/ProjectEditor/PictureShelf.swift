import AppKit
import ImageIO
import ProjectFile
import ProjectModel

/// Pictures out of the book's file: those of the section on the page, or those on the pinboard. They are read and made small
/// away from the main thread, so neither opening nor typing waits for them.
/// `Name` is what tells one from another: a picture, or a page of a PDF.
@MainActor
public final class Shelf<Name: Hashable & Sendable> {
    public enum State {
        case loading
        /// The picture, not larger than anybody needs, and its size in points.
        case shown(NSImage, NSSize)
        case unreadable
        /// Taken out of the file for good, which is no mistake.
        case removed
    }

    public struct Loaded: @unchecked Sendable {
        let image: CGImage
        public let size: NSSize

        /// - Parameter size: in points.
        public init(_ image: CGImage, size: NSSize) { (self.image, self.size) = (image, size) }
    }

    /// Reads a picture and makes it small. Called away from the main thread.
    public typealias Loader = @Sendable (Name) -> Loaded?

    /// The files as they are now.
    var loader: () -> Loader
    /// Whether a picture was taken out of every version. Asked each time, because Undo can bring back its place.
    public var isRemoved: (Name) -> Bool = { _ in false }
    /// A picture is there, or can't be read.
    public var onArrival: (Name) -> Void = { _ in }

    private var states: [Name: State] = [:]
    /// Known sizes stay, so that a section opened again has the right room from the start.
    private var sizes: [Name: NSSize] = [:]

    public init(loader: @escaping () -> Loader) { self.loader = loader }

    public func size(of name: Name) -> NSSize? { sizes[name] }

    func isUnreadable(_ name: Name) -> Bool { if case .unreadable? = states[name] { true } else { false } }

    /// Whether there are only words to show in its place.
    func hasNothingToShow(_ name: Name) -> Bool { isRemoved(name) || isUnreadable(name) }

    /// What to show now. Asking for the first time starts reading.
    public func state(of name: Name) -> State {
        if isRemoved(name) {
            states[name] = nil
            return .removed
        }
        if let known = states[name] { return known }
        states[name] = .loading
        let load = loader()
        Task { [weak self] in
            let picture = await Task.detached(priority: .userInitiated) { load(name) }.value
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

    /// A picture that is there already. Asking for it starts nothing.
    public func picture(ifThere name: Name) -> NSImage? { if !isRemoved(name), case .shown(let image, _)? = states[name] { image } else { nil } }

    /// Lets go of all but these, and gives those that could not be read another chance.
    public func keep(_ names: Set<Name>) {
        states = states.filter { name, state in
            if case .unreadable = state { return false }
            return names.contains(name)
        }
    }

    /// A picture no larger than needed, the way up it is meant to be.
    /// - Parameter longestEdge: in pixels.
    public nonisolated static func picture(_ data: Data, longestEdge: Int) -> Loaded? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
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
        return Loaded(image, size: NSSize(width: (isTurned ? height : width) * scale, height: (isTurned ? width : height) * scale))
    }
}

typealias PictureShelf = Shelf<AssetName>

extension Shelf<AssetName> {
    /// Reads the bytes of a picture. Called away from the main thread.
    typealias Reader = @Sendable (AssetName) throws -> Data

    /// For the page. Its pictures are larger than the widest column on the sharpest screen.
    convenience init(_ reader: @escaping () -> Reader) {
        self.init { Self.loading(reader()) }
    }

    func read(with reader: @escaping () -> Reader) { loader = { Self.loading(reader()) } }

    private static func loading(_ read: @escaping Reader) -> Loader {
        { name in (try? read(name)).flatMap { picture($0, longestEdge: 3000) } }
    }
}
