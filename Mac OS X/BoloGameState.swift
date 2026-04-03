import Cocoa

/// Observable game state that bridges C game engine updates to SwiftUI.
/// Updated from GSXBoloController's status methods on the main thread.
@objc class BoloGameState: NSObject, ObservableObject {
    @objc static let shared = BoloGameState()

    // Player status icons (16 slots) — image asset name or nil
    @Published var playerIcons: [String?] = Array(repeating: nil, count: 16)

    // Pill status icons (16 slots)
    @Published var pillIcons: [String?] = Array(repeating: nil, count: 16)

    // Base status icons (16 slots)
    @Published var baseIcons: [String?] = Array(repeating: nil, count: 16)

    // Tank inventory (0.0–1.0)
    @Published var tankShells: CGFloat = 0
    @Published var tankMines: CGFloat = 0
    @Published var tankArmour: CGFloat = 0
    @Published var tankTrees: CGFloat = 0
    @Published var tankKills: Int = 0
    @Published var tankDeaths: Int = 0

    // Nearest base inventory (0.0–1.0)
    @Published var baseShells: CGFloat = 0
    @Published var baseMines: CGFloat = 0
    @Published var baseArmour: CGFloat = 0

    // Builder status
    @Published var builderState: GSBuilderStatusViewState = .ready
    @Published var builderDirection: CGFloat = 0

    // Messages — most recent messages for the ticker
    struct Message: Identifiable {
        let id = UUID()
        let type: Int // MSGEVERYONE=0, MSGALLIES=1, MSGNEARBY=2, MSGGAME=3
        let text: String

        var color: Color {
            switch type {
            case 1: return .purple   // allies
            case 2: return .red      // nearby
            case 3: return .cyan     // game events
            default: return .white   // everyone
            }
        }
    }

    @Published var messages: [Message] = []

    @objc func appendMessage(type: Int, text: String) {
        let msg = Message(type: type, text: text)
        messages.append(msg)
        // Keep last 100 messages
        if messages.count > 100 {
            messages.removeFirst(messages.count - 100)
        }
    }

    @objc func clearMessages() {
        messages.removeAll()
    }
}

import SwiftUI
