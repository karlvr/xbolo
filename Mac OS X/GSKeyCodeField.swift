import Cocoa
import Carbon.HIToolbox

private let nameDictionary: [UInt16: String] = [
    0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
    11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
    18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
    27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
    36: "Return", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",",
    44: "/", 45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Spacebar", 50: "`",
    51: "Delete", 52: "Enter", 53: "Escape",
    55: "Command", 56: "Shift", 57: "Caps Lock", 58: "Option", 59: "Control", 60: "Fn Shift",
    63: "Function", 65: ".", 67: "*", 69: "+", 71: "Clear", 75: "/", 76: "Enter", 78: "-",
    81: "=", 82: "0", 83: "1", 84: "2", 85: "3", 86: "4", 87: "5", 88: "6", 89: "7",
    91: "8", 92: "9",
    96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
    109: "F10", 110: "Fn Enter", 111: "F12",
    115: "Home", 116: "Page Up", 117: "Fn Delete", 118: "F4", 119: "End", 120: "F2",
    121: "Page Down", 122: "F1", 123: "Left Arrow", 124: "Right Arrow",
    125: "Down Arrow", 126: "Up Arrow", 127: "Num Lock",
]

@objc class GSKeyCodeFieldCell: NSActionCell {
    @objc var keyCode: UInt16 = UInt16.max

    @objc init(keyCode aKeyCode: UInt16) {
        self.keyCode = aKeyCode
        super.init()
    }

    override convenience init() {
        self.init(keyCode: UInt16.max)
    }

    override convenience init(textCell string: String) {
        self.init(keyCode: UInt16.max)
    }

    override convenience init(imageCell image: NSImage?) {
        self.init(keyCode: UInt16.max)
    }

    required init(coder decoder: NSCoder) {
        if decoder.allowsKeyedCoding {
            keyCode = UInt16(decoder.decodeInteger(forKey: "GSKeyCode"))
        } else {
            keyCode = UInt16.max
        }
        super.init(coder: decoder)
    }

    override func encode(with coder: NSCoder) {
        super.encode(with: coder)
        if coder.allowsKeyedCoding {
            coder.encode(Int(keyCode), forKey: "GSKeyCode")
        }
    }

    override func copy(with zone: NSZone? = nil) -> Any {
        return GSKeyCodeFieldCell(keyCode: keyCode)
    }

    private func sendActionToTarget() {
        if let target = target, let action = action {
            (controlView as? NSControl)?.sendAction(action, to: target)
        }
    }

    @objc func setKeyCode(_ aKeyCode: UInt16, notify: Bool = true) {
        if keyCode != aKeyCode {
            keyCode = aKeyCode
            (controlView as? NSControl)?.updateCell(self)
            if notify { sendActionToTarget() }
        }
    }

    override var objectValue: Any? {
        get { stringValue }
        set {
            if let string = newValue as? String {
                stringValue = string
            }
        }
    }

    override var stringValue: String {
        get { "\(keyCode)" }
        set {
            if let code = UInt16(newValue) {
                self.keyCode = code
            }
        }
    }

    @IBAction func takeKeyValue(from sender: Any?) {
        if let cell = sender as? GSKeyCodeFieldCell {
            self.keyCode = cell.keyCode
        } else if let control = sender as? NSControl {
            self.stringValue = control.stringValue
        }
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        let insetRect = cellFrame.insetBy(dx: 5, dy: 3)

        let string: String
        if keyCode == UInt16.max {
            string = ""
        } else {
            string = nameDictionary[keyCode] ?? "\(keyCode)"
        }

        NSDrawWhiteBezel(cellFrame, cellFrame)

        if showsFirstResponder {
            if string.isEmpty {
                NSColor.selectedTextBackgroundColor.set()
                insetRect.fill()
            } else {
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: NSFont.systemFontSize(for: controlSize)),
                    .backgroundColor: NSColor.selectedTextBackgroundColor,
                    .foregroundColor: NSColor.selectedTextColor,
                ]
                let textSize = string.size(withAttributes: attributes)
                let textRect = NSRect(x: insetRect.minX, y: insetRect.maxY - textSize.height + 5, width: textSize.width, height: textSize.height)
                let drawRect = insetRect.union(textRect).intersection(insetRect)
                string.draw(in: drawRect, withAttributes: attributes)
            }

            NSGraphicsContext.saveGraphicsState()
            NSFocusRingPlacement.only.rawValue
            __NSSetFocusRingStyle(.only)
            NSBezierPath(rect: cellFrame).fill()
            NSGraphicsContext.restoreGraphicsState()
        } else {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: NSFont.systemFontSize(for: controlSize)),
                .backgroundColor: NSColor.textBackgroundColor,
                .foregroundColor: NSColor.selectedTextColor,
            ]
            let textSize = string.size(withAttributes: attributes)
            let textRect = NSRect(x: insetRect.minX, y: insetRect.maxY - textSize.height + 5, width: textSize.width, height: textSize.height)
            let drawRect = insetRect.union(textRect).intersection(insetRect)
            string.draw(in: drawRect, withAttributes: attributes)
        }
    }

    override func trackMouse(with event: NSEvent, in cellFrame: NSRect, of controlView: NSView, untilMouseUp flag: Bool) -> Bool {
        (controlView as? NSControl)?.updateCell(self)
        return true
    }

    override func menu(for event: NSEvent, in cellFrame: NSRect, of view: NSView) -> NSMenu? {
        return nil
    }

    override func performClick(_ sender: Any?) {
    }
}

// MARK: - NSSetFocusRingStyle bridge
// Swift doesn't directly expose NSSetFocusRingStyle
@_silgen_name("NSSetFocusRingStyle")
private func __NSSetFocusRingStyle(_ style: NSFocusRingPlacement)

@objc class GSKeyCodeField: NSControl {
    private var modifiers: NSEvent.ModifierFlags = []

    override class var cellClass: AnyClass? {
        get { GSKeyCodeFieldCell.self }
        set { }
    }

    @objc var keyCode: UInt16 {
        get { (cell as! GSKeyCodeFieldCell).keyCode }
        set { (cell as! GSKeyCodeFieldCell).keyCode = newValue }
    }

    @IBAction func takeKeyValue(from sender: Any?) {
        (cell as! GSKeyCodeFieldCell).takeKeyValue(from: sender)
    }

    override func performClick(_ sender: Any?) {
        cell?.performClick(sender)
    }

    override var acceptsFirstResponder: Bool { true }

    override var needsPanelToBecomeKey: Bool { true }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            setKeyboardFocusRingNeedsDisplay(bounds)
            let carbonModifiers = GetCurrentKeyModifiers()
            modifiers = []
            if carbonModifiers & UInt32(alphaLock) != 0 { modifiers.insert(.capsLock) }
            if carbonModifiers & UInt32(shiftKey) != 0 || carbonModifiers & UInt32(rightShiftKey) != 0 { modifiers.insert(.shift) }
            if carbonModifiers & UInt32(controlKey) != 0 || carbonModifiers & UInt32(rightControlKey) != 0 { modifiers.insert(.control) }
            if carbonModifiers & UInt32(optionKey) != 0 || carbonModifiers & UInt32(rightOptionKey) != 0 { modifiers.insert(.option) }
            if carbonModifiers & UInt32(cmdKey) != 0 { modifiers.insert(.command) }
        }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            setKeyboardFocusRingNeedsDisplay(bounds)
        }
        return ok
    }

    override func viewDidMoveToWindow() {
        let nc = NotificationCenter.default
        nc.removeObserver(self)
        if let window = window {
            nc.addObserver(self, selector: #selector(windowKeyStateDidChange), name: NSWindow.didBecomeKeyNotification, object: window)
            nc.addObserver(self, selector: #selector(windowKeyStateDidChange), name: NSWindow.didResignKeyNotification, object: window)
        }
    }

    @objc private func windowKeyStateDidChange(_ notification: Notification) {
        if window?.firstResponder === self {
            setKeyboardFocusRingNeedsDisplay(bounds)
        }
    }

    override func keyDown(with event: NSEvent) {
        if !event.isARepeat {
            (cell as! GSKeyCodeFieldCell).keyCode = event.keyCode
            window?.selectNextKeyView(self)
        }
    }

    override func keyUp(with event: NSEvent) {
    }

    override func flagsChanged(with event: NSEvent) {
        let oldModifiers = modifiers
        modifiers = event.modifierFlags.intersection([.capsLock, .shift, .control, .option, .command, .numericPad, .help, .function])
        if !modifiers.intersection(oldModifiers.symmetricDifference(modifiers)).isEmpty {
            (cell as! GSKeyCodeFieldCell).keyCode = event.keyCode
            window?.selectNextKeyView(self)
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }
}
