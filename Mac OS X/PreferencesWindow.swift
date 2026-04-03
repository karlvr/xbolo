import SwiftUI

// MARK: - Settings Window

struct PreferencesView: View {
    @ObservedObject var model: PreferencesModel

    var body: some View {
        VStack(spacing: 12) {
            TabView(selection: $model.selectedPane) {
                PlayerInfoPane(model: model)
                    .tabItem { Text("Player Info") }
                    .tag(PreferencesPane.playerInfo)

                KeyConfigPane(model: model)
                    .tabItem { Text("Key Config") }
                    .tag(PreferencesPane.keyConfig)
            }

            HStack {
                Spacer()
                Button("Cancel") { model.cancelAction?() }
                    .keyboardShortcut(.cancelAction)
                    .frame(minWidth: 80)
                Button("Done") { model.doneAction?() }
                    .keyboardShortcut(.defaultAction)
                    .frame(minWidth: 80)
            }
        }
        .padding()
        .frame(width: 480)
    }
}

// MARK: - Player Info Pane

struct PlayerInfoPane: View {
    @ObservedObject var model: PreferencesModel

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Player Name:")
                TextField("", text: $model.playerName)
                    .textFieldStyle(.roundedBorder)
            }
        }
        .padding(20)
    }
}

// MARK: - Key Config Pane

struct KeyConfigPane: View {
    @ObservedObject var model: PreferencesModel

    var body: some View {
        VStack(spacing: 8) {
            keyRow("Accelerate:", $model.keyAccelerate, "Brake:", $model.keyBrake)
            keyRow("Turn Left:", $model.keyTurnLeft, "Turn Right:", $model.keyTurnRight)
            keyRow("Lay Mine:", $model.keyLayMine, "Shoot:", $model.keyShoot)
            keyRow("Increase Aim:", $model.keyIncreaseAim, "Decrease Aim:", $model.keyDecreaseAim)
            keyRow("Scroll Up:", $model.keyUp, "Scroll Down:", $model.keyDown)
            keyRow("Scroll Left:", $model.keyLeft, "Scroll Right:", $model.keyRight)
            keyRow("Tank View:", $model.keyTankView, "Pill View:", $model.keyPillView)

            Toggle("Auto Slowdown", isOn: $model.autoSlowdown)
                .toggleStyle(.checkbox)
        }
        .padding(20)
    }

    private func keyRow(_ label1: String, _ binding1: Binding<String>, _ label2: String, _ binding2: Binding<String>) -> some View {
        HStack(spacing: 8) {
            Text(label1)
                .frame(width: 100, alignment: .trailing)
            KeyCodeFieldRepresentable(keyCodeString: binding1)
            Text(label2)
                .frame(width: 100, alignment: .trailing)
            KeyCodeFieldRepresentable(keyCodeString: binding2)
        }
    }
}

// MARK: - Key Code Capture Field (pure SwiftUI)

/// A text-field-like control that captures a single key press and displays the key name.
struct KeyCodeFieldRepresentable: View {
    @Binding var keyCodeString: String
    @State private var isFocused = false

    private var displayName: String {
        guard let code = UInt16(keyCodeString) else { return "" }
        return keyCodeNames[code] ?? "\(code)"
    }

    var body: some View {
        KeyCaptureView(keyCodeString: $keyCodeString, isFocused: $isFocused)
            .frame(minWidth: 80)
            .frame(height: 22)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(isFocused ? Color.accentColor.opacity(0.1) : Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(isFocused ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: isFocused ? 2 : 0.5)
            )
            .overlay(
                Text(displayName)
                    .font(.system(size: 13))
                    .foregroundColor(Color(nsColor: .controlTextColor))
                    .padding(.horizontal, 6),
                alignment: .leading
            )
    }
}

/// NSView that accepts first responder and captures key events.
private struct KeyCaptureView: NSViewRepresentable {
    @Binding var keyCodeString: String
    @Binding var isFocused: Bool

    func makeNSView(context: Context) -> KeyCaptureNSView {
        let view = KeyCaptureNSView()
        view.onKeyCapture = { code in
            keyCodeString = "\(code)"
        }
        view.onFocusChange = { focused in
            isFocused = focused
        }
        return view
    }

    func updateNSView(_ nsView: KeyCaptureNSView, context: Context) {}
}

private class KeyCaptureNSView: NSView {
    var onKeyCapture: ((UInt16) -> Void)?
    var onFocusChange: ((Bool) -> Void)?
    private var modifiers: NSEvent.ModifierFlags = []
    private var activated = false

