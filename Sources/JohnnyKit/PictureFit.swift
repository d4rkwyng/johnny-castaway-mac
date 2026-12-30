//
//  Johnny Castaway — decides how the 4:3 picture sits on a screen of
//  another shape.
//

import CastawayEngine
import CoreGraphics

public enum PictureFit {
    /// The most of the picture's height that may be cut off to fill a screen.
    static let largestCrop = 0.08

    /// Whether to fill the screen, which cuts a little sky and sea off, rather
    /// than leave a thin black bar on each side. Screens only slightly wider
    /// than the picture do that, such as iPhone Duo's inner one and 11-inch
    /// iPads. There, thin bars and the display's round corners look like a
    /// mistake.
    public static func fills(_ size: CGSize) -> Bool {
        guard size.width > 0, size.height > 0 else { return false }
        let shownHeight = size.height / size.width * CGFloat(ShowPicture.width) / CGFloat(ShowPicture.height)
        return shownHeight < 1 && shownHeight >= 1 - largestCrop
    }
}
