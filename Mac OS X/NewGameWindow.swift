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

// The tabs use a form layout with a label column and a control column.
// A checkbox that turns on the field in its row is the label of the row.
// A checkbox without a field of its own goes in the control column.

// MARK: - Host Game Tab

struct HostGameTab: View {
    @ObservedObject var model: NewGameModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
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

                GridRow {
                    Text("Port:")
                    HStack(spacing: 12) {
                        TextField("", text: $model.hostPortString)
                            .frame(width: NewGameLayout.shortFieldWidth)
                            .disabled(model.hostUPnP)
                            .onSubmit { model.hostPortAction?() }
                        Toggle("UPnP", isOn: $model.hostUPnP)
                            .toggleStyle(.checkbox)
                            .onChange(of: model.hostUPnP) { _ in model.hostUPnPChanged?() }
                    }
                }

                GridRow {
                    Toggle("Password:", isOn: $model.hostPasswordEnabled)
                        .toggleStyle(.checkbox)
                        .onChange(of: model.hostPasswordEnabled) { _ in model.hostPasswordSwitchChanged?() }
                    SecureField("", text: $model.hostPassword)
                        .disabled(!model.hostPasswordEnabled)
                        .onSubmit { model.hostPasswordAction?() }
                }

                GridRow {
                    Toggle("Time Limit:", isOn: $model.hostTimeLimitEnabled)
                        .toggleStyle(.checkbox)
                        .onChange(of: model.hostTimeLimitEnabled) { _ in model.hostTimeLimitSwitchChanged?() }
                    DurationControl(
                        seconds: $model.hostTimeLimitSliderValue,
                        range: 600...3600,
                        step: 300,
                        text: $model.hostTimeLimitString,
                        sliderChanged: { model.hostTimeLimitSliderChanged?() },
                        textSubmitted: { model.hostTimeLimitFieldAction?() }
                    )
                    .disabled(!model.hostTimeLimitEnabled)
                }

                GridRow {
                    Toggle("Tracker:", isOn: $model.hostTrackerEnabled)
                        .toggleStyle(.checkbox)
                        .onChange(of: model.hostTrackerEnabled) { _ in model.hostTrackerSwitchChanged?() }
                    TextField("", text: $model.trackerString)
                        .disabled(!model.hostTrackerEnabled)
                        .onSubmit { model.trackerAction?() }
                }

                GridRow {
                    Text("Game Type:")
                    Picker("", selection: $model.hostGameType) {
                        Text("Domination").tag(Int32(kDominationGameType))
                    }
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: model.hostGameType) { _ in model.hostGameTypeChanged?() }
                }

                if model.hostGameType == Int32(kDominationGameType) {
                    GridRow(alignment: .firstTextBaseline) {
                        Text("Type:")
                        Picker("", selection: $model.hostDominationType) {
                            ForEach(DominationTypeOption.all) { option in
                                Text(option.title).tag(option.id)
                            }
                        }
                        .pickerStyle(.radioGroup)
                        .labelsHidden()
                        .onChange(of: model.hostDominationType) { _ in model.hostDominationTypeChanged?() }
                    }

                    GridRow {
                        Text("Base Control:")
                        DurationControl(
                            seconds: $model.hostDominationBaseControlSliderValue,
                            range: 10...60,
                            step: 5,
                            text: $model.hostDominationBaseControlString,
                            sliderChanged: { model.hostDominationBaseControlSliderChanged?() },
                            textSubmitted: { model.hostDominationBaseControlFieldAction?() }
                        )
                    }
                }

                GridRow(alignment: .firstTextBaseline) {
                    Text("Options:")
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle("Hidden mines", isOn: $model.hostHiddenMines)
                            .toggleStyle(.checkbox)
                            .onChange(of: model.hostHiddenMines) { _ in model.hostHiddenMinesChanged?() }
                        Toggle("Bonjour broadcast", isOn: $model.broadcastBonjour)
                            .toggleStyle(.checkbox)
                            .onChange(of: model.broadcastBonjour) { _ in model.hostBonjourBroadcastChanged?() }
                    }
                }
            }

            Spacer()

            NewGameButtons(
                cancel: { model.cancelAction?() },
                ok: { model.hostOKAction?() }
            )
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
                        .frame(width: NewGameLayout.shortFieldWidth)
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
                    // Use an empty Text for an empty label cell. A Color cell,
                    // even with gridCellUnsizedAxes, made the Grid flexible, so
                    // the fields did not fill the width and the table did not
                    // fill the height.
                    Text("")
                    Toggle("Bonjour listen", isOn: $model.bonjourListen)
                        .toggleStyle(.checkbox)
                        .onChange(of: model.bonjourListen) { _ in model.joinToggleBonjourListenAction?() }
                }
            }

            TrackerTableView(model: model)
                .frame(minHeight: 150, maxHeight: .infinity)

            NewGameButtons(
                cancel: { model.cancelAction?() },
                ok: { model.joinOKAction?() }
            )
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Shared Controls

/// Sizes that the New Game tabs share, so that similar controls line up.
private enum NewGameLayout {
    /// The width of a field for a short value, such as a port number or a duration.
    static let shortFieldWidth: CGFloat = 80
    /// The width of a duration slider.
    static let sliderWidth: CGFloat = 160
    /// The minimum width of a dialog button label.
    static let buttonLabelMinWidth: CGFloat = 64
}

/// A slider and a text field that set one duration. The slider covers a range
/// of seconds in fixed steps. The text field takes a duration as HH:MM:SS,
/// which can be outside the range of the slider.
private struct DurationControl: View {
    @Binding var seconds: Double
    let range: ClosedRange<Double>
    let step: Double
    @Binding var text: String
    let sliderChanged: () -> Void
    let textSubmitted: () -> Void

    var body: some View {
        HStack {
            Slider(value: $seconds, in: range, step: step)
                .frame(width: NewGameLayout.sliderWidth)
                .onChange(of: seconds) { _ in sliderChanged() }
            TextField("", text: $text)
                .monospacedDigit()
                .frame(width: NewGameLayout.shortFieldWidth)
                .onSubmit(textSubmitted)
        }
    }
}

/// The Cancel and OK buttons at the bottom right of a New Game tab.
private struct NewGameButtons: View {
    let cancel: () -> Void
    let ok: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Spacer()
            // The minimum width is on the label, because a frame on the button
            // makes the space around the button larger, not the button.
            Button(action: cancel) {
                Text("Cancel").frame(minWidth: NewGameLayout.buttonLabelMinWidth)
            }
            .keyboardShortcut(.cancelAction)
            Button(action: ok) {
                Text("OK").frame(minWidth: NewGameLayout.buttonLabelMinWidth)
            }
            .keyboardShortcut(.defaultAction)
        }
    }
}

/// A domination rule set that the host can choose.
private struct DominationTypeOption: Identifiable {
    /// The domination type number of the game engine.
    let id: Int32
    let title: String

    static let all = [
        DominationTypeOption(id: Int32(kOpenGame), title: "Open Game"),
        DominationTypeOption(id: Int32(kTournamentGame), title: "Tournament Game"),
        DominationTypeOption(id: Int32(kStrictGame), title: "Strict Tournament Game"),
    ]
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
    var hostBonjourBroadcastChanged: (() -> Void)?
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
