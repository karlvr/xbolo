import SpriteKit

private let gameCursor: NSCursor = {
    NSCursor(image: NSImage(named: "Cursor")!, hotSpot: NSPoint(x: 8, y: 8))
}()

@objc class GSBoloSKView: SKView, GSBoloViewProtocol {
    @IBOutlet @objc var boloController: GSXBoloController!
    private var modifiers: NSEvent.ModifierFlags = []
    private var _scene: GSBoloScene!
    private var boundsChangeObserver: NSObjectProtocol?

    override init(frame frameRect: CGRect) {
        super.init(frame: frameRect)
        showsFPS = true
        showsNodeCount = true
        preferredFramesPerSecond = 16
        ignoresSiblingOrder = true
        shouldCullNonVisibleNodes = true

        postsFrameChangedNotifications = true
        boundsChangeObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: self, queue: nil
        ) { [weak self] _ in
            self?.boundsDidChange()
        }

        _scene = GSBoloScene(size: frameRect.size)
        presentScene(_scene)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    deinit {
        if let observer = boundsChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func boundsDidChange() {
        _scene.size = bounds.size
    }

    // MARK: - GSBoloViewProtocol

    func reset() {
        _scene = GSBoloScene(size: bounds.size)
        presentScene(_scene)
    }

    func refresh() {
        _scene.hideSelector = boloController.robotActive
        _scene.update()
    }

    func scroll(by delta: CGPoint) {
        _scene.scroll(delta)
    }

    func scroll(toGamePoint point: Vec2f) {
        _scene.scrollToVisible(point)
    }

    func zoom(to zoom: CGFloat) {
        _scene.zoom(to: zoom)
    }

    func tankCenter() {
        _scene.tankCenter()
    }

    func nextPillCenter() {
        _scene.nextPillCenter()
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
        if event.type == .leftMouseUp {
            var point = convert(event.locationInWindow, from: nil)
            point = _scene.convertPoint(fromView: point)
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
