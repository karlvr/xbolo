import SwiftUI

// MARK: - New Game Window (Host / Join tabs)

struct NewGameView: View {
    @ObservedObject var model: NewGameModel

    var body: some View {
        TabView(selection: $model.selectedTab) {
            HostGameTab(model: model)
                .tabItem { Text("Host Game") }
                .tag(0)

            JoinGameTab(model: model)
                .tabItem { Text("Join Game") }
                .tag(1)
        }
        .padding()
        .frame(width: 560, height: 480)
    }
}

// MARK: - Host Game Tab

struct HostGameTab: View {
    @ObservedObject var model: NewGameModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                // Map
                GridRow {
                    Text("Map:")
                        .gridColumnAlignment(.trailing)
                    HStack {
                        TextField("", text: $model.hostMapName)
                            .disabled(true)
                        Button("Choose\u{2026}") { model.hostChooseAction?() }
                        Button("Reset") { model.hostResetMapAction?() }
                            .disabled(!model.hostMapResetEnabled)
                    }
                }

                // UPnP + Port on same conceptual line
                GridRow {
                    Toggle("UPnP", isOn: $model.hostUPnP)
                        .toggleStyle(.checkbox)
                        .gridColumnAlignment(.trailing)
                        .onChange(of: model.hostUPnP) { _ in model.hostUPnPChanged?() }
                    TextField("", text: $model.hostPortString)
                        .frame(maxWidth: 80)
                        .disabled(model.hostUPnP)
                        .onSubmit { model.hostPortAction?() }
                }

                // Password
                GridRow {
                    Toggle("Password:", isOn: $model.hostPasswordEnabled)
                        .toggleStyle(.checkbox)
                        .onChange(of: model.hostPasswordEnabled) { _ in model.hostPasswordSwitchChanged?() }
                    SecureField("", text: $model.hostPassword)
                        .disabled(!model.hostPasswordEnabled)
                        .onSubmit { model.hostPasswordAction?() }
                }

                // Time Limit
                GridRow {
                    Toggle("Time Limit:", isOn: $model.hostTimeLimitEnabled)
                        .toggleStyle(.checkbox)
                        .onChange(of: model.hostTimeLimitEnabled) { _ in model.hostTimeLimitSwitchChanged?() }
                    HStack {
                        Slider(value: $model.hostTimeLimitSliderValue, in: 0...86400, step: 1)
                            .frame(maxWidth: 160)
                            .disabled(!model.hostTimeLimitEnabled)
                            .onChange(of: model.hostTimeLimitSliderValue) { _ in model.hostTimeLimitSliderChanged?() }
                        TextField("", text: $model.hostTimeLimitString)
                            .frame(maxWidth: 60)
                            .disabled(!model.hostTimeLimitEnabled)
                            .onSubmit { model.hostTimeLimitFieldAction?() }
                    }
                }

                // Hidden Mines
                GridRow {
                    Toggle("Hidden Mines", isOn: $model.hostHiddenMines)
                        .toggleStyle(.checkbox)
                        .onChange(of: model.hostHiddenMines) { _ in model.hostHiddenMinesChanged?() }
                    Text(model.hostHiddenMines ? "Mines May Be Hidden" : "Mines Always Visible")
                        .foregroundColor(.secondary)
                        .font(.caption)
                }

                // Tracker
                GridRow {
                    Toggle("Tracker:", isOn: $model.hostTrackerEnabled)
                        .toggleStyle(.checkbox)
                        .onChange(of: model.hostTrackerEnabled) { _ in model.hostTrackerSwitchChanged?() }
                    TextField("", text: $model.trackerString)
                        .disabled(!model.hostTrackerEnabled)
                        .onSubmit { model.trackerAction?() }
                }

                // Game Type
                GridRow {
                    Text("Game Type:")
                    Picker("", selection: $model.hostGameType) {
                        Text("Domination").tag(Int32(0))
                    }
                    .labelsHidden()
                    .frame(maxWidth: 150)
                    .onChange(of: model.hostGameType) { _ in model.hostGameTypeChanged?() }
                }

