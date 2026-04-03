import SwiftUI

// MARK: - Preferences Window

struct PreferencesView: View {
    @ObservedObject var model: PreferencesModel

    var body: some View {
        Group {
            if model.selectedPane == .playerInfo {
                PlayerInfoPane(model: model)
            } else {
                KeyConfigPane(model: model)
            }
        }
        .frame(width: 420, height: 340)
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
                    .onSubmit { model.playerNameAction?() }
            }
            Spacer()
        }
        .padding(20)
    }
}

// MARK: - Key Config Pane

struct KeyConfigPane: View {
    @ObservedObject var model: PreferencesModel

    var body: some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: [
                GridItem(.fixed(110), alignment: .trailing),
                GridItem(.fixed(100)),
                GridItem(.fixed(110), alignment: .trailing),
                GridItem(.fixed(100)),
            ], spacing: 6) {
                Text("Accelerate:")
                KeyCodeFieldRepresentable(keyCodeString: $model.keyAccelerate)
                Text("Brake:")
                KeyCodeFieldRepresentable(keyCodeString: $model.keyBrake)

                Text("Turn Left:")
                KeyCodeFieldRepresentable(keyCodeString: $model.keyTurnLeft)
                Text("Turn Right:")
                KeyCodeFieldRepresentable(keyCodeString: $model.keyTurnRight)

                Text("Lay Mine:")
                KeyCodeFieldRepresentable(keyCodeString: $model.keyLayMine)
                Text("Shoot:")
                KeyCodeFieldRepresentable(keyCodeString: $model.keyShoot)

                Text("Increase Aim:")
                KeyCodeFieldRepresentable(keyCodeString: $model.keyIncreaseAim)
                Text("Decrease Aim:")
                KeyCodeFieldRepresentable(keyCodeString: $model.keyDecreaseAim)

                Text("Scroll Up:")
                KeyCodeFieldRepresentable(keyCodeString: $model.keyUp)
                Text("Scroll Down:")
                KeyCodeFieldRepresentable(keyCodeString: $model.keyDown)

                Text("Scroll Left:")
                KeyCodeFieldRepresentable(keyCodeString: $model.keyLeft)
                Text("Scroll Right:")
                KeyCodeFieldRepresentable(keyCodeString: $model.keyRight)

                Text("Tank View:")
                KeyCodeFieldRepresentable(keyCodeString: $model.keyTankView)
                Text("Pill View:")
                KeyCodeFieldRepresentable(keyCodeString: $model.keyPillView)
            }

            Toggle("Auto Slowdown", isOn: $model.autoSlowdown)
                .toggleStyle(.checkbox)

            Spacer()

            HStack {
                Spacer()
                Button("Revert") { model.revertAction?() }
                Button("Apply") { model.applyAction?() }
            }
        }
        .padding(20)
    }
}

// MARK: - GSKeyCodeField NSViewRepresentable wrapper

struct KeyCodeFieldRepresentable: NSViewRepresentable {
    @Binding var keyCodeString: String

    func makeNSView(context: Context) -> GSKeyCodeField {
        let field = GSKeyCodeField(frame: NSRect(x: 0, y: 0, width: 80, height: 22))
        field.stringValue = keyCodeString
        field.target = context.coordinator
        field.action = #selector(Coordinator.keyCodeChanged(_:))
        return field
    }

    func updateNSView(_ nsView: GSKeyCodeField, context: Context) {
        if nsView.stringValue != keyCodeString {
            nsView.stringValue = keyCodeString
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(binding: $keyCodeString)
    }

    class Coordinator: NSObject {
        var binding: Binding<String>

        init(binding: Binding<String>) {
            self.binding = binding
        }

        @objc func keyCodeChanged(_ sender: GSKeyCodeField) {
            binding.wrappedValue = sender.stringValue
        }
    }
}

// MARK: - PreferencesModel

enum PreferencesPane {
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
}
