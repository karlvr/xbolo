import MetalKit
import SpriteKit

@available(macOS 10.13, *)
@objc class GSBoloMetalRenderer: NSObject, MTKViewDelegate {
    @objc private(set) var scene: GSBoloScene!
    private var renderer: SKRenderer!
    private var commandQueue: MTLCommandQueue!

    @objc init(mtkView view: MTKView) {
        super.init()
        renderer = SKRenderer(device: view.device!)
        renderer.ignoresSiblingOrder = true
        renderer.shouldCullNonVisibleNodes = true
        renderer.showsNodeCount = false

        resetScene(view)

        commandQueue = view.device!.makeCommandQueue()
    }

    func draw(in view: MTKView) {
        guard let renderPassDescriptor = view.currentRenderPassDescriptor else { return }

        renderer.update(atTime: CACurrentMediaTime())

        guard let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        let viewport = CGRect(x: 0, y: 0, width: view.drawableSize.width, height: view.drawableSize.height)

        renderer.render(withViewport: viewport, commandBuffer: commandBuffer, renderPassDescriptor: renderPassDescriptor)

        if let drawable = view.currentDrawable {
            commandBuffer.present(drawable)
        }
        commandBuffer.commit()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        scene.size = size
    }

    @objc func resetScene(_ view: MTKView) {
        let scale = view.window?.backingScaleFactor ?? 2.0

        scene = GSBoloScene(size: view.drawableSize)
        scene.baseZoom = 1.0 / scale
        renderer.scene = scene
        scene.isPaused = false
        scene.didMove(toNonSKView: view)
    }
}

#if DEBUG
@available(macOS 10.13, *)
extension GSBoloMetalRenderer {
    /// Returns an image of the current scene at the drawable size of the view.
    /// Use this to capture the map, because the drawable of the view is not
    /// readable. Call it on the main thread.
    func snapshotImage(of view: MTKView) -> CGImage? {
        let width = Int(view.drawableSize.width)
        let height = Int(view.drawableSize.height)
        guard width > 0, height > 0,
              view.colorPixelFormat == .bgra8Unorm || view.colorPixelFormat == .bgra8Unorm_srgb,
              let device = view.device,
              let commandBuffer = commandQueue.makeCommandBuffer() else { return nil }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: view.colorPixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget]
        descriptor.storageMode = .managed
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }

        let renderPass = MTLRenderPassDescriptor()
        renderPass.colorAttachments[0].texture = texture
        renderPass.colorAttachments[0].loadAction = .clear
        renderPass.colorAttachments[0].clearColor = view.clearColor
        renderPass.colorAttachments[0].storeAction = .store

        let viewport = CGRect(x: 0, y: 0, width: width, height: height)
        renderer.render(withViewport: viewport, commandBuffer: commandBuffer, renderPassDescriptor: renderPass)
        if let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.synchronize(resource: texture)
            blit.endEncoding()
        }
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        let bytesPerRow = width * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
        texture.getBytes(&bytes, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)

        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let colorSpace = view.colorspace ?? CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: bytesPerRow, space: colorSpace, bitmapInfo: bitmapInfo,
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
#endif