    // Don't accept first responder unless user clicked on us
    override var acceptsFirstResponder: Bool { activated }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            modifiers = NSEvent.modifierFlags.intersection(
                [.capsLock, .shift, .control, .option, .command, .function])
            onFocusChange?(true)
        }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            activated = false
            onFocusChange?(false)
        }
        return ok
    }

    private func captureAndAdvance(_ keyCode: UInt16) {
        onKeyCapture?(keyCode)
        // Briefly resign focus before advancing, so that any pending
        // key-up / flagsChanged on the modifier doesn't hit the next field
        activated = false
        window?.makeFirstResponder(nil)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            // Re-enable the next field and advance to it
            if let next = self.nextKeyCaptureView() {
                next.activated = true
                self.window?.makeFirstResponder(next)
            }
        }
    }

    private func nextKeyCaptureView() -> KeyCaptureNSView? {
        // Walk the window's view tree to find the next KeyCaptureNSView after self
        guard let root = window?.contentView else { return nil }
        var allCaptures: [KeyCaptureNSView] = []
        collectKeyCaptureViews(in: root, into: &allCaptures)
        guard let myIndex = allCaptures.firstIndex(where: { $0 === self }) else { return nil }
        let nextIndex = myIndex + 1
        return nextIndex < allCaptures.count ? allCaptures[nextIndex] : nil
    }

    private func collectKeyCaptureViews(in view: NSView, into result: inout [KeyCaptureNSView]) {
        if let kc = view as? KeyCaptureNSView { result.append(kc) }
        for sub in view.subviews { collectKeyCaptureViews(in: sub, into: &result) }
    }

    override func keyDown(with event: NSEvent) {
        if !event.isARepeat {
            captureAndAdvance(event.keyCode)
        }
    }

    override func keyUp(with event: NSEvent) {
        // Consume
    }

    override func flagsChanged(with event: NSEvent) {
        let newModifiers = event.modifierFlags.intersection(
            [.capsLock, .shift, .control, .option, .command, .function])
        let pressed = newModifiers.subtracting(modifiers)
        modifiers = newModifiers
        if !pressed.isEmpty {
            captureAndAdvance(event.keyCode)
        }
    }

    override func mouseDown(with event: NSEvent) {
        activated = true
        window?.makeFirstResponder(self)
    }
}

/// Key code to display name mapping.
private let keyCodeNames: [UInt16: String] = [
    0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
    11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
    18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
    27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
    36: "Return", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",",
    44: "/", 45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Space", 50: "`",
    51: "Delete", 52: "Enter", 53: "Escape",
    55: "Command", 56: "Shift", 57: "Caps Lock", 58: "Option", 59: "Control",
    63: "Function", 65: "KP .", 67: "KP *", 69: "KP +", 71: "Clear",
    75: "KP /", 76: "KP Enter", 78: "KP -",
    81: "KP =", 82: "KP 0", 83: "KP 1", 84: "KP 2", 85: "KP 3",
    86: "KP 4", 87: "KP 5", 88: "KP 6", 89: "KP 7", 91: "KP 8", 92: "KP 9",
    96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
    109: "F10", 111: "F12",
    115: "Home", 116: "Page Up", 117: "Fn Delete", 118: "F4", 119: "End", 120: "F2",
    121: "Page Down", 122: "F1", 123: "Left Arrow", 124: "Right Arrow",
    125: "Down Arrow", 126: "Up Arrow",
]

// MARK: - PreferencesModel

enum PreferencesPane: Hashable {
    case playerInfo
    case keyConfig
}

class PreferencesModel: ObservableObject {
    @Published var selectedPane: PreferencesPane = .playerInfo
    @Published var playerName: String = ""

    // Key bindings (stored as string representations of key codes)
    @Published var keyAccelerate: String = ""
    @Published var keyBrake: String = ""
    @Published var keyTurnLeft: String = ""
    @Published var keyTurnRight: String = ""
    @Published var keyLayMine: String = ""
    @Published var keyShoot: String = ""
    @Published var keyIncreaseAim: String = ""
    @Published var keyDecreaseAim: String = ""
    @Published var keyUp: String = ""
    @Published var keyDown: String = ""
    @Published var keyLeft: String = ""
    @Published var keyRight: String = ""
    @Published var keyTankView: String = ""
    @Published var keyPillView: String = ""
    @Published var autoSlowdown: Bool = false

    // Action callbacks
    var playerNameAction: (() -> Void)?
    var revertAction: (() -> Void)?
    var applyAction: (() -> Void)?
    var cancelAction: (() -> Void)?
    var doneAction: (() -> Void)?

    // MARK: - Snapshot for Cancel support

    private struct Snapshot {
        let playerName: String
        let keyAccelerate, keyBrake, keyTurnLeft, keyTurnRight: String
        let keyLayMine, keyShoot, keyIncreaseAim, keyDecreaseAim: String
        let keyUp, keyDown, keyLeft, keyRight: String
        let keyTankView, keyPillView: String
        let autoSlowdown: Bool
    }

    private var snapshot: Snapshot?

    func saveSnapshot() {
        snapshot = Snapshot(
            playerName: playerName,
            keyAccelerate: keyAccelerate, keyBrake: keyBrake,
            keyTurnLeft: keyTurnLeft, keyTurnRight: keyTurnRight,
            keyLayMine: keyLayMine, keyShoot: keyShoot,
            keyIncreaseAim: keyIncreaseAim, keyDecreaseAim: keyDecreaseAim,
            keyUp: keyUp, keyDown: keyDown, keyLeft: keyLeft, keyRight: keyRight,
            keyTankView: keyTankView, keyPillView: keyPillView,
            autoSlowdown: autoSlowdown
        )
    }

    func restoreSnapshot() {
        guard let s = snapshot else { return }
        playerName = s.playerName
        keyAccelerate = s.keyAccelerate; keyBrake = s.keyBrake
        keyTurnLeft = s.keyTurnLeft; keyTurnRight = s.keyTurnRight
        keyLayMine = s.keyLayMine; keyShoot = s.keyShoot
        keyIncreaseAim = s.keyIncreaseAim; keyDecreaseAim = s.keyDecreaseAim
        keyUp = s.keyUp; keyDown = s.keyDown; keyLeft = s.keyLeft; keyRight = s.keyRight
        keyTankView = s.keyTankView; keyPillView = s.keyPillView
        autoSlowdown = s.autoSlowdown
    }
}