                // Bonjour
                GridRow {
                    Toggle("Bonjour Broadcast", isOn: $model.broadcastBonjour)
                        .toggleStyle(.checkbox)
                        .onChange(of: model.broadcastBonjour) { _ in model.hostToggleBonjourAction?() }
                    Color.clear.frame(height: 0)
                }
            }

            if model.hostGameType == 0 {
                GroupBox("Domination") {
                    Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                        GridRow {
                            Text("Type:")
                                .gridColumnAlignment(.trailing)
                            Picker("", selection: $model.hostDominationType) {
                                Text("Type 0").tag(Int32(0))
                                Text("Type 1").tag(Int32(1))
                                Text("Type 2").tag(Int32(2))
                                Text("Type 3").tag(Int32(3))
                            }
                            .pickerStyle(.radioGroup)
                            .horizontalRadioGroupLayout()
                            .labelsHidden()
                            .onChange(of: model.hostDominationType) { _ in model.hostDominationTypeChanged?() }
                        }
                        GridRow {
                            Text("Base Control:")
                            HStack {
                                Slider(value: $model.hostDominationBaseControlSliderValue, in: 0...86400, step: 1)
                                    .frame(maxWidth: 120)
                                    .onChange(of: model.hostDominationBaseControlSliderValue) { _ in model.hostDominationBaseControlSliderChanged?() }
                                TextField("", text: $model.hostDominationBaseControlString)
                                    .frame(maxWidth: 80)
                                    .onSubmit { model.hostDominationBaseControlFieldAction?() }
                            }
                        }
                    }
                    .padding(4)
                }
            }

            Spacer()

            HStack {
                Spacer()
                Button("Cancel") { model.cancelAction?() }
                    .keyboardShortcut(.cancelAction)
                    .frame(minWidth: 80)
                Button("OK") { model.hostOKAction?() }
                    .keyboardShortcut(.defaultAction)
                    .frame(minWidth: 80)
            }
        }
        .padding()
    }
}

// MARK: - Join Game Tab

struct JoinGameTab: View {
    @ObservedObject var model: NewGameModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    Text("Address:")
                        .gridColumnAlignment(.trailing)
                    TextField("", text: $model.joinAddress)
                        .onSubmit { model.joinAddressAction?() }
                }

                GridRow {
                    Text("Port:")
                    TextField("", text: $model.joinPortString)
                        .frame(maxWidth: 80)
                        .onSubmit { model.joinPortAction?() }
                }

                GridRow {
                    Toggle("Password:", isOn: $model.joinPasswordEnabled)
                        .toggleStyle(.checkbox)
                        .onChange(of: model.joinPasswordEnabled) { _ in model.joinPasswordSwitchChanged?() }
                    SecureField("", text: $model.joinPassword)
                        .disabled(!model.joinPasswordEnabled)
                        .onSubmit { model.joinPasswordAction?() }
                }

                GridRow {
                    Text("Tracker:")
                    HStack {
                        TextField("", text: $model.trackerString)
                            .onSubmit { model.trackerAction?() }
                        Button("Refresh") { model.joinTrackerRefreshAction?() }
                    }
                }

                GridRow {
                    Toggle("Bonjour Listen", isOn: $model.bonjourListen)
                        .toggleStyle(.checkbox)
                        .onChange(of: model.bonjourListen) { _ in model.joinToggleBonjourListenAction?() }
                    Color.clear.frame(height: 0)
                }
            }

            TrackerTableView(model: model)
                .frame(minHeight: 150)

            Spacer()

            HStack {
                Spacer()
                Button("Cancel") { model.cancelAction?() }
                    .keyboardShortcut(.cancelAction)
                    .frame(minWidth: 80)
                Button("OK") { model.joinOKAction?() }
                    .keyboardShortcut(.defaultAction)
                    .frame(minWidth: 80)
            }
        }
        .padding()
    }
}

// MARK: - Tracker Table (NSViewRepresentable wrapping NSTableView)

struct TrackerTableView: NSViewRepresentable {
    @ObservedObject var model: NewGameModel

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true

        let tableView = NSTableView()
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = false

        let columns: [(String, String, CGFloat)] = [
            ("GSSourceColumn", "Source", 40),
            ("GSHostPlayerColumn", "Host Player", 80),
            ("GSMapNameColumn", "Map Name", 80),
            ("GSPlayersColumn", "Players", 50),
            ("GSPasswordColumn", "Password", 55),
            ("GSAllowJoinColumn", "Allow Join", 60),
            ("GSPausedColumn", "Paused", 50),
            ("GSHostnameColumn", "Hostname", 100),
            ("GSPortColumn", "Port", 50),
        ]

