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

    /// A connected player, as the Players list shows it.
    struct Player: Identifiable, Equatable {
        /// The relation between this player and you.
        enum Alliance {
            case you
            case allied
            /// You asked this player for an alliance.
            case requested
            /// This player asked you for an alliance.
            case received
            case none
        }

        /// How recently XBolo got an update from this player.
        enum Connection {
            case good
            /// No update for one second or more.
            case slow
            /// No update for three seconds or more.
            case lost
        }

        /// The player number of the game engine, 0 to 15.
        let id: Int
        let name: String
        let alliance: Alliance
        let connection: Connection
    }

    /// The connected players, in player number order.
    @Published private(set) var players: [Player] = []

    /// Adds the player, or replaces the player with the same number.
    func updatePlayer(_ player: Player) {
        if let index = players.firstIndex(where: { $0.id == player.id }) {
            if players[index] != player {
                players[index] = player
            }
        } else {
            players.append(player)
            players.sort { $0.id < $1.id }
        }
    }

    /// Removes the player with the number, if the list has that player.
    func removePlayer(number: Int) {
        players.removeAll { $0.id == number }
    }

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
