import SwiftUI

// MARK: - Allegiance Panel

struct AllegianceView: View {
    @ObservedObject var model: AllegianceModel

    var body: some View {
        VStack(spacing: 8) {
            AllegianceTableView(model: model)

            HStack {
                Button("Request Alliance") { model.requestAllianceAction?() }
                    .disabled(!model.requestAllianceEnabled)
                Button("Leave Alliance") { model.leaveAllianceAction?() }
                    .disabled(!model.leaveAllianceEnabled)
                Spacer()
            }
        }
        .padding(8)
        .frame(width: 250, height: 300)
    }
}

// MARK: - Allegiance Table (NSViewRepresentable wrapping NSTableView)

struct AllegianceTableView: NSViewRepresentable {
    @ObservedObject var model: AllegianceModel

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        let tableView = NSTableView()
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = true

        let playerColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Player"))
        playerColumn.title = "Player"
        playerColumn.width = 140
        playerColumn.minWidth = 80
        tableView.addTableColumn(playerColumn)

        let allianceColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Alliance"))
        allianceColumn.title = "Alliance"
        allianceColumn.width = 70
        allianceColumn.minWidth = 50
        tableView.addTableColumn(allianceColumn)

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator

        scrollView.documentView = tableView
        model.playerInfoTableView = tableView

        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        if let tableView = nsView.documentView as? NSTableView {
            tableView.reloadData()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    class Coordinator: NSObject, NSTableViewDelegate, NSTableViewDataSource {
        let model: AllegianceModel

        init(model: AllegianceModel) {
            self.model = model
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            model.playerInfoArray.count
        }

        func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? {
            guard let columnId = tableColumn?.identifier, row < model.playerInfoArray.count else { return nil }
            return model.playerInfoArray[row][columnId.rawValue]
        }

        func tableView(_ tableView: NSTableView, willDisplayCell cell: Any, for tableColumn: NSTableColumn?, row: Int) {
            guard row < model.playerInfoArray.count else { return }
            if tableColumn?.identifier.rawValue == "Player" {
                let textCell = cell as? NSTextFieldCell
                if let bgColor = model.playerInfoArray[row]["BackgroundColor"] as? NSColor {
                    textCell?.backgroundColor = bgColor
                    textCell?.drawsBackground = true
                } else {
                    textCell?.drawsBackground = false
                }
            }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            model.selectionChanged?()
        }
    }
}

// MARK: - AllegianceModel

class AllegianceModel: ObservableObject {
    @Published var playerInfoArray: [NSMutableDictionary] = []
    @Published var requestAllianceEnabled: Bool = false
    @Published var leaveAllianceEnabled: Bool = false

    weak var playerInfoTableView: NSTableView?

    var requestAllianceAction: (() -> Void)?
    var leaveAllianceAction: (() -> Void)?
    var selectionChanged: (() -> Void)?
}

// MARK: - Players card

/// The players in the game, with their alliance and connection, and buttons to
/// request or leave an alliance with the selected players.
struct PlayersCard: View {
    /// The smallest height that shows the title, three players and the buttons.
    static let minimumHeight: CGFloat = 172

    @ObservedObject var gameState: BoloGameState
    let controller: GSXBoloController
    @State private var selection = Set<Int>()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Players")
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.8)
                    .foregroundColor(GraphiteTheme.secondaryText)
                Spacer()
                Text("\(gameState.players.count)")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundColor(GraphiteTheme.secondaryText)
            }

            List(selection: $selection) {
                ForEach(gameState.players) { player in
                    PlayerRow(player: player, iconName: gameState.playerIcons[player.id])
                        .tag(player.id)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 26)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { allianceButtons }
                VStack(alignment: .leading, spacing: 6) { allianceButtons }
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(GraphiteTheme.panel))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(GraphiteTheme.ring, lineWidth: 1))
    }

    @ViewBuilder
    private var allianceButtons: some View {
        Button("Request Alliance") { controller.requestAlliance(withPlayers: playersToRequest) }
            .disabled(playersToRequest.isEmpty)
        Button("Leave Alliance") { controller.leaveAlliance(withPlayers: playersToLeave) }
            .disabled(playersToLeave.isEmpty)
    }

    /// The selected players that are not your allies and that you have not asked.
    private var playersToRequest: Set<Int> {
        selectedPlayerNumbers { $0 == .none || $0 == .received }
    }

    /// The selected players that are your allies, or that you have asked.
    private var playersToLeave: Set<Int> {
        selectedPlayerNumbers { $0 == .allied || $0 == .requested }
    }

    private func selectedPlayerNumbers(where test: (BoloGameState.Player.Alliance) -> Bool) -> Set<Int> {
        Set(gameState.players.filter { selection.contains($0.id) && test($0.alliance) }.map(\.id))
    }
}

/// One player in the Players list.
private struct PlayerRow: View {
    let player: BoloGameState.Player
    /// The status icon of the player, as the tank status shows it.
    let iconName: String?

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let iconName = iconName {
                    Image(iconName)
                        .resizable()
                        .interpolation(.none)
                } else {
                    Color.clear
                }
            }
            .frame(width: 12, height: 12)

            Text(player.name)
                .font(.system(size: 12, weight: player.alliance == .you ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.tail)

            if let connection = connectionDescription {
                Circle()
                    .fill(connection.color)
                    .frame(width: 7, height: 7)
                    .help(connection.text)
                    .accessibilityLabel(connection.text)
            }

            Spacer(minLength: 4)

            if let alliance = allianceDescription {
                Text(alliance.text)
                    .font(.system(size: 11))
                    .foregroundColor(alliance.color)
                    .lineLimit(1)
            }
        }
    }

    private var allianceDescription: (text: String, color: Color)? {
        switch player.alliance {
        case .you: return ("You", GraphiteTheme.secondaryText)
        case .allied: return ("Ally", GraphiteTheme.accent)
        case .requested: return ("Requested", GraphiteTheme.secondaryText)
        case .received: return ("Asks to ally", Color.orange)
        case .none: return nil
        }
    }

    private var connectionDescription: (text: String, color: Color)? {
        switch player.connection {
        case .good: return nil
        case .slow: return ("Slow connection", Color.yellow)
        case .lost: return ("No updates for 3 seconds", Color.red)
        }
    }
}