        for (id, title, width) in columns {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = title
            column.width = width
            column.minWidth = 30
            column.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: true)
            if id == "GSSourceColumn" {
                let imageCell = NSImageCell()
                column.dataCell = imageCell
            }
            tableView.addTableColumn(column)
        }

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator

        scrollView.documentView = tableView

        // Store reference for controller access
        model.joinTrackerTableView = tableView
        tableView.target = context.coordinator
        tableView.doubleAction = #selector(Coordinator.doubleClicked(_:))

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
        let model: NewGameModel

        init(model: NewGameModel) {
            self.model = model
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            model.joinTrackerArray.count
        }

        func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? {
            guard let columnId = tableColumn?.identifier, row < model.joinTrackerArray.count else { return nil }
            let dict = model.joinTrackerArray[row]
            if columnId.rawValue == "GSSourceColumn" {
                if let source = dict["GSSourceColumn"] as? NSNumber, source.intValue == 0 {
                    return NSImage(named: "XBolo")
                } else {
                    return NSImage(named: NSImage.bonjourName)
                }
            }
            return dict[columnId.rawValue]
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard let tableView = notification.object as? NSTableView else { return }
            let row = tableView.selectedRow
            if row >= 0 && row < model.joinTrackerArray.count {
                let dict = model.joinTrackerArray[row]
                if let hostname = dict["GSHostnameColumn"] as? String {
                    model.joinAddress = hostname
                    model.joinAddressAction?()
                }
                if let port = dict["GSPortColumn"] {
                    model.joinPortString = "\(port)"
                    model.joinPortAction?()
                }
            }
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            model.trackerSortDescriptorsChanged?(tableView)
        }

        @objc func doubleClicked(_ sender: NSTableView) {
            model.joinOKAction?()
        }
    }
}

// MARK: - NewGameModel

class NewGameModel: ObservableObject {
    @Published var selectedTab: Int = 0

    // Host game state
    @Published var hostMapName: String = ""
    @Published var hostMapResetEnabled: Bool = false
    @Published var hostUPnP: Bool = false
    @Published var hostPortString: String = ""
    @Published var hostPasswordEnabled: Bool = false
    @Published var hostPassword: String = ""
    @Published var hostTimeLimitEnabled: Bool = false
    @Published var hostTimeLimitSliderValue: Double = 0
    @Published var hostTimeLimitString: String = ""
    @Published var hostHiddenMines: Bool = false
    @Published var hostTrackerEnabled: Bool = false
    @Published var hostGameType: Int32 = 0
    @Published var hostDominationType: Int32 = 0
    @Published var hostDominationBaseControlSliderValue: Double = 0
    @Published var hostDominationBaseControlString: String = ""
    @Published var broadcastBonjour: Bool = false

    // Join game state
    @Published var joinAddress: String = ""
    @Published var joinPortString: String = ""
    @Published var joinPasswordEnabled: Bool = false
    @Published var joinPassword: String = ""
    @Published var trackerString: String = ""
    @Published var joinTrackerArray: [NSDictionary] = []
    @Published var bonjourListen: Bool = true

    // Table view reference for controller compatibility
    weak var joinTrackerTableView: NSTableView?

    // Action callbacks (wired by the controller)
    var hostChooseAction: (() -> Void)?
    var hostResetMapAction: (() -> Void)?
    var hostUPnPChanged: (() -> Void)?
    var hostPortAction: (() -> Void)?
    var hostPasswordSwitchChanged: (() -> Void)?
    var hostPasswordAction: (() -> Void)?
    var hostTimeLimitSwitchChanged: (() -> Void)?
    var hostTimeLimitSliderChanged: (() -> Void)?
    var hostTimeLimitFieldAction: (() -> Void)?
    var hostHiddenMinesChanged: (() -> Void)?
    var hostTrackerSwitchChanged: (() -> Void)?
    var trackerAction: (() -> Void)?
    var hostGameTypeChanged: (() -> Void)?
    var hostDominationTypeChanged: (() -> Void)?
    var hostDominationBaseControlSliderChanged: (() -> Void)?
    var hostDominationBaseControlFieldAction: (() -> Void)?
    var hostToggleBonjourAction: (() -> Void)?
    var hostOKAction: (() -> Void)?

    var joinAddressAction: (() -> Void)?
    var joinPortAction: (() -> Void)?
    var joinPasswordSwitchChanged: (() -> Void)?
    var joinPasswordAction: (() -> Void)?
    var joinTrackerRefreshAction: (() -> Void)?
    var joinToggleBonjourListenAction: (() -> Void)?
    var joinOKAction: (() -> Void)?
    var cancelAction: (() -> Void)?

    var trackerSortDescriptorsChanged: ((NSTableView) -> Void)?
}
