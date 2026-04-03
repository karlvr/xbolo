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

    // MARK: - Settings Window

    private func createPreferencesWindow(controller: GSXBoloController) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 380),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: true
        )
        window.title = NSLocalizedString("Settings", comment: "")
        window.setFrameAutosaveName("PreferencesWindow")
        window.isReleasedWhenClosed = false
        window.center()

        let hostingView = NSHostingView(rootView: PreferencesView(model: preferencesModel))
        window.contentView = hostingView

        self.preferencesWindow = window
    }

    // MARK: - Status Panel

    private func createStatusPanel(controller: GSXBoloController) {
        // The status panel is now rendered in SwiftUI (StatusPanelView).
        // We still create AppKit views for the controller to update directly,
        // but they're not displayed — BoloGameState.shared drives the SwiftUI view.

        // Create placeholder AppKit views that the controller writes to
        // (the controller updates both these AND BoloGameState.shared)
        playerStatusImageViews = (0..<16).map { _ in NSImageView() }
        pillStatusImageViews = (0..<16).map { _ in NSImageView() }
        baseStatusImageViews = (0..<16).map { _ in NSImageView() }
        builderStatusView = GSBuilderStatusView(frame: .zero)
        playerKillsTextField = NSTextField(labelWithString: "0")
        playerDeathsTextField = NSTextField(labelWithString: "0")
        playerShellsStatusBar = GSStatusBar(frame: .zero)
        playerShellsStatusBar.type = .vertical
        playerMinesStatusBar = GSStatusBar(frame: .zero)
        playerMinesStatusBar.type = .vertical
        playerArmourStatusBar = GSStatusBar(frame: .zero)
        playerArmourStatusBar.type = .vertical
        playerTreesStatusBar = GSStatusBar(frame: .zero)
        playerTreesStatusBar.type = .vertical
        baseShellsStatusBar = GSStatusBar(frame: .zero)
        baseShellsStatusBar.type = .horizontal
        baseMinesStatusBar = GSStatusBar(frame: .zero)
        baseMinesStatusBar.type = .horizontal
        baseArmourStatusBar = GSStatusBar(frame: .zero)
        baseArmourStatusBar.type = .horizontal

        // Create the floating panel (hidden — status is now inline in main window)
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 198, height: 274),
            styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.title = NSLocalizedString("Status", comment: "")
        panel.setFrameAutosaveName("StatusPanel")
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        self.statusPanel = panel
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

        // Vertical column: 6 rows x 1 column
        let matrix = NSMatrix(
            frame: NSRect(x: 0, y: 0, width: cellSize.width, height: cellSize.height * 6),
            mode: .radioModeMatrix,
            prototype: cellPrototype,
            numberOfRows: 6,
            numberOfColumns: 1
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

        let wrapperView = NSView(frame: NSRect(x: 0, y: 0, width: cellSize.width, height: cellSize.height * 6))
        wrapperView.addSubview(matrix)

        self.builderToolMatrix = matrix
        self.builderToolView = wrapperView
    }

    // MARK: - Main Menu

    func createMainMenu(controller: GSXBoloController) {
        let mainMenu = NSMenu()

        func item(_ title: String, action: Selector?, key: String = "", mods: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
            let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
            mi.keyEquivalentModifierMask = mods
            mi.target = target
            return mi
        }

        // Application menu
        let appMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        appMenu.addItem(item("About XBolo", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Settings\u{2026}", action: #selector(GSXBoloController.showPrefs(_:)), key: ",", target: controller))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Hide XBolo", action: #selector(NSApplication.hide(_:)), key: "h"))
        appMenu.addItem(item("Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), key: "h", mods: [.command, .option]))
        appMenu.addItem(item("Show All", action: #selector(NSApplication.unhideAllApplications(_:))))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Quit XBolo", action: #selector(NSApplication.terminate(_:)), key: "q"))

        // File menu
        let fileMenu = NSMenu(title: "File")
        let fileMenuItem = NSMenuItem()
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        fileMenu.addItem(item("New Game\u{2026}", action: #selector(GSXBoloController.newGame(_:)), key: "n", target: controller))
        fileMenu.addItem(.separator())
        fileMenu.addItem(item("Close Window", action: #selector(NSWindow.performClose(_:)), key: "w"))
        fileMenu.addItem(item("Close Game", action: #selector(GSXBoloController.closeGame(_:)), key: "W", mods: [.command, .shift], target: controller))

        // Edit menu
        let editMenu = NSMenu(title: "Edit")
        let editMenuItem = NSMenuItem()
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        editMenu.addItem(item("Undo", action: Selector(("undo:")), key: "z"))
        editMenu.addItem(item("Redo", action: Selector(("redo:")), key: "Z", mods: [.command, .shift]))
        editMenu.addItem(.separator())
        editMenu.addItem(item("Cut", action: #selector(NSText.cut(_:)), key: "x"))
        editMenu.addItem(item("Copy", action: #selector(NSText.copy(_:)), key: "c"))
        editMenu.addItem(item("Paste", action: #selector(NSText.paste(_:)), key: "v"))
        editMenu.addItem(item("Select All", action: #selector(NSText.selectAll(_:)), key: "a"))

        // Bolo menu
        let boloMenu = NSMenu(title: "Bolo")
        let boloMenuItem = NSMenuItem()
        boloMenuItem.submenu = boloMenu
        mainMenu.addItem(boloMenuItem)

        boloMenu.addItem(item("Main Window", action: #selector(GSXBoloController.boloWindow(_:)), key: "0", target: controller))
        boloMenu.addItem(item("Status", action: #selector(GSXBoloController.statusPanel(_:)), key: "s", target: controller))
        boloMenu.addItem(item("Allegiance", action: #selector(GSXBoloController.allegiancePanel(_:)), key: "l", target: controller))
        boloMenu.addItem(item("Messages", action: #selector(GSXBoloController.messagesPanel(_:)), key: "m", target: controller))
        boloMenu.addItem(.separator())

        boloMenu.addItem(item("Tank Center", action: #selector(GSXBoloController.tankCenter(_:)), target: controller))
        boloMenu.addItem(item("Pill Center", action: #selector(GSXBoloController.pillCenter(_:)), target: controller))
        boloMenu.addItem(item("Zoom In", action: #selector(GSXBoloController.zoomIn(_:)), key: "+", target: controller))
        boloMenu.addItem(item("Zoom Out", action: #selector(GSXBoloController.zoomOut(_:)), key: "-", target: controller))
        boloMenu.addItem(.separator())

        let muteItem = item("Mute", action: #selector(GSXBoloController.toggleMute(_:)), key: "M", mods: [.command, .shift], target: controller)
        boloMenu.addItem(muteItem)
        boloMenu.addItem(.separator())

        // Builder tools (⌘1–5)
        let toolNames = ["Tree", "Road", "Wall", "Pill", "Mine"]
        for i in 0..<toolNames.count {
            let ti = item(toolNames[i], action: #selector(GSXBoloController.builderToolMenu(_:)), key: "\(i + 1)", target: controller)
            ti.tag = i
            boloMenu.addItem(ti)
        }

        // Players menu
        let playersMenu = NSMenu(title: "Players")
        let playersMenuItem = NSMenuItem()
        playersMenuItem.submenu = playersMenu
        mainMenu.addItem(playersMenuItem)

        let kickMenu = NSMenu(title: "Kick Player")
        let kickMenuItem = NSMenuItem(title: "Kick Player", action: nil, keyEquivalent: "")
        kickMenuItem.submenu = kickMenu
        playersMenu.addItem(kickMenuItem)
        for i in 0..<16 {
            let ki = item("Player \(i)", action: #selector(GSXBoloController.kickPlayer(_:)), target: controller)
            ki.tag = i; ki.isHidden = true
            kickMenu.addItem(ki)
        }

        let banMenu = NSMenu(title: "Ban Player")
        let banMenuItem = NSMenuItem(title: "Ban Player", action: nil, keyEquivalent: "")
        banMenuItem.submenu = banMenu
        playersMenu.addItem(banMenuItem)
        for i in 0..<16 {
            let bi = item("Player \(i)", action: #selector(GSXBoloController.banPlayer(_:)), target: controller)
            bi.tag = i; bi.isHidden = true
            banMenu.addItem(bi)
        }

        let unbanMenu = NSMenu(title: "Unban Player")
        unbanMenu.delegate = controller
        let unbanMenuItem = NSMenuItem(title: "Unban Player", action: nil, keyEquivalent: "")
        unbanMenuItem.submenu = unbanMenu
        playersMenu.addItem(unbanMenuItem)

        // Control menu
        let controlMenu = NSMenu(title: "Control")
        let controlMenuItem = NSMenuItem()
        controlMenuItem.submenu = controlMenu
        mainMenu.addItem(controlMenuItem)

        controlMenu.addItem(item("Pause / Resume", action: #selector(GSXBoloController.gamePauseResumeMenu(_:)), key: ".", target: controller))
        controlMenu.addItem(item("Allow Joining", action: #selector(GSXBoloController.toggleJoin(_:)), key: "d", target: controller))
        controlMenu.addItem(.separator())
        controlMenu.addItem(item("Bonjour Broadcast", action: #selector(GSXBoloController.hostToggleBonjourBroadcast(_:)), target: controller))

        // Window menu
        let windowMenu = NSMenu(title: "Window")
        let windowMenuItem = NSMenuItem()
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        windowMenu.addItem(item("Minimize", action: #selector(NSWindow.miniaturize(_:)), key: "m"))
        windowMenu.addItem(item("Zoom", action: #selector(NSWindow.performZoom(_:))))
        NSApp.windowsMenu = windowMenu

        // Help menu
        let helpMenu = NSMenu(title: "Help")
        let helpMenuItem = NSMenuItem()
        helpMenuItem.submenu = helpMenu
        mainMenu.addItem(helpMenuItem)

        helpMenu.addItem(item("XBolo Help", action: #selector(NSApplication.showHelp(_:)), key: "?"))

        NSApp.mainMenu = mainMenu
    }
}
