//
//  Johnny Castaway — draws the looks that need the graphics chip.
//

import CastawayEngine
import Metal
import QuartzCore

/// The compiled shaders, shared by all views.
final class LookShop {
    /// The first use compiles the shaders, which can take seconds.
    static let shared = LookShop()

    /// Whether `shared` answers at once. For the main thread, like `prepare`.
    private(set) static var isReady = false
    private static var waiting: [() -> Void] = []

    /// Compiles the shaders in the background, and then calls `then` on the
    /// main thread.
    static func prepare(then: @escaping () -> Void) {
        waiting.append(then)
        guard waiting.count == 1 else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            _ = shared
            DispatchQueue.main.async {
                isReady = true
                let calls = waiting
                waiting = []
                calls.forEach { $0() }
            }
        }
    }

    enum Pass: String, CaseIterable {
        case mmpx, scalefxMetric = "scalefx_metric", scalefxStrength = "scalefx_strength"
        case scalefxEdges = "scalefx_edges", scalefx
        case shrink, blurAcross = "blur_across", blurDown = "blur_down"
        case present, monitor

        var format: MTLPixelFormat {
            switch self {
            case .mmpx, .scalefx, .scalefxEdges: return .bgra8Unorm
            case .scalefxMetric, .scalefxStrength: return .rgba16Float
            case .shrink, .blurAcross, .blurDown, .present, .monitor: return .bgra8Unorm_srgb
            }
        }
    }

    let device: MTLDevice
    let queue: MTLCommandQueue
    let sampler: MTLSamplerState
    private let pipelines: [Pass: MTLRenderPipelineState]

    private init?() {
        guard let device = Self.pickDevice(), let queue = device.makeCommandQueue() else { return nil }
        let smooth = MTLSamplerDescriptor()
        smooth.minFilter = .linear
        smooth.magFilter = .linear
        guard let sampler = device.makeSamplerState(descriptor: smooth) else { return nil }
        do {
            let library = try device.makeLibrary(source: LookShaders.source, options: nil)
            var pipelines: [Pass: MTLRenderPipelineState] = [:]
            for pass in Pass.allCases {
                let plan = MTLRenderPipelineDescriptor()
                plan.vertexFunction = library.makeFunction(name: "cover")
                plan.fragmentFunction = library.makeFunction(name: pass.rawValue)
                plan.colorAttachments[0].pixelFormat = pass.format
                pipelines[pass] = try device.makeRenderPipelineState(descriptor: plan)
            }
            self.pipelines = pipelines
        } catch {
            NSLog("Johnny Castaway: no looks, because the shaders don't compile: %@", "\(error)")
            return nil
        }
        self.device = device
        self.queue = queue
        self.sampler = sampler
    }

    /// Macs with two graphics chips needn't wake the fast one for this.
    private static func pickDevice() -> MTLDevice? {
        #if os(macOS)
        if let small = MTLCopyAllDevices().first(where: { $0.isLowPower && !$0.isRemovable }) { return small }
        #endif
        return MTLCreateSystemDefaultDevice()
    }

    /// Draws one pass over the whole of `target`, or over `area` of it.
    func run(
        _ pass: Pass, from sources: [MTLTexture], to target: MTLTexture, in buffer: MTLCommandBuffer,
        frame: SIMD4<Float>? = nil, area: MTLScissorRect? = nil
    ) {
        let plan = MTLRenderPassDescriptor()
        plan.colorAttachments[0].texture = target
        plan.colorAttachments[0].loadAction = area == nil ? .dontCare : .clear
        plan.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        plan.colorAttachments[0].storeAction = .store
        guard let pipeline = pipelines[pass], let encoder = buffer.makeRenderCommandEncoder(descriptor: plan) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTextures(sources, range: 0..<sources.count)
        encoder.setFragmentSamplerState(sampler, index: 0)
        if var frame { encoder.setFragmentBytes(&frame, length: MemoryLayout<SIMD4<Float>>.size, index: 0) }
        if let area { encoder.setScissorRect(area) }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// A picture that passes can draw to and read.
    func makeTexture(_ width: Int, _ height: Int, _ format: MTLPixelFormat) -> MTLTexture? {
        let plan = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: width, height: height, mipmapped: false)
        plan.usage = [.renderTarget, .shaderRead, .pixelFormatView]
        plan.storageMode = .private
        return device.makeTexture(descriptor: plan)
    }

    func makeInput() -> MTLTexture? {
        let plan = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: ShowPicture.width, height: ShowPicture.height, mipmapped: false)
        plan.usage = [.shaderRead, .pixelFormatView]
        return device.makeTexture(descriptor: plan)
    }
}

/// Draws pictures into a layer of its own, one per view.
final class LookPainter {
    let layer = CAMetalLayer()
    private let shop: LookShop

    /// The picture as it comes. Taken in turns, because the graphics chip may
    /// still be reading the last one.
    private var inputs: [MTLTexture] = []
    private var turn = 0
    private let free = DispatchSemaphore(value: LookPainter.inputCount)
    private static let inputCount = 3

    /// What the passes draw, for the look they were made for.
    private var steps: [MTLTexture] = []
    private var stepsLook: PictureLook?

    init?() {
        guard let shop = LookShop.shared else { return nil }
        self.shop = shop
        inputs = (0..<Self.inputCount).compactMap { _ in shop.makeInput() }
        guard inputs.count == Self.inputCount else { return nil }
        layer.device = shop.device
        layer.pixelFormat = .bgra8Unorm_srgb
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.framebufferOnly = true
        layer.isOpaque = true
        // The picture then changes together with the size of the window.
        layer.presentsWithTransaction = true
    }

