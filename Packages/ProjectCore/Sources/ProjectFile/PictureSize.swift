import CoreGraphics
import Foundation
import ImageIO

/// How large a picture is on paper, in points. Word files and printed pages go by the same rule.
public enum PictureSize {
    /// - Parameter facts: what ImageIO says about the picture. Nil if that is no size.
    public static func onPaper(_ facts: [CFString: Any]) -> CGSize? {
        var width = facts[kCGImagePropertyPixelWidth] as? Double ?? 0, height = facts[kCGImagePropertyPixelHeight] as? Double ?? 0
        guard width > 0, height > 0 else { return nil }
        // Values from 5 on mean the camera was held upright.
        if (facts[kCGImagePropertyOrientation] as? Int ?? 1) >= 5 { swap(&width, &height) }
        let stated = facts[kCGImagePropertyDPIWidth] as? Double ?? 0, density = (36...2400).contains(stated) ? stated : 144
        return CGSize(width: width * 72 / density, height: height * 72 / density)
    }
}
