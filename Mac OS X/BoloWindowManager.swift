import Cocoa
import SwiftUI

/// Creates and manages all application windows programmatically, replacing the XIB.
class BoloWindowManager {

    // MARK: - Window references

    private(set) var newGameWindow: NSWindow!
    private(set) var boloWindow: NSWindow!
    private(set) var joinProgressWindow: NSWindow!
    private(set) var preferencesWindow: NSWindow!
    private(set) var statusPanel: NSPanel!
    private(set) var allegiancePanel: NSPanel!
    private(set) var messagesPanel: NSPanel!

    // MARK: - SwiftUI models

    private(set) var newGameModel = NewGameModel()
    private(set) var joinProgressModel = JoinProgressModel()
    private(set) var preferencesModel = PreferencesModel()
    private(set) var allegianceModel = AllegianceModel()

    // MARK: - Legacy AppKit controls that the controller still references

    // Status window image views (created programmatically)
    private(set) var playerStatusImageViews: [NSImageView] = []
    private(set) var pillStatusImageViews: [NSImageView] = []
    private(set) var baseStatusImageViews: [NSImageView] = []
    private(set) var baseShellsStatusBar: GSStatusBar!
    private(set) var baseMinesStatusBar: GSStatusBar!
    private(set) var baseArmourStatusBar: GSStatusBar!
    private(set) var builderStatusView: GSBuilderStatusView!
    private(set) var playerKillsTextField: NSTextField!
    private(set) var playerDeathsTextField: NSTextField!
    private(set) var playerShellsStatusBar: GSStatusBar!
    private(set) var playerMinesStatusBar: GSStatusBar!
    private(set) var playerArmourStatusBar: GSStatusBar!
    private(set) var playerTreesStatusBar: GSStatusBar!

    // Messages panel controls
    private(set) var messagesTextView: NSTextView!
    private(set) var messageTextField: NSTextField!
    private(set) var messageTargetMatrix: NSMatrix!

    // Builder tool matrix for toolbar
    private(set) var builderToolMatrix: NSMatrix!
    private(set) var builderToolView: NSView!

    // MARK: - Setup

    func setupAllWindows(controller: GSXBoloController) {
        createNewGameWindow(controller: controller)
        createBoloWindow(controller: controller)
        createJoinProgressWindow(controller: controller)
        createPreferencesWindow(controller: controller)
        createStatusPanel(controller: controller)
        createAllegiancePanel(controller: controller)
        createMessagesPanel(controller: controller)
        createMainMenu(controller: controller)
    }

    // MARK: - New Game Window