    /// Returns false if there was nothing to draw to.
    func paint(_ picture: ShowPicture, look: PictureLook, fills: Bool) -> Bool {
        let scale = layer.contentsScale
        let size = CGSize(width: (layer.bounds.width * scale).rounded(), height: (layer.bounds.height * scale).rounded())
        guard size.width >= 1, size.height >= 1 else { return false }
        if layer.drawableSize != size { layer.drawableSize = size }
        guard let drawable = layer.nextDrawable() else { return false }
        guard let buffer = draw(picture, look: look, fills: fills, to: drawable.texture) else { return false }
        buffer.commit()
        buffer.waitUntilScheduled()
        drawable.present()
        return true
    }

    /// Everything but showing it. The caller has to commit the buffer.
    func draw(_ picture: ShowPicture, look: PictureLook, fills: Bool, to target: MTLTexture) -> MTLCommandBuffer? {
        if stepsLook != look {
            steps = makeSteps(for: look)
            stepsLook = look
        }
        guard !steps.isEmpty, let buffer = shop.queue.makeCommandBuffer() else { return nil }
        free.wait()
        buffer.addCompletedHandler { [free] _ in free.signal() }

        turn = (turn + 1) % inputs.count
        let input = inputs[turn]
        picture.rgba(blendsDithering: look.blendsDithering).withUnsafeBytes { bytes in
            input.replace(
                region: MTLRegionMake2D(0, 0, input.width, input.height), mipmapLevel: 0,
                withBytes: bytes.baseAddress!, bytesPerRow: input.width * 4)
        }

        let (frame, area) = Self.place(inWidth: target.width, height: target.height, fills: fills)
        switch look {
        case .crispEdges:
            shop.run(.mmpx, from: [input], to: steps[0], in: buffer)
            shop.run(.mmpx, from: [steps[0]], to: steps[1], in: buffer)
        case .roundEdges:
            shop.run(.scalefxMetric, from: [input], to: steps[0], in: buffer)
            shop.run(.scalefxStrength, from: [steps[0]], to: steps[1], in: buffer)
            shop.run(.scalefxEdges, from: [steps[1], steps[0]], to: steps[2], in: buffer)
            shop.run(.scalefx, from: [steps[2], input], to: steps[3], in: buffer)
        case .oldMonitor:
            guard let light = Self.light(of: input) else { break }
            shop.run(.shrink, from: [light], to: steps[0], in: buffer)
            shop.run(.blurAcross, from: [steps[0]], to: steps[1], in: buffer)
            shop.run(.blurDown, from: [steps[1]], to: steps[2], in: buffer)
            shop.run(.monitor, from: [light, steps[2]], to: target, in: buffer, frame: frame, area: area)
            return buffer
        case .original, .smoothColors:
            break
        }
        if let light = Self.light(of: steps.last ?? input) {
            shop.run(.present, from: [light], to: target, in: buffer, frame: frame, area: area)
        }
        return buffer
    }

    private func makeSteps(for look: PictureLook) -> [MTLTexture] {
        let width = ShowPicture.width, height = ShowPicture.height
        let plans: [(LookShop.Pass, Int, Int)]
        switch look {
        case .crispEdges:
            plans = [(.mmpx, width * 2, height * 2), (.mmpx, width * 4, height * 4)]
        case .roundEdges:
            plans = [
                (.scalefxMetric, width, height), (.scalefxStrength, width, height), (.scalefxEdges, width, height),
                (.scalefx, width * 3, height * 3),
            ]
        case .oldMonitor:
            plans = [LookShop.Pass.shrink, .blurAcross, .blurDown].map { ($0, width / 4, height / 4) }
        case .original, .smoothColors:
            plans = []
        }
        let made = plans.compactMap { shop.makeTexture($0.1, $0.2, $0.0.format) }
        return made.count == plans.count ? made : []
    }

    /// The same picture, read as amounts of light, for mixing them.
    private static func light(of texture: MTLTexture) -> MTLTexture? {
        switch texture.pixelFormat {
        case .rgba8Unorm: return texture.makeTextureView(pixelFormat: .rgba8Unorm_srgb)
        case .bgra8Unorm: return texture.makeTextureView(pixelFormat: .bgra8Unorm_srgb)
        default: return texture
        }
    }

    /// Where the picture goes, and the part of it that's on the screen.
    static func place(inWidth width: Int, height: Int, fills: Bool) -> (frame: SIMD4<Float>, area: MTLScissorRect) {
        let across = Double(width) / Double(ShowPicture.width), down = Double(height) / Double(ShowPicture.height)
        let scale = fills ? max(across, down) : min(across, down)
        let shownWidth = max(1, (Double(ShowPicture.width) * scale).rounded())
        let shownHeight = max(1, (Double(ShowPicture.height) * scale).rounded())
        let left = ((Double(width) - shownWidth) / 2).rounded(.down), top = ((Double(height) - shownHeight) / 2).rounded(.down)
        let x = max(0, Int(left)), y = max(0, Int(top))
        return (
            SIMD4(Float(left), Float(top), Float(shownWidth), Float(shownHeight)),
            MTLScissorRect(
                x: x, y: y, width: min(width - x, Int(shownWidth)), height: min(height - y, Int(shownHeight))))
    }
}
