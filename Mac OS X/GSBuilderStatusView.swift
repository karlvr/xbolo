import Cocoa

@objc enum GSBuilderStatusViewState: Int {
    case ready
    case direction
    case dead
}

@objc class GSBuilderStatusView: NSView {
    @objc var state: GSBuilderStatusViewState = .ready {
        didSet { if state != oldValue { needsDisplay = true } }
    }

    @objc var direction: CGFloat = 0 {
        didSet {
            if direction != oldValue && state == .direction {
                needsDisplay = true
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        switch state {
        case .direction:
            let b = bounds
            NSColor.white.set()
            let p = NSBezierPath(ovalIn: NSRect(x: -2, y: -2, width: 4, height: 4))
            p.move(to: NSPoint(x: b.width * 0.25, y: b.height * 0.125))
            p.line(to: NSPoint(x: b.width * 0.5, y: 0))
            p.line(to: NSPoint(x: b.width * 0.25, y: -b.height * 0.125))
            p.move(to: NSPoint(x: 0, y: 0))
            p.line(to: NSPoint(x: b.width * 0.5, y: 0))

            let t = NSAffineTransform()
            t.translateX(by: b.width * 0.5, yBy: b.height * 0.5)
            t.rotate(byRadians: direction)
            p.transform(using: t as AffineTransform)
            p.stroke()
            p.fill()

        case .dead:
            if let pattern = NSImage(named: "StipplePattern") {
                NSColor(patternImage: pattern).set()
                NSBezierPath(ovalIn: bounds).fill()
            }

        case .ready:
            break
        }
    }
}
