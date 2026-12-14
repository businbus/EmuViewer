import Metal
import QuartzCore

/// Draws the emulator's picture on the GPU. Used only by the task that receives frames.
final class ScreenRenderer: @unchecked Sendable {
    private static let textureCount = 3 // One being shown, one queued, one being filled.

    private static let shaders = """
    #include <metal_stdlib>
    using namespace metal;
    struct Corner { float4 position [[position]]; float2 picture; };
    vertex Corner corner(uint id [[vertex_id]]) {
        float2 unit = float2(id & 1, id >> 1);
        return { float4(unit.x * 2 - 1, 1 - unit.y * 2, 0, 1), unit };
    }
    fragment float4 pixel(Corner in [[stage_in]], texture2d<float> picture [[texture(0)]]) {
        constexpr sampler smooth(filter::linear);
        return float4(picture.sample(smooth, in.picture).rgb, 1);
    }
    """

    let layer = CAMetalLayer()
    let gpuName: String
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let textures: [MTLTexture]
    private let log: FrameLog
    private var frameNumber = 0

    init(width: Int, height: Int, log: FrameLog) throws {
        guard let gpu = MTLCreateSystemDefaultDevice(), let queue = gpu.makeCommandQueue() else {
            throw SpikeError("Metal is not available")
        }
        self.queue = queue
        self.log = log
        gpuName = gpu.name
        layer.device = gpu
        layer.pixelFormat = .bgra8Unorm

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
                throw SpikeError("Could not create a texture")
            }
            return texture
        }
    }

    func show(_ pixels: UnsafeRawPointer, receivedAt: Double) {
        let texture = textures[frameNumber % textures.count]
        frameNumber += 1
        let area = MTLRegionMake2D(0, 0, texture.width, texture.height)
        texture.replace(region: area, mipmapLevel: 0, withBytes: pixels, bytesPerRow: texture.width * 4)

        guard let drawable = layer.nextDrawable(), let commands = queue.makeCommandBuffer() else {
            log.frameShown(at: 0, receivedAt: receivedAt)
            return
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
            log.frameShown(at: 0, receivedAt: receivedAt)
            return
        }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()

        let log = self.log
        drawable.addPresentedHandler { shown in
            log.frameShown(at: shown.presentedTime, receivedAt: receivedAt)
        }
        commands.present(drawable)
        commands.commit()
    }
}
