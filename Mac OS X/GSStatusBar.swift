import Cocoa

@objc enum GSStatusBarType: Int {
    @objc(GSStatusBarHorizontal) case horizontal
    @objc(GSStatusBarVertical) case vertical
}

@objc class GSStatusBar: NSView {
    @objc var type: GSStatusBarType = .horizontal {
        didSet { if type != oldValue { needsDisplay = true } }
    }

    @objc var value: CGFloat = 0 {
        didSet { if value != oldValue { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.green.setFill()
        switch type {
        case .horizontal:
            NSBezierPath.fill(NSRect(x: 0, y: 0, width: frame.width * value, height: frame.height))
        case .vertical:
            NSBezierPath.fill(NSRect(x: 0, y: 0, width: frame.width, height: frame.height * value))
        }
    }
}
