import Cocoa

@objc class GSStatusView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSImage(named: "StatusBackground")?.draw(in: dirtyRect, from: dirtyRect, operation: .copy, fraction: 1.0)
    }
}
