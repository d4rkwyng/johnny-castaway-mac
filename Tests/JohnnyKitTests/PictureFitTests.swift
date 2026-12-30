import CoreGraphics
import Testing
@testable import JohnnyKit

@Suite struct PictureFitTests {
    @Test(arguments: [
        CGSize(width: 2853, height: 2007),  // iPhone Duo, open
        CGSize(width: 2034, height: 1398),  // iPhone Duo, folded
        CGSize(width: 2420, height: 1668),  // iPad Pro 11-inch (M5)
        CGSize(width: 2388, height: 1668),  // iPad Pro 11-inch, older
        CGSize(width: 2360, height: 1640),  // iPad Air 11-inch
    ])
    func fillsScreensThatAreAlmostTheRightShape(_ size: CGSize) {
        #expect(PictureFit.fills(size))
    }

    @Test(arguments: [
        CGSize(width: 2622, height: 1206),  // iPhone, landscape
        CGSize(width: 1206, height: 2622),  // iPhone, portrait
        CGSize(width: 2266, height: 1488),  // iPad mini
        CGSize(width: 1668, height: 2388),  // iPad, portrait
        CGSize(width: 2752, height: 2064),  // iPad Pro 13-inch: fits exactly
        CGSize.zero,
    ])
    func showsTheWholePictureOnOthers(_ size: CGSize) {
        #expect(!PictureFit.fills(size))
    }
}
