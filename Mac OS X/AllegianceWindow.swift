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
