import MetalKit
import SpriteKit

private let gameCursor: NSCursor = {
    NSCursor(image: NSImage(named: "Cursor")!, hotSpot: NSPoint(x: 8, y: 8))
}()

@available(macOS 10.13, *)
@objc class GSBoloMTKView: MTKView, GSBoloViewProtocol {
    @IBOutlet @objc var boloController: GSXBoloController!
    private var modifiers: NSEvent.ModifierFlags = []
    private var renderer: GSBoloMetalRenderer?
    private var deviceObserver: NSObjectProtocol?

    @objc class func canUseMetal() -> Bool {
        return MTLCopyAllDevices().count > 0
    }

    override init(frame frameRect: CGRect, device: MTLDevice? = nil) {
        super.init(frame: frameRect, device: nil)
        chooseDevice()
        preferredFramesPerSecond = 16
        framebufferOnly = true
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
        chooseDevice()
        preferredFramesPerSecond = 16
        framebufferOnly = true
    }

    override func viewDidMoveToWindow() {
        renderer = GSBoloMetalRenderer(mtkView: self)
        delegate = renderer
    }

    private func chooseDevice() {
        var observer: (any NSObjectProtocol)?
        let deviceList = MTLCopyAllDevicesWithObserver(handler: { [weak self] (device: MTLDevice, name: MTLDeviceNotificationName) in
            if name == MTLDeviceNotificationName.removalRequested || name == MTLDeviceNotificationName.wasRemoved {
                if device === self?.device {
                    self?.chooseDevice()
                }
            }
        })

        var bestDevice: MTLDevice?
        for device in deviceList.devices {
            if device.isLowPower {
                bestDevice = device
            }
        }
        self.device = bestDevice ?? deviceList.devices.first

        if let old = deviceObserver {
            MTLRemoveDeviceObserver(old)
        }
        deviceObserver = deviceList.observer
    }

    // MARK: - GSBoloViewProtocol

    func reset() {
        renderer?.resetScene(self)
    }

    func refresh() {
        renderer?.scene.hideSelector = boloController.robotActive
        renderer?.scene.update()
    }

    func scroll(by delta: CGPoint) {
        renderer?.scene.scroll(delta)
    }

    func scroll(toGamePoint point: Vec2f) {
        renderer?.scene.scrollToVisible(point)
    }

    func zoom(to zoom: CGFloat) {
        renderer?.scene.zoom(to: zoom)
    }

    func tankCenter() {
        renderer?.scene.tankCenter()
    }

    func nextPillCenter() {
        renderer?.scene.nextPillCenter()
    }

    // MARK: - Event handling

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            modifiers = NSEvent.modifierFlags.intersection([.capsLock, .shift, .control, .option, .command, .numericPad])
        }
        return ok
    }

    override func keyDown(with event: NSEvent) {
        if !event.isARepeat {
            boloController.keyEvent(true, forKey: event.keyCode)
        }
    }

    override func keyUp(with event: NSEvent) {
        if !event.isARepeat {
            boloController.keyEvent(false, forKey: event.keyCode)
        }
    }

    override func flagsChanged(with event: NSEvent) {
        let oldModifiers = modifiers
        modifiers = event.modifierFlags.intersection([.capsLock, .shift, .control, .option, .command, .numericPad, .help, .function])
        if !modifiers.intersection(oldModifiers.symmetricDifference(modifiers)).isEmpty {
            boloController.keyEvent(true, forKey: event.keyCode)
        } else {
            boloController.keyEvent(false, forKey: event.keyCode)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if event.type == .leftMouseUp, let renderer = renderer {
            var point = convert(event.locationInWindow, from: nil)
            point = renderer.scene.convertPoint(fromView: point)
            boloController.mouseEvent(GSMakePoint(Int32(point.x / 16.0), Int32(WIDTH) - Int32(point.y / 16.0) - 1))
        }
    }

    override var isOpaque: Bool { true }

    override func resetCursorRects() {
        let activeCursor = boloController.robotActive ? NSCursor.arrow : gameCursor
        addCursorRect(visibleRect, cursor: activeCursor)
        activeCursor.setOnMouseEntered(true)
    }
}

#if DEBUG
@available(macOS 10.13, *)
extension GSBoloMTKView: DebugSnapshotProviding {
    func debugSnapshotImage() -> CGImage? {
        return renderer?.snapshotImage(of: self)
    }
}
#endif
