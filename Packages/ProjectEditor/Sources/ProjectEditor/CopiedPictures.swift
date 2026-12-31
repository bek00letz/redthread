import Foundation
import ProjectFile
import ProjectModel

/// Pictures that lie on the clipboard or are being dragged. Any app can read them there, so they lie there without their
/// hidden details. This app remembers how they were, so that a picture goes from one book to another as the author added it.
/// It remembers only what was copied last, and only until it quits. Then a picture arrives without the details.
@MainActor
public final class CopiedPictures {
    public static let shared = CopiedPictures()
    /// By what the picture is called without its details.
    private var originals: [AssetName: Data] = [:]

    /// Something else is copied.
    public func forget() { originals = [:] }

    /// A picture as it leaves the app. Nil for one nobody can say what is in.
    public func leaving(_ data: Data) -> OutgoingPicture? {
        guard let picture = OutgoingPicture(data) else { return nil }
        if picture.lostDetails, let name = AssetName(data: picture.data, fileExtension: picture.type) { originals[name] = data }
        return picture
    }

    /// How a picture was that comes back, if it is one of those.
    public func original(of data: Data) -> Data? {
        guard !originals.isEmpty, let type = PictureKind.of(data), let name = AssetName(data: data, fileExtension: type) else { return nil }
        return originals[name]
    }
}