    private func createNewGameWindow(controller: GSXBoloController) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 480),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: true
        )
        window.title = NSLocalizedString("New Game", comment: "")
        window.setFrameAutosaveName("NewGameWindow")
        window.isReleasedWhenClosed = false
        window.center()

        let hostingView = NSHostingView(rootView: NewGameView(model: newGameModel))
        window.contentView = hostingView

        self.newGameWindow = window
    }

    // MARK: - Bolo (Main Game) Window

    private func createBoloWindow(controller: GSXBoloController) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: true
        )
        window.title = "XBolo"
        window.setFrameAutosaveName("BoloWindow")
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 400, height: 300)
        window.center()

        // The SwiftUI content is set up later in controller's awakeFromNib
        // via BoloMainViewHost.createHostingView

        // Create builder tool matrix for toolbar
        createBuilderToolMatrix(controller: controller)

        self.boloWindow = window
    }

    // MARK: - Join Progress Window (used as sheet)

    private func createJoinProgressWindow(controller: GSXBoloController) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 120),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        window.title = ""
        window.isReleasedWhenClosed = false

        let hostingView = NSHostingView(rootView: JoinProgressView(model: joinProgressModel))
        window.contentView = hostingView

        self.joinProgressWindow = window
    }

    // MARK: - Preferences Window

    private func createPreferencesWindow(controller: GSXBoloController) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 340),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: true
        )
        window.title = NSLocalizedString("Preferences", comment: "")
        window.setFrameAutosaveName("PreferencesWindow")
        window.isReleasedWhenClosed = false
        window.center()

        let hostingView = NSHostingView(rootView: PreferencesView(model: preferencesModel))
        window.contentView = hostingView

        self.preferencesWindow = window
    }

    // MARK: - Status Panel

    private func createStatusPanel(controller: GSXBoloController) {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 550),
            styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.title = NSLocalizedString("Status", comment: "")
        panel.setFrameAutosaveName("StatusPanel")
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true

        let contentView = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 550))
        contentView.autoresizingMask = [.width, .height]

        var yOffset: CGFloat = 520

        // Create player status image views (4x4 grid)
        playerStatusImageViews = createStatusImageGrid(in: contentView, yOffset: &yOffset, label: "Players")

        // Create pill status image views
        pillStatusImageViews = createStatusImageGrid(in: contentView, yOffset: &yOffset, label: "Pillboxes")

        // Create base status image views
        baseStatusImageViews = createStatusImageGrid(in: contentView, yOffset: &yOffset, label: "Bases")

        // Builder status view
        yOffset -= 8
        builderStatusView = GSBuilderStatusView(frame: NSRect(x: 10, y: yOffset - 32, width: 32, height: 32))
        contentView.addSubview(builderStatusView)
        yOffset -= 40

        // Base status bars (horizontal)
        baseShellsStatusBar = createStatusBar(in: contentView, y: yOffset - 12, label: "S", type: .horizontal)
        yOffset -= 16
        baseMinesStatusBar = createStatusBar(in: contentView, y: yOffset - 12, label: "M", type: .horizontal)
        yOffset -= 16
        baseArmourStatusBar = createStatusBar(in: contentView, y: yOffset - 12, label: "A", type: .horizontal)
        yOffset -= 24

        // Tank kills/deaths
        let killsLabel = NSTextField(labelWithString: "Kills:")
        killsLabel.frame = NSRect(x: 10, y: yOffset - 16, width: 35, height: 16)
        killsLabel.font = NSFont.systemFont(ofSize: 10)
        contentView.addSubview(killsLabel)

        playerKillsTextField = NSTextField(labelWithString: "0")
        playerKillsTextField.frame = NSRect(x: 48, y: yOffset - 16, width: 30, height: 16)
        playerKillsTextField.font = NSFont.systemFont(ofSize: 10)
        contentView.addSubview(playerKillsTextField)

        let deathsLabel = NSTextField(labelWithString: "Deaths:")
        deathsLabel.frame = NSRect(x: 85, y: yOffset - 16, width: 45, height: 16)
        deathsLabel.font = NSFont.systemFont(ofSize: 10)
        contentView.addSubview(deathsLabel)

        playerDeathsTextField = NSTextField(labelWithString: "0")
        playerDeathsTextField.frame = NSRect(x: 133, y: yOffset - 16, width: 30, height: 16)
        playerDeathsTextField.font = NSFont.systemFont(ofSize: 10)
        contentView.addSubview(playerDeathsTextField)
        yOffset -= 24

        // Tank status bars (vertical)
        let barWidth: CGFloat = 20
        let barHeight: CGFloat = 80
        let barSpacing: CGFloat = 6
        let barStartX: CGFloat = 10

        playerShellsStatusBar = createVerticalStatusBar(in: contentView, x: barStartX, y: yOffset - barHeight, width: barWidth, height: barHeight, label: "S")
        playerMinesStatusBar = createVerticalStatusBar(in: contentView, x: barStartX + barWidth + barSpacing, y: yOffset - barHeight, width: barWidth, height: barHeight, label: "M")
        playerArmourStatusBar = createVerticalStatusBar(in: contentView, x: barStartX + 2 * (barWidth + barSpacing), y: yOffset - barHeight, width: barWidth, height: barHeight, label: "A")
        playerTreesStatusBar = createVerticalStatusBar(in: contentView, x: barStartX + 3 * (barWidth + barSpacing), y: yOffset - barHeight, width: barWidth, height: barHeight, label: "T")

        panel.contentView = contentView
        self.statusPanel = panel
    }

    private func createStatusImageGrid(in container: NSView, yOffset: inout CGFloat, label: String) -> [NSImageView] {
        let labelField = NSTextField(labelWithString: label)
        labelField.frame = NSRect(x: 10, y: yOffset - 14, width: 80, height: 14)
        labelField.font = NSFont.systemFont(ofSize: 10)
        container.addSubview(labelField)
        yOffset -= 18

        var views: [NSImageView] = []
        for row in 0..<4 {
            for col in 0..<4 {
                let imageView = NSImageView(frame: NSRect(
                    x: CGFloat(10 + col * 24),
                    y: yOffset - CGFloat((row + 1) * 24),
                    width: 20,
                    height: 20
                ))
                imageView.imageScaling = .scaleProportionallyUpOrDown
                container.addSubview(imageView)
                views.append(imageView)
            }
        }
        yOffset -= 4 * 24 + 4
        return views
    }

    private func createStatusBar(in container: NSView, y: CGFloat, label: String, type: GSStatusBarType) -> GSStatusBar {
        let labelField = NSTextField(labelWithString: label)
        labelField.frame = NSRect(x: 10, y: y - 2, width: 14, height: 14)
        labelField.font = NSFont.systemFont(ofSize: 9)
        container.addSubview(labelField)

        let bar = GSStatusBar(frame: NSRect(x: 26, y: y, width: 160, height: 10))
        bar.type = type
        container.addSubview(bar)
        return bar
    }

    private func createVerticalStatusBar(in container: NSView, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, label: String) -> GSStatusBar {
        let bar = GSStatusBar(frame: NSRect(x: x, y: y + 14, width: width, height: height))
        bar.type = .vertical
        container.addSubview(bar)

        let labelField = NSTextField(labelWithString: label)
        labelField.frame = NSRect(x: x, y: y, width: width, height: 12)
        labelField.font = NSFont.systemFont(ofSize: 9)
        labelField.alignment = .center
        container.addSubview(labelField)

        return bar
    }

    // MARK: - Allegiance Panel

    private func createAllegiancePanel(controller: GSXBoloController) {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 250, height: 300),
            styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.title = NSLocalizedString("Allegiance", comment: "")
        panel.setFrameAutosaveName("AllegiancePanel")
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true

        let hostingView = NSHostingView(rootView: AllegianceView(model: allegianceModel))
        panel.contentView = hostingView

        self.allegiancePanel = panel
    }

    // MARK: - Messages Panel

    private func createMessagesPanel(controller: GSXBoloController) {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
            styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.title = NSLocalizedString("Messages", comment: "")
        panel.setFrameAutosaveName("MessagesPanel")
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true

        let contentView = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        contentView.autoresizingMask = [.width, .height]

        // Messages text view in scroll view
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 40, width: 400, height: 160))
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        let textView = NSTextView(frame: scrollView.contentView.bounds)
        textView.autoresizingMask = [.width, .height]
        textView.isEditable = false
        textView.isSelectable = true
        textView.backgroundColor = .textBackgroundColor
        textView.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        scrollView.documentView = textView
        contentView.addSubview(scrollView)
        self.messagesTextView = textView

        // Message input field
        messageTextField = NSTextField(frame: NSRect(x: 80, y: 8, width: 310, height: 22))
        messageTextField.autoresizingMask = [.width]
        messageTextField.placeholderString = NSLocalizedString("Type message...", comment: "")
        messageTextField.target = controller
        messageTextField.action = #selector(GSXBoloController.sendMessage(_:))
        contentView.addSubview(messageTextField)

        // Message target matrix (Everyone / Allies / Nearby)
        let cellPrototype = NSButtonCell()
        cellPrototype.setButtonType(.radio)
        cellPrototype.font = NSFont.systemFont(ofSize: 10)

        messageTargetMatrix = NSMatrix(
            frame: NSRect(x: 4, y: 6, width: 72, height: 28),
            mode: .radioModeMatrix,
            prototype: cellPrototype,
            numberOfRows: 1,
            numberOfColumns: 3
        )
        let cells = messageTargetMatrix.cells
        if cells.count >= 3 {
            cells[0].title = "All"
            cells[0].tag = 0
            cells[1].title = "Ally"
            cells[1].tag = 1
            cells[2].title = "Near"
            cells[2].tag = 2
        }
        messageTargetMatrix.target = controller
        messageTargetMatrix.action = #selector(GSXBoloController.messageTarget(_:))
        contentView.addSubview(messageTargetMatrix)

        panel.contentView = contentView
        self.messagesPanel = panel
    }

    // MARK: - Builder Tool Matrix

    private func createBuilderToolMatrix(controller: GSXBoloController) {
        let cellSize = NSSize(width: 32, height: 32)
        let cellPrototype = NSButtonCell()
        cellPrototype.setButtonType(.toggle)
        cellPrototype.imagePosition = .imageOnly
        cellPrototype.isBordered = true
        cellPrototype.bezelStyle = .shadowlessSquare

        let matrix = NSMatrix(
            frame: NSRect(x: 0, y: 0, width: cellSize.width * 6, height: cellSize.height),
            mode: .radioModeMatrix,
            prototype: cellPrototype,
            numberOfRows: 1,
            numberOfColumns: 6
        )
        matrix.cellSize = cellSize
        matrix.intercellSpacing = NSSize(width: 0, height: 0)

        let toolNames = ["BuilderTool0", "BuilderTool1", "BuilderTool2", "BuilderTool3", "BuilderTool4", "BuilderTool5"]
        let cells = matrix.cells
        for i in 0..<min(cells.count, toolNames.count) {
            cells[i].image = NSImage(named: toolNames[i])
            cells[i].tag = i
        }

        matrix.target = controller
        matrix.action = #selector(GSXBoloController.builderTool(_:))

        // Wrap in a view for the toolbar item
        let wrapperView = NSView(frame: NSRect(x: 0, y: 0, width: cellSize.width * 6, height: cellSize.height))
        wrapperView.addSubview(matrix)

        self.builderToolMatrix = matrix
        self.builderToolView = wrapperView
    }

    // MARK: - Main Menu

    func createMainMenu(controller: GSXBoloController) {
        let mainMenu = NSMenu()

        // Application menu
        let appMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        appMenu.addItem(withTitle: NSLocalizedString("About XBolo", comment: ""), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let prefsItem = NSMenuItem(title: NSLocalizedString("Preferences...", comment: ""), action: #selector(GSXBoloController.showPrefs(_:)), keyEquivalent: ",")
        prefsItem.target = controller
        appMenu.addItem(prefsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: NSLocalizedString("Hide XBolo", comment: ""), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(title: NSLocalizedString("Hide Others", comment: ""), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(withTitle: NSLocalizedString("Show All", comment: ""), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: NSLocalizedString("Quit XBolo", comment: ""), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        // File menu
        let fileMenu = NSMenu(title: NSLocalizedString("File", comment: ""))
        let fileMenuItem = NSMenuItem()
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        let newGameItem = NSMenuItem(title: NSLocalizedString("New Game", comment: ""), action: #selector(GSXBoloController.newGame(_:)), keyEquivalent: "n")
        newGameItem.target = controller
        fileMenu.addItem(newGameItem)

        let closeGameItem = NSMenuItem(title: NSLocalizedString("Close Game", comment: ""), action: #selector(GSXBoloController.closeGame(_:)), keyEquivalent: "w")
        closeGameItem.target = controller
        fileMenu.addItem(closeGameItem)

        // Edit menu
        let editMenu = NSMenu(title: NSLocalizedString("Edit", comment: ""))
        let editMenuItem = NSMenuItem()
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        editMenu.addItem(withTitle: NSLocalizedString("Cut", comment: ""), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: NSLocalizedString("Copy", comment: ""), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: NSLocalizedString("Paste", comment: ""), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: NSLocalizedString("Select All", comment: ""), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        // Bolo menu
        let boloMenu = NSMenu(title: "Bolo")
        let boloMenuItem = NSMenuItem()
        boloMenuItem.submenu = boloMenu
        mainMenu.addItem(boloMenuItem)

        let boloWindowItem = NSMenuItem(title: NSLocalizedString("Game Window", comment: ""), action: #selector(GSXBoloController.boloWindow(_:)), keyEquivalent: "0")
        boloWindowItem.target = controller
        boloMenu.addItem(boloWindowItem)

        let statusPanelItem = NSMenuItem(title: NSLocalizedString("Status Panel", comment: ""), action: #selector(GSXBoloController.statusPanel(_:)), keyEquivalent: "1")
        statusPanelItem.target = controller
        boloMenu.addItem(statusPanelItem)

        let allegiancePanelItem = NSMenuItem(title: NSLocalizedString("Allegiance Panel", comment: ""), action: #selector(GSXBoloController.allegiancePanel(_:)), keyEquivalent: "2")
        allegiancePanelItem.target = controller
        boloMenu.addItem(allegiancePanelItem)

        let messagesPanelItem = NSMenuItem(title: NSLocalizedString("Messages Panel", comment: ""), action: #selector(GSXBoloController.messagesPanel(_:)), keyEquivalent: "3")
        messagesPanelItem.target = controller
        boloMenu.addItem(messagesPanelItem)

        boloMenu.addItem(.separator())

        let muteItem = NSMenuItem(title: NSLocalizedString("Mute", comment: ""), action: #selector(GSXBoloController.toggleMute(_:)), keyEquivalent: "")
        muteItem.target = controller
        boloMenu.addItem(muteItem)

        boloMenu.addItem(.separator())

        // Builder tool submenu
        let toolNames = [
            NSLocalizedString("Trees", comment: ""),
            NSLocalizedString("Roads", comment: ""),
            NSLocalizedString("Buildings", comment: ""),
            NSLocalizedString("Pillboxes", comment: ""),
            NSLocalizedString("Mining", comment: ""),
        ]
        let toolKeys = ["1", "2", "3", "4", "5"]
        for i in 0..<toolNames.count {
            let item = NSMenuItem(title: toolNames[i], action: #selector(GSXBoloController.builderToolMenu(_:)), keyEquivalent: toolKeys[i])
            item.target = controller
            item.tag = i
            boloMenu.addItem(item)
        }

        // Players menu
        let playersMenu = NSMenu(title: NSLocalizedString("Players", comment: ""))
        let playersMenuItem = NSMenuItem()
        playersMenuItem.submenu = playersMenu
        mainMenu.addItem(playersMenuItem)

        // Kick submenu
        let kickMenu = NSMenu(title: NSLocalizedString("Kick Player", comment: ""))
        let kickMenuItem = NSMenuItem(title: NSLocalizedString("Kick Player", comment: ""), action: nil, keyEquivalent: "")
        kickMenuItem.submenu = kickMenu
        playersMenu.addItem(kickMenuItem)
        for i in 0..<16 {
            let item = NSMenuItem(title: "Player \(i)", action: #selector(GSXBoloController.kickPlayer(_:)), keyEquivalent: "")
            item.target = controller
            item.tag = i
            item.isHidden = true
            kickMenu.addItem(item)
        }

        // Ban submenu
        let banMenu = NSMenu(title: NSLocalizedString("Ban Player", comment: ""))
        let banMenuItem = NSMenuItem(title: NSLocalizedString("Ban Player", comment: ""), action: nil, keyEquivalent: "")
        banMenuItem.submenu = banMenu
        playersMenu.addItem(banMenuItem)
        for i in 0..<16 {
            let item = NSMenuItem(title: "Player \(i)", action: #selector(GSXBoloController.banPlayer(_:)), keyEquivalent: "")
            item.target = controller
            item.tag = i
            item.isHidden = true
            banMenu.addItem(item)
        }

        // Unban submenu
        let unbanMenu = NSMenu(title: NSLocalizedString("Unban Player", comment: ""))
        unbanMenu.delegate = controller
        let unbanMenuItem = NSMenuItem(title: NSLocalizedString("Unban Player", comment: ""), action: nil, keyEquivalent: "")
        unbanMenuItem.submenu = unbanMenu
        playersMenu.addItem(unbanMenuItem)

        // Control menu
        let controlMenu = NSMenu(title: NSLocalizedString("Control", comment: ""))
        let controlMenuItem = NSMenuItem()
        controlMenuItem.submenu = controlMenu
        mainMenu.addItem(controlMenuItem)

        let pauseResumeItem = NSMenuItem(title: NSLocalizedString("Pause / Resume", comment: ""), action: #selector(GSXBoloController.gamePauseResumeMenu(_:)), keyEquivalent: "")
        pauseResumeItem.target = controller
        controlMenu.addItem(pauseResumeItem)

        let toggleJoinItem = NSMenuItem(title: NSLocalizedString("Allow Joining", comment: ""), action: #selector(GSXBoloController.toggleJoin(_:)), keyEquivalent: "")
        toggleJoinItem.target = controller
        controlMenu.addItem(toggleJoinItem)

        controlMenu.addItem(.separator())

        let bonjourBroadcastItem = NSMenuItem(title: NSLocalizedString("Bonjour Broadcast", comment: ""), action: #selector(GSXBoloController.hostToggleBonjourBroadcast(_:)), keyEquivalent: "")
        bonjourBroadcastItem.target = controller
        controlMenu.addItem(bonjourBroadcastItem)

        // Window menu
        let windowMenu = NSMenu(title: NSLocalizedString("Window", comment: ""))
        let windowMenuItem = NSMenuItem()
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        windowMenu.addItem(withTitle: NSLocalizedString("Minimize", comment: ""), action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: NSLocalizedString("Zoom", comment: ""), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }
}
