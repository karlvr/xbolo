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
        renderer.showsNodeCount = true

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
