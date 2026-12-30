//
//  Johnny Castaway — puts the show's pictures on a view's layer, in the
//  chosen look. The Mac app, the screensaver and the iOS app each have one per
//  view.
//

import CastawayEngine
import CoreGraphics
import Metal
import QuartzCore

/// Use it from the main thread only.
public final class PictureScreen {
    private let host: CALayer
    private var picture: ShowPicture?
    private var colors: ScreenColors?
    private var painter: LookPainter?
    private var waitsForShaders = false

    /// The color space of the display, asked for every picture. Plain pictures
    /// in that space need no conversion on their way there.
    public var colorSpace: (() -> CGColorSpace?)?

    /// Pixels per point of the display, where the layer doesn't know it.
    public var scale: CGFloat?

    /// `host` is the layer of the view. Its contents belong to this screen.
    public init(host: CALayer) {
        self.host = host
        host.backgroundColor = CGColor(gray: 0, alpha: 1)
        host.contentsGravity = .resizeAspect // letterbox, never stretch
        host.magnificationFilter = .nearest // crisp pixels
    }

    /// Changes the picture at once, also during a pause.
    public var look = PictureLook.original {
        didSet { if look != oldValue { redraw() } }
    }

    /// Fills the view and cuts a little off, instead of leaving thin bars.
    public var fills = false {
        didSet {
            guard fills != oldValue else { return }
            host.contentsGravity = fills ? .resizeAspectFill : .resizeAspect
            layoutChanged()
        }
    }

    public func show(_ picture: ShowPicture) {
        self.picture = picture
        redraw()
    }

    /// Takes the picture away, for a message in its place.
    public func clear() {
        picture = nil
        painter?.layer.removeFromSuperlayer()
        host.contents = nil
    }

    /// Call this when the view has a new size or moved to another display.
    public func layoutChanged() {
        if look.needsMetal { redraw() }
    }

    public func redraw() {
        guard let picture else { return }
        if look.needsMetal, paint(picture) { return }
        painter?.layer.removeFromSuperlayer()
        painter = nil // It holds a lot of memory.
        // Without Metal, the edges stay as they are.
        host.contents = picture.cgImage(colors: colors(for: picture))
    }

    private func paint(_ picture: ShowPicture) -> Bool {
        guard LookShop.isReady else {
            // Until then the show goes on without the edges.
            if !waitsForShaders {
                waitsForShaders = true
                LookShop.prepare { [weak self] in
                    self?.waitsForShaders = false
                    self?.redraw()
                }
            }
            return false
        }
        if painter == nil { painter = LookPainter() }
        guard let painter, host.bounds.width >= 1, host.bounds.height >= 1 else { return false }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        painter.layer.frame = host.bounds
        painter.layer.contentsScale = scale ?? host.contentsScale
        guard painter.paint(picture, look: look, fills: fills) else { return painter.layer.superlayer != nil }
        if painter.layer.superlayer == nil {
            // Below the controls and messages, which are layers too.
            host.insertSublayer(painter.layer, at: 0)
            host.contents = nil
        }
        return true
    }

    private func colors(for picture: ShowPicture) -> ScreenColors {
        let space = colorSpace?()
        if let colors, colors.palette == picture.palette, colors.blendsDithering == look.blendsDithering,
           space == nil || colors.space == space { return colors }
        let new = ScreenColors(palette: picture.palette, space: space, blendsDithering: look.blendsDithering)
        colors = new
        return new
    }
}
