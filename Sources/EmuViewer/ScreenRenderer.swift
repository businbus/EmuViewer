import Metal
import QuartzCore

/// Draws the emulator's picture on the GPU. All drawing happens on one queue, because pictures arrive
/// from the emulator while the window asks for a redraw when its size changes.
final class ScreenRenderer: @unchecked Sendable {
    private static let textureCount = 3 // One being shown, one queued, one being filled.
    private static let retryDelay = DispatchTimeInterval.milliseconds(250)

    private static let shaders = """
    #include <metal_stdlib>
    using namespace metal;
    struct Corner { float4 position [[position]]; float2 picture; };
    vertex Corner corner(uint id [[vertex_id]], constant float2 *pictureCorners [[buffer(0)]]) {
        float2 unit = float2(id & 1, id >> 1);
        return { float4(unit.x * 2 - 1, 1 - unit.y * 2, 0, 1), pictureCorners[id] };
    }
    fragment float4 pixel(Corner in [[stage_in]], texture2d<float> picture [[texture(0)]]) {
        constexpr sampler smooth(filter::linear);
        return float4(picture.sample(smooth, in.picture).rgb, 1);
    }
    """

    let layer = CAMetalLayer()
    let pictureWidth: Int
    let pictureHeight: Int
    private let drawing = DispatchQueue(label: "local.emuviewer.drawing", qos: .userInteractive)
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let textures: [MTLTexture]
    private let log: FrameLog
    private var pictureCount = 0
    private var retryIsWaiting = false
    private var rotation = ScreenRotation.none // Only used on the drawing queue.

    init(width: Int, height: Int, log: FrameLog) throws {
        guard let gpu = MTLCreateSystemDefaultDevice(), let commandQueue = gpu.makeCommandQueue() else {
            throw AppError("ใช้ GPU ของ Mac ไม่ได้")
        }
        self.commandQueue = commandQueue
        self.log = log
        pictureWidth = width
        pictureHeight = height
        layer.device = gpu
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)

        let library = try gpu.makeLibrary(source: Self.shaders, options: nil)
        let description = MTLRenderPipelineDescriptor()
        description.vertexFunction = library.makeFunction(name: "corner")
        description.fragmentFunction = library.makeFunction(name: "pixel")
        description.colorAttachments[0].pixelFormat = layer.pixelFormat
        pipeline = try gpu.makeRenderPipelineState(descriptor: description)

        let format = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        textures = try (0..<Self.textureCount).map { _ in
            guard let texture = gpu.makeTexture(descriptor: format) else {
                throw AppError("GPU มีหน่วยความจำไม่พอสำหรับจอ \(width)×\(height)")
            }
            return texture
        }
    }

    /// Copies the picture before returning, so the emulator can write the next one.
    func show(_ pixels: UnsafeRawPointer, receivedAt: Double) {
        drawing.sync {
            let texture = textures[pictureCount % textures.count]
            pictureCount += 1
            let area = MTLRegionMake2D(0, 0, pictureWidth, pictureHeight)
            texture.replace(region: area, mipmapLevel: 0, withBytes: pixels, bytesPerRow: pictureWidth * 4)

            let number = pictureCount
            let log = self.log
            draw(texture) { [weak self] shownAt in
                log.frameShown(at: shownAt, receivedAt: receivedAt)
                self?.retryIfNeeded(picture: number, shownAt: shownAt)
            }
        }
    }

    func turn(to newRotation: ScreenRotation) {
        drawing.async { [self] in
            rotation = newRotation
            drawLatest()
        }
    }

    /// The emulator sends nothing while its screen is still, so the window must ask for the last picture again.
    func redraw() {
        drawing.async { [self] in drawLatest() }
    }

    private func drawLatest() {
        guard pictureCount > 0 else {
            return // Intentional no-op: no picture has arrived yet.
        }
        let number = pictureCount
        draw(textures[(number - 1) % textures.count]) { [weak self] shownAt in
            self?.retryIfNeeded(picture: number, shownAt: shownAt) // Not a new frame, so fps ignores it.
        }
    }

    /// macOS drops pictures of a covered window and does not always say when the window is visible again
    /// (Stage Manager). Without this, a still screen would keep showing an old picture.
    private func retryIfNeeded(picture number: Int, shownAt: Double) {
        guard shownAt == 0 else {
            return // Intentional no-op: the picture reached the display.
        }
        drawing.async { [self] in
            guard number == pictureCount, !retryIsWaiting else {
                return // Intentional no-op: a newer picture or another retry takes care of it.
            }
            retryIsWaiting = true
            drawing.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in
                self?.retryIsWaiting = false
                self?.drawLatest()
            }
        }
    }

    /// Reports when the picture reached the display, or 0 if it never did.
    private func draw(_ texture: MTLTexture, onShown: @escaping @Sendable (Double) -> Void) {
        guard layer.drawableSize.width > 0, let drawable = layer.nextDrawable(),
              let commands = commandQueue.makeCommandBuffer() else {
            onShown(0) // The window is hidden or not laid out yet.
            return
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
            onShown(0)
            return
        }
        encoder.setRenderPipelineState(pipeline)
        // The corners of the window in the order the shader draws them.
        let corners = [(0, 0), (1, 0), (0, 1), (1, 1)].map { x, y in
            let point = rotation.picturePoint(under: CGPoint(x: x, y: y))
            return SIMD2<Float>(Float(point.x), Float(point.y))
        }
        encoder.setVertexBytes(corners, length: MemoryLayout<SIMD2<Float>>.stride * corners.count, index: 0)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()

        drawable.addPresentedHandler { onShown($0.presentedTime) }
        commands.present(drawable)
        commands.commit()
    }
}
