import Cocoa
import AVFoundation
import TCMPortMapper

// MARK: - Constants

private enum GSServerSource: Int {
    case tracker = 0
    case bonjour
}

// UserDefaults keys
private let GSHostMapKey                    = "GSHostMapString"
private let GSHostUPnPKey                   = "GSHostUPnPBool"
private let GSHostPortKey                   = "GSHostPortNumber"
private let GSHostUsePasswordKey            = "GSHostPasswordBool"
private let GSHostPasswordKey               = "GSHostPasswordString"
private let GSHostUseTimeLimitKey           = "GSHostTimeLimitBool"
private let GSHostTimeLimitKey              = "GSHostTimeLimitString"
private let GSHostHiddenMinesKey            = "GSHostHiddenMinesBool"
private let GSHostTrackerKey                = "GSHostTrackerBool"
private let GSHostBonjourBroadcastKey       = "GSHostBonjourBroadcastBool"
private let GSHostGameTypeKey               = "GSHostGameTypeNumber"
private let GSHostDominationTypeKey         = "GSHostDominationTypeNumber"
private let GSHostDominationBaseControlKey  = "GSHostDominationBaseControlString"
private let GSJoinAddressKey                = "GSJoinAddressString"
private let GSJoinPortKey                   = "GSJoinPortNumber"
private let GSJoinHasPasswordKey            = "GSJoinPasswordBool"
private let GSJoinPasswordKey               = "GSJoinPasswordString"
private let GSTrackerKey                    = "GSTrackerString"

private let GSPrefPaneIdentifierKey         = "GSPrefPaneIdentifierString"
private let GSPlayerNameStringKey           = "GSPlayerNameString"
private let GSKeyConfigDictKey              = "GSKeyConfigDict"
private let GSAutoSlowdownKey               = "GSAutoSlowdownBool"
private let GSAccelerate                    = "GSAccelerateString"
private let GSBrake                         = "GSBrakeString"
private let GSTurnLeft                      = "GSTurnLeftString"
private let GSTurnRight                     = "GSTurnRightString"
private let GSLayMine                       = "GSLayMineString"
private let GSShoot                         = "GSShootString"
private let GSIncreaseAim                   = "GSIncreaseAimString"
private let GSDecreaseAim                   = "GSDecreaseAimString"
private let GSUp                            = "GSUpString"
private let GSDown                          = "GSDownString"
private let GSLeft                          = "GSLeftString"
private let GSRight                         = "GSRightString"
private let GSTankView                      = "GSTankViewString"
private let GSPillView                      = "GSPillViewString"

private let GSMuteKey                       = "GSMuteBool"

private let GSBuilderToolKey                = "GSBuilderToolInteger"

private let GSKeyConfigImage: NSImage.Name  = "KeyConfig"

// Toolbar identifier for pref pane persistence (still used for UserDefaults key compatibility)
private let GSToolbarPlayerInfoItemIdentifier                               = NSToolbarItem.Identifier("GSToolbarPlayerInfoItemIdentifier")
private let GSToolbarKeyConfigItemIdentifier                                = NSToolbarItem.Identifier("GSToolbarKeyConfigItemIdentifier")

// The status panel is now a column in the game window. A new key keeps a value
// from the old floating panel from hiding the column.
private let GSShowAllegianceKey             = "GSShowAllegianceBool"
private let GSShowMessagesKey               = "GSShowMessagesBool"

// Tracker table column identifiers
private let GSSourceColumn     = NSUserInterfaceItemIdentifier("GSSourceColumn")
private let GSHostPlayerColumn = NSUserInterfaceItemIdentifier("GSHostPlayerColumn")
private let GSMapNameColumn    = NSUserInterfaceItemIdentifier("GSMapNameColumn")
private let GSPlayersColumn    = NSUserInterfaceItemIdentifier("GSPlayersColumn")
private let GSPasswordColumn   = NSUserInterfaceItemIdentifier("GSPasswordColumn")
private let GSAllowJoinColumn  = NSUserInterfaceItemIdentifier("GSAllowJoinColumn")
private let GSPausedColumn     = NSUserInterfaceItemIdentifier("GSPausedColumn")
private let GSHostnameColumn   = NSUserInterfaceItemIdentifier("GSHostnameColumn")
private let GSPortColumn       = NSUserInterfaceItemIdentifier("GSPortColumn")
private let GSNetServiceKey    = "NetService"

private let GSMessageTargetKey              = "GSMessageTarget"
private let GSDisableBonjourKey             = "GSDisableBonjour"

/// The key code of Return (kVK_Return).
private let returnKeyCode: UInt16 = 36

/// The zoom of the map: a step that the player chooses with Zoom In and Zoom
/// Out, times the scale of the game window.
///
/// At the default step the map has the scale of the window, so a tile is 32
/// points in a large window and 16 points in a small window.
private struct MapZoom: Equatable {
    /// The zoom steps, relative to the window scale.
    private static let steps: [CGFloat] = [0.25, 0.375, 0.5, 0.75, 1.0, 1.5]
    private static let defaultStep = 4

    private var step = defaultStep
    /// The map scale that the game window layout selects.
    var windowScale: CGFloat = 2

    /// The zoom to give to the map view.
    var factor: CGFloat {
        Self.steps[step] * windowScale
    }

    mutating func zoomIn() {
        step = min(step + 1, Self.steps.count - 1)
    }

    mutating func zoomOut() {
        step = max(step - 1, 0)
    }

    /// Goes back to the default step. The window scale does not change.
    mutating func reset() {
        step = Self.defaultStep
    }
}

// MARK: - Fatal Error Helper

/// Call when a C function returns an error that should be fatal.
/// Shows an alert and exits, matching the original ObjC TRY/CLEANUP/exit(EXIT_FAILURE) pattern.
private func boloFatalError(_ message: String, file: String = #file, line: Int = #line) -> Never {
    let filename = (file as NSString).lastPathComponent
    NSLog("FATAL ERROR at %@:%d: %@", filename, line, message)

    if Thread.isMainThread {
        let alert = NSAlert()
        alert.messageText = "Fatal Error"
        alert.informativeText = "\(message)\n\n\(filename):\(line)"
        alert.alertStyle = .critical
        alert.runModal()
    }

    exit(EXIT_FAILURE)
}

/// Guard wrapper for C functions that return -1 on error (lockclient, unlockclient, etc.)
@discardableResult
private func boloGuard(_ result: Int32, _ message: String = "C function failed", file: String = #file, line: Int = #line) -> Int32 {
    if result != 0 {
        boloFatalError("\(message): errno=\(errno)", file: file, line: line)
    }
    return result
}

// MARK: - AVAudioPlayer Extension

private extension AVAudioPlayer {
    static func soundNamed(_ name: String) -> AVAudioPlayer? {
        guard let asset = NSDataAsset(name: "Sounds/" + name) else { return nil }
        return try? AVAudioPlayer(data: asset.data, fileTypeHint: asset.typeIdentifier)
    }

    func duplicate() -> AVAudioPlayer? {
        guard let data = self.data else { return nil }
        return try? AVAudioPlayer(data: data)
    }
}

// MARK: - Static tracker list

private var trackerlist = ListNode()

// MARK: - Global State (accessible from BoloCallbacks.m via BoloGlobals class)

/// Container for global state shared between Swift and ObjC callback code.
@objc class BoloGlobals: NSObject {
    @objc static weak var controller: GSXBoloController?
    @objc static var muteGlobal: Bool = false

    @objc static var bubblessounds: [AVAudioPlayer] = []
    @objc static var builderdeathsounds: [AVAudioPlayer] = []
    @objc static var buildsounds: [AVAudioPlayer] = []
    @objc static var sinksounds: [AVAudioPlayer] = []
    @objc static var superboomsounds: [AVAudioPlayer] = []
    @objc static var explosionsounds: [AVAudioPlayer] = []
    @objc static var farbuildsounds: [AVAudioPlayer] = []
    @objc static var farbuilderdeathsounds: [AVAudioPlayer] = []
    @objc static var farexplosionsounds: [AVAudioPlayer] = []
    @objc static var farhittanksounds: [AVAudioPlayer] = []
    @objc static var farhitterrainsounds: [AVAudioPlayer] = []
    @objc static var farhittreesounds: [AVAudioPlayer] = []
    @objc static var farshotsounds: [AVAudioPlayer] = []
    @objc static var farsinksounds: [AVAudioPlayer] = []
    @objc static var farsuperboomsounds: [AVAudioPlayer] = []
    @objc static var fartreesounds: [AVAudioPlayer] = []
    @objc static var minesounds: [AVAudioPlayer] = []
    @objc static var msgreceivedsounds: [AVAudioPlayer] = []
    @objc static var pillshotsounds: [AVAudioPlayer] = []
    @objc static var hittanksounds: [AVAudioPlayer] = []
    @objc static var tankshotsounds: [AVAudioPlayer] = []
    @objc static var hitterrainsounds: [AVAudioPlayer] = []
    @objc static var hittreesounds: [AVAudioPlayer] = []
    @objc static var treesounds: [AVAudioPlayer] = []
}

// MARK: - setKey helper

private func setKey(_ dict: NSMutableDictionary, _ win: NSWindow, _ field: GSKeyCodeField, _ newObject: String) -> Bool {
    let key = field.stringValue
    if let existing = dict[key] {
        let alert = NSAlert()
        alert.messageText = NSLocalizedString("There is a key conflict.", comment: "There is a key conflict")
        alert.informativeText = String(format: NSLocalizedString("There is a conflict with %@ and %@.  Change one of them.", comment: "There is a conflict with %@ and %@.  Change one of them."), existing as! CVarArg, newObject)
        alert.beginSheetModal(for: win) { _ in }
        return true // conflict
    } else {
        dict[key] = newObject
        return false // no conflict
    }
}

// MARK: - C Fixed-Size Array Access Helpers
//
// C fixed-size arrays are imported into Swift as tuples.
// These helpers allow subscript-style access via UnsafePointer reinterpretation.
// The C structs and their accessor functions are defined in BoloAccessors.h.


// MARK: - GSXBoloController

@objc class GSXBoloController: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSMenuItemValidation {

    // MARK: - Window Manager and Models

    private var windowManager: BoloWindowManager!
    private var newGameModel: NewGameModel { windowManager.newGameModel }
    private var joinProgressModel: JoinProgressModel { windowManager.joinProgressModel }
    private var preferencesModel: PreferencesModel { windowManager.preferencesModel }
    private var allegianceModel: AllegianceModel { windowManager.allegianceModel }
    private var mainViewModel: BoloMainViewModel { windowManager.mainViewModel }

    // MARK: - Window Properties (programmatic, formerly IBOutlets)

    var newGameWindow: NSWindow!
    var boloWindow: NSWindow!
    var joinProgressWindow: NSWindow!
    var preferencesWindow: NSWindow!
    var allegiancePanel: NSPanel!
    var messagesPanel: NSPanel!

    // Main View
    @objc var boloView: (NSView & GSBoloViewProtocol)! {
        didSet {
            boloView?.zoom(to: mapZoom.factor)
        }
    }

    private var mapZoom = MapZoom() {
        didSet {
            if mapZoom != oldValue {
                boloView?.zoom(to: mapZoom.factor)
            }
        }
    }

    // Allegiance panel (lazily resolved from allegiance model)
    var playerInfoTableView: NSTableView? {
        return allegianceModel.playerInfoTableView
    }

    // Messages panel
    var messagesTextView: NSTextView!
    var messageTextField: NSTextField!
    var messageTargetMatrix: NSMatrix!

    // MARK: - Properties

    private var hostMapURL: URL?
    private var defaultHostMapURL: URL?
    private var hostPortNumber: UInt16 = 0
    private var hostPasswordBool: Bool = false
    private var hostUPnPBool: Bool = false
    private var hostPasswordString: String = ""
    private var hostTimeLimitBool: Bool = false
    private var hostTimeLimitString: String = ""
    private var hostHiddenMinesBool: Bool = false
    private var hostTrackerBool: Bool = false
    private var hostGameTypeNumber: Int32 = 0
    private var hostDominationTypeNumber: Int32 = 0
    private var hostDominationBaseControlString: String = ""

    private var showAllegianceBool: Bool = false
    private var showMessagesBool: Bool = false

    private var joinAddressString: String = ""
    private var joinPortNumber: UInt16 = 0
    private var joinPasswordBool: Bool = false
    private var joinTrackerBool: Bool = false
    private var joinPasswordString: String = ""
    private var joinTrackerArray: [NSDictionary] = []

    private var trackerString: String = ""

    // Toolbar removed — settings uses SwiftUI TabView, game has no toolbar
    private var playerNameString: String = ""
    private var keyConfigDict: NSDictionary = [:]
    private var autoSlowdownBool: Bool = false

    private var builderToolInt: Int32 = 0
    private var playerInfoArray: [NSMutableDictionary] = []
    private var messageTargetInt: Int32 = 0

    // Builder tools now in SwiftUI left strip; zoom/center in Bolo menu


    private var portMapper: TCMPortMapper!

    private var robotLock: NSLock?
    /// The robot that controls the tank, or nil for manual control. Only the main
    /// thread changes it, with `setRobot(_:)`. Other threads must have
    /// `robotLock` while they use it.
    private var robot: GSRobot?
    /// The robot players that this app added to the current game.
    private let robotPlayers = RobotPlayers()
    /// The Robots menu, which lists the robot players at its end.
    private var robotsMenu: NSMenu?
    /// The tag of the menu items that `updateRobotPlayerItems` makes.
    private static let robotPlayerItemTag = 7_001

    private var muteBool: Bool = false

    private var broadcaster: XBoloBonjour!

    /// True when XBolo advertises a hosted game on the local network with
    /// Bonjour. A change starts or stops the advertisement of a running game,
    /// the New Game window shows the new value, and the value persists in the
    /// user defaults.
    @objc var broadcastBonjour: Bool = false {
        didSet {
            // Act only on a change, because each start publishes a new service.
            guard broadcastBonjour != oldValue else { return }
            newGameModel.broadcastBonjour = broadcastBonjour
            UserDefaults.standard.set(broadcastBonjour, forKey: GSHostBonjourBroadcastKey)
            if broadcaster != nil && !broadcastBonjour {
                broadcaster.stopPublishing()
            } else if server.running != 0 && broadcastBonjour {
                broadcaster.startPublishing()
            }
        }
    }

    private var speechSynthesizers: [NSSpeechSynthesizer] = []

    // MARK: - Computed Properties (public interface)

    @objc var hostMap: URL? {
        get { return hostMapURL }
        set { setHostMapInternal(newValue) }
    }

    @objc var hostUPnP: Bool {
        get { return hostUPnPBool }
        set { setHostUPnPInternal(newValue) }
    }

    @objc var hostPort: UInt16 {
        get { return hostPortNumber }
        set { setHostPortInternal(newValue) }
    }

    @objc var hasHostPassword: Bool {
        get { return hostPasswordBool }
        set { setHasHostPasswordInternal(newValue) }
    }

    @objc var hostPassword: String {
        get { return hostPasswordString }
        set { setHostPasswordInternal(newValue) }
    }

    @objc var hasHostTimeLimit: Bool {
        get { return hostTimeLimitBool }
        set { setHasHostTimeLimitInternal(newValue) }
    }

    @objc var hostTimeLimit: String {
        get { return hostTimeLimitString }
        set { setHostTimeLimitInternal(newValue) }
    }

    @objc var hostHiddenMines: Bool {
        get { return hostHiddenMinesBool }
        set { setHostHiddenMinesInternal(newValue) }
    }

    @objc var hostTracker: Bool {
        get { return hostTrackerBool }
        set { setHostTrackerInternal(newValue) }
    }

    @objc var hostGameType: Int32 {
        get { return hostGameTypeNumber }
        set { setHostGameTypeInternal(newValue) }
    }

    @objc var hostDominationType: Int32 {
        get { return hostDominationTypeNumber }
        set { setHostDominationTypeInternal(newValue) }
    }

    @objc var hostDominationBaseControl: String {
        get { return hostDominationBaseControlString }
        set { setHostDominationBaseControlInternal(newValue) }
    }

    @objc var joinAddress: String {
        get { return joinAddressString }
        set { setJoinAddressInternal(newValue) }
    }

    @objc var joinPort: UInt16 {
        get { return joinPortNumber }
        set { setJoinPortInternal(newValue) }
    }

    @objc var joinPasswordEnabled: Bool {
        get { return joinPasswordBool }
        set { setJoinPasswordEnabledInternal(newValue) }
    }

    @objc var joinPassword: String {
        get { return joinPasswordString }
        set { setJoinPasswordInternal(newValue) }
    }

    @objc func requestConnection(toServer servStr: String, port: UInt16, password pass: String?) {
        self.joinPort = port
        self.joinAddress = servStr
        if let pass = pass {
            self.joinPasswordEnabled = true
            self.joinPassword = pass
        } else {
            self.joinPasswordEnabled = false
        }
    }

    @objc var tracker: String {
        get { return trackerString }
        set { setTrackerInternal(newValue) }
    }

    @objc var prefPaneIdentifier: NSToolbarItem.Identifier {
        get {
            return preferencesModel.selectedPane == .keyConfig
                ? GSToolbarKeyConfigItemIdentifier
                : GSToolbarPlayerInfoItemIdentifier
        }
        set { setPrefPaneIdentifierInternal(newValue) }
    }

    @objc var playerName: String {
        get { return playerNameString }
        set { setPlayerNameInternal(newValue) }
    }

    @objc var autoSlowdown: Bool {
        get { return autoSlowdownBool }
        set { setAutoSlowdownInternal(newValue) }
    }

    @objc var showAllegiance: Bool {
        get { return showAllegianceBool }
        set {
            showAllegianceBool = newValue
            UserDefaults.standard.set(newValue, forKey: GSShowAllegianceKey)
        }
    }

    @objc var showMessages: Bool {
        get { return showMessagesBool }
        set {
            showMessagesBool = newValue
            UserDefaults.standard.set(newValue, forKey: GSShowMessagesKey)
        }
    }

    @objc var builderTool: Int32 {
        get { return builderToolInt }
        set { setBuilderToolInternal(newValue) }
    }

    @objc var messageTarget: Int32 {
        get { return messageTargetInt }
        set { setMessageTargetInternal(newValue) }
    }

    @objc var isMuted: Bool {
        return muteBool
    }

    @objc var mute: Bool {
        get { return muteBool }
        set {
            muteBool = newValue
            BoloGlobals.muteGlobal = newValue
            UserDefaults.standard.set(newValue, forKey: GSMuteKey)
        }
    }

    @objc var robotActive: Bool {
        robotLock?.lock()
        let active = robot != nil
        robotLock?.unlock()
        return active
    }

    // MARK: - Setup (replaces awakeFromNib)

    @objc func setupWindows() {
        BoloGlobals.controller = self

        // Create all windows programmatically
        windowManager = BoloWindowManager()
        windowManager.setupAllWindows(controller: self)

        // Wire window references
        newGameWindow = windowManager.newGameWindow
        boloWindow = windowManager.boloWindow
        joinProgressWindow = windowManager.joinProgressWindow
        preferencesWindow = windowManager.preferencesWindow
        allegiancePanel = windowManager.allegiancePanel
        messagesPanel = windowManager.messagesPanel

        // Wire messages panel controls
        messagesTextView = windowManager.messagesTextView
        messageTextField = windowManager.messageTextField
        messageTargetMatrix = windowManager.messageTargetMatrix

        // Wire SwiftUI model callbacks
        wireNewGameModelCallbacks()
        wireJoinProgressModelCallbacks()
        wirePreferencesModelCallbacks()
        wireAllegianceModelCallbacks()

        // Set window delegates
        boloWindow.delegate = self
        allegiancePanel.delegate = self
        messagesPanel.delegate = self

        let defaults = UserDefaults.standard
        if let path = Bundle.main.path(forResource: "DefaultPreferences", ofType: "plist"),
           let defaultPrefs = NSDictionary(contentsOfFile: path) as? [String: Any] {
            defaults.register(defaults: defaultPrefs)
        }

        // Exclude from windows menu
        newGameWindow.isExcludedFromWindowsMenu = true
        boloWindow.isExcludedFromWindowsMenu = true
        allegiancePanel.isExcludedFromWindowsMenu = true
        messagesPanel.isExcludedFromWindowsMenu = true
        preferencesWindow.isExcludedFromWindowsMenu = true

        // Keep panels visible
        allegiancePanel.hidesOnDeactivate = false
        messagesPanel.hidesOnDeactivate = false

        // Init host pane
        self.hostMap = defaults.url(forKey: GSHostMapKey)
        self.hostUPnP = defaults.bool(forKey: GSHostUPnPKey)
        if defaults.bool(forKey: "GSHostPortNumberRandom") {
            self.hostPort = UInt16(arc4random_uniform(40000) + 2000)
        } else {
            self.hostPort = UInt16(defaults.integer(forKey: GSHostPortKey))
        }
        self.hasHostPassword = defaults.bool(forKey: GSHostUsePasswordKey)
        self.hostPassword = defaults.string(forKey: GSHostPasswordKey) ?? ""
        self.hasHostTimeLimit = defaults.bool(forKey: GSHostUseTimeLimitKey)
        self.hostTimeLimit = defaults.string(forKey: GSHostTimeLimitKey) ?? ""
        self.hostHiddenMines = defaults.bool(forKey: GSHostHiddenMinesKey)
        self.hostTracker = defaults.bool(forKey: GSHostTrackerKey)
        self.hostGameType = Int32(defaults.integer(forKey: GSHostGameTypeKey))

        // Load default map
        defaultHostMapURL = Bundle.main.url(forResource: "Everard Island", withExtension: "bmap")
        if hostMapURL == nil, let defaultURL = defaultHostMapURL {
            self.hostMap = defaultURL
            newGameModel.hostMapResetEnabled = false
        } else {
            newGameModel.hostMapResetEnabled = true
        }

        // Init host domination pane
        self.hostDominationType = Int32(defaults.integer(forKey: GSHostDominationTypeKey))
        self.hostDominationBaseControl = defaults.string(forKey: GSHostDominationBaseControlKey) ?? ""

        // Init join pane
        self.joinAddress = defaults.string(forKey: GSJoinAddressKey) ?? ""
        self.joinPort = UInt16(defaults.integer(forKey: GSJoinPortKey))
        self.joinPasswordEnabled = defaults.bool(forKey: GSJoinHasPasswordKey)
        self.joinPassword = defaults.string(forKey: GSJoinPasswordKey) ?? ""

        // Init tracker string
        self.tracker = defaults.string(forKey: GSTrackerKey) ?? ""

        // Init pref panes
        self.prefPaneIdentifier = NSToolbarItem.Identifier(defaults.string(forKey: GSPrefPaneIdentifierKey) ?? GSToolbarPlayerInfoItemIdentifier.rawValue)
        self.playerName = defaults.string(forKey: GSPlayerNameStringKey) ?? ""
        self.autoSlowdown = defaults.bool(forKey: GSAutoSlowdownKey)
        revertKeyConfig(self)

        // Init show variables
        self.showAllegiance = defaults.bool(forKey: GSShowAllegianceKey)
        self.showMessages = defaults.bool(forKey: GSShowMessagesKey)

        // Init bolo window
        self.builderTool = Int32(defaults.integer(forKey: GSBuilderToolKey))

        // Init allegiance panel
        playerInfoArray = []

        // Init messages panel
        self.messageTarget = Int32(defaults.integer(forKey: GSMessageTargetKey))

        // Init key config
        setKeyConfigDict(defaults.dictionary(forKey: GSKeyConfigDictKey) as NSDictionary?)

        // Schedule refresh timer
        let refreshTimer = Timer(timeInterval: 0.0625, target: self, selector: #selector(refresh(_:)), userInfo: nil, repeats: true)
        RunLoop.current.add(refreshTimer, forMode: .common)

        // Init sound
        self.mute = defaults.bool(forKey: GSMuteKey)

        // Allocate sounds
        loadSounds()

        speechSynthesizers = [NSSpeechSynthesizer(), NSSpeechSynthesizer()]

        mapZoom.reset()

        // TCMPortMapper
        portMapper = TCMPortMapper.shared
        portMapper.userID = String(format: "%d", getpid())

        // Set up robots menu
        robotLock = NSLock()
        setupRobotsMenu()

        // Register for Bonjour Services
        broadcaster = XBoloBonjour()
        broadcaster.gameInfoBlock = { [weak self] gameInfo in
            guard let self = self else { return }

            let toSet: NSDictionary = [
                GSHostPlayerColumn.rawValue: gameInfo.playerName,
                GSMapNameColumn.rawValue: gameInfo.mapName,
                GSPlayersColumn.rawValue: gameInfo.playerCount,
                GSPasswordColumn.rawValue: gameInfo.passReq,
                GSAllowJoinColumn.rawValue: gameInfo.canJoin,
                GSPausedColumn.rawValue: gameInfo.paused,
                GSHostnameColumn.rawValue: gameInfo.hostName,
                GSPortColumn.rawValue: gameInfo.port,
                GSSourceColumn.rawValue: NSNumber(value: GSServerSource.bonjour.rawValue),
                GSNetServiceKey: gameInfo.service
            ]

            var newTrackArr = self.joinTrackerArray
            if let idx = newTrackArr.firstIndex(where: { $0[GSNetServiceKey] as AnyObject === gameInfo.service }) {
                newTrackArr[idx] = toSet
            } else {
                newTrackArr.append(toSet)
            }
            self.setJoinTrackerArray(newTrackArr)
        }
        broadcaster.gameInfoRemovedBlock = { [weak self] service in
            guard let self = self else { return }

            if let idx = self.joinTrackerArray.firstIndex(where: { ($0[GSNetServiceKey] as AnyObject).isEqual(service) }) {
                self.joinTrackerArray.remove(at: idx)
                self.setJoinTrackerArray(self.joinTrackerArray)
            }
        }

        if !defaults.bool(forKey: GSDisableBonjourKey) {
            broadcaster.startListening()
        }

        // GSDisableBonjour turns off all Bonjour use, so it overrides the saved
        // broadcast choice.
        broadcastBonjour = !defaults.bool(forKey: GSDisableBonjourKey)
            && defaults.bool(forKey: GSHostBonjourBroadcastKey)
        newGameModel.bonjourListen = broadcaster.isListening

        // Set the game window content last, because the map view and the
        // builder tool strip use the state that this method sets up.
        boloWindow.contentView = BoloMainView.makeHostingView(controller: self, model: mainViewModel)
        updateWindowScale()
    }

    // MARK: - Sound Loading

    private func loadSounds() {
        func loadSound(_ name: String, count: Int) -> [AVAudioPlayer] {
            guard let sound = AVAudioPlayer.soundNamed(name) else { return [] }
            var arr = [sound]
            for _ in 1..<count {
                if let dup = sound.duplicate() {
                    arr.append(dup)
                }
            }
            return arr
        }

        BoloGlobals.bubblessounds = loadSound("bubbles", count: 1)
        BoloGlobals.buildsounds = loadSound("build", count: 2)
        BoloGlobals.builderdeathsounds = loadSound("builderdeath", count: 2)
        BoloGlobals.explosionsounds = loadSound("explosion", count: 6)
        BoloGlobals.farbuildsounds = loadSound("fbuild", count: 2)
        BoloGlobals.farbuilderdeathsounds = loadSound("fbuilderdeath", count: 2)
        BoloGlobals.farexplosionsounds = loadSound("fexplosion", count: 6)
        BoloGlobals.farhittanksounds = loadSound("fhittank", count: 2)
        BoloGlobals.farhitterrainsounds = loadSound("fhitterrain", count: 2)
        BoloGlobals.farhittreesounds = loadSound("fhittree", count: 2)
        BoloGlobals.farshotsounds = loadSound("fshot", count: 2)
        BoloGlobals.farsinksounds = loadSound("fsink", count: 2)
        BoloGlobals.farsuperboomsounds = loadSound("fsuperboom", count: 2)
        BoloGlobals.fartreesounds = loadSound("ftree", count: 2)
        BoloGlobals.hittanksounds = loadSound("hittank", count: 2)
        BoloGlobals.hitterrainsounds = loadSound("hitterrain", count: 3)
        BoloGlobals.hittreesounds = loadSound("hittree", count: 2)
        BoloGlobals.minesounds = loadSound("mine", count: 2)
        BoloGlobals.msgreceivedsounds = loadSound("msgreceived", count: 3)
        BoloGlobals.pillshotsounds = loadSound("pillshot", count: 6)
        BoloGlobals.sinksounds = loadSound("sink", count: 1)
        BoloGlobals.superboomsounds = loadSound("superboom", count: 1)
        BoloGlobals.tankshotsounds = loadSound("tankshot", count: 5)
        BoloGlobals.treesounds = loadSound("tree", count: 3)
    }

    // MARK: - Model Callback Wiring

    private func wireNewGameModelCallbacks() {
        let model = newGameModel
        model.hostChooseAction = { [weak self] in self?.hostChoose(nil) }
        model.hostResetMapAction = { [weak self] in self?.hostResetMap(nil) }
        model.hostUPnPChanged = { [weak self] in self?.hostUPnPSwitch(nil) }
        model.hostPortAction = { [weak self] in self?.hostPort(nil) }
        model.hostPasswordSwitchChanged = { [weak self] in self?.hostPasswordSwitch(nil) }
        model.hostPasswordAction = { [weak self] in self?.hostPassword(nil) }
        model.hostTimeLimitSwitchChanged = { [weak self] in self?.hostTimeLimitSwitch(nil) }
        model.hostTimeLimitSliderChanged = { [weak self] in self?.hostTimeLimit(nil) }
        model.hostTimeLimitFieldAction = { [weak self] in self?.hostTimeLimitField(nil) }
        model.hostHiddenMinesChanged = { [weak self] in self?.hostHiddenMinesSwitch(nil) }
        model.hostTrackerSwitchChanged = { [weak self] in self?.hostTrackerSwitch(nil) }
        model.trackerAction = { [weak self] in self?.tracker(nil) }
        model.hostGameTypeChanged = { [weak self] in self?.hostGameType(nil) }
        model.hostDominationTypeChanged = { [weak self] in self?.hostDominationType(nil) }
        model.hostDominationBaseControlSliderChanged = { [weak self] in self?.hostDominationBaseControl(nil) }
        model.hostDominationBaseControlFieldAction = { [weak self] in self?.hostDominationBaseControlField(nil) }
        model.hostBonjourBroadcastChanged = { [weak self] in self?.hostBonjourBroadcastSwitch(nil) }
        model.hostOKAction = { [weak self] in self?.hostOK(nil) }
        model.joinAddressAction = { [weak self] in self?.joinAddress(nil) }
        model.joinPortAction = { [weak self] in self?.joinPort(nil) }
        model.joinPasswordSwitchChanged = { [weak self] in self?.joinPasswordSwitch(nil) }
        model.joinPasswordAction = { [weak self] in self?.joinPassword(nil) }
        model.joinTrackerRefreshAction = { [weak self] in self?.joinTrackerRefresh(nil) }
        model.joinToggleBonjourListenAction = { [weak self] in self?.joinToggleBonjourListen(nil) }
        model.joinOKAction = { [weak self] in self?.joinOK(nil) }
        model.cancelAction = { [weak self] in
            self?.newGameWindow.orderOut(nil)
        }
        model.trackerSortDescriptorsChanged = { [weak self] tableView in
            guard let self = self else { return }
            let index = tableView.selectedRowIndexes.first
            var selection: NSDictionary? = nil
            if let index = index, index != NSNotFound {
                selection = self.joinTrackerArray[index]
            }
            self.joinTrackerArray.sort { (a, b) -> Bool in
                for descriptor in tableView.sortDescriptors {
                    guard let key = descriptor.key else { continue }
                    let val1 = a[key] as? String ?? ""
                    let val2 = b[key] as? String ?? ""
                    let cmp = val1.compare(val2)
                    if cmp != .orderedSame {
                        return descriptor.ascending ? cmp == .orderedAscending : cmp == .orderedDescending
                    }
                }
                return false
            }
            self.newGameModel.joinTrackerArray = self.joinTrackerArray
            tableView.reloadData()
            if let selection = selection, let newIndex = self.joinTrackerArray.firstIndex(where: { $0 === selection }) {
                tableView.selectRowIndexes(IndexSet(integer: newIndex), byExtendingSelection: false)
            }
        }
    }

    private func wireJoinProgressModelCallbacks() {
        joinProgressModel.cancelAction = { [weak self] in self?.joinCancel(nil) }
    }

    private func wirePreferencesModelCallbacks() {
        let model = preferencesModel
        model.playerNameAction = { [weak self] in self?.prefPlayerName(nil) }
        model.revertAction = { [weak self] in self?.revertKeyConfig(nil) }
        model.applyAction = { [weak self] in self?.applyKeyConfig(nil) }
        model.cancelAction = { [weak self] in
            guard let self = self else { return }
            self.preferencesModel.restoreSnapshot()
            self.preferencesWindow.orderOut(nil)
        }
        model.doneAction = { [weak self] in
            guard let self = self else { return }
            self.prefPlayerName(nil)
            self.applyKeyConfig(nil)
            self.preferencesWindow.orderOut(nil)
        }
    }

    private func wireAllegianceModelCallbacks() {
        let model = allegianceModel
        model.requestAllianceAction = { [weak self] in self?.requestAlliance(nil) }
        model.leaveAllianceAction = { [weak self] in self?.leaveAlliance(nil) }
        model.selectionChanged = { [weak self] in
            guard let self = self, let tableView = self.playerInfoTableView else { return }
            self.updateTableButtons(tableView)
        }
    }

    // MARK: - Accessor Internal Methods

    private func setHostMapInternal(_ url: URL?) {
        if let url = url {
            hostMapURL = url
            var hostMapName: AnyObject?
            if (try? (url as NSURL).getResourceValue(&hostMapName, forKey: .localizedNameKey)) != nil,
               let name = hostMapName as? String {
                newGameModel.hostMapName = (name as NSString).deletingPathExtension
            } else {
                newGameModel.hostMapName = (url.lastPathComponent as NSString).deletingPathExtension
            }
            UserDefaults.standard.set(url, forKey: GSHostMapKey)
        } else {
            hostMapURL = nil
            newGameModel.hostMapName = ""
        }
        newGameModel.hostMapResetEnabled = hostMapURL != defaultHostMapURL
    }

    private func setHostUPnPInternal(_ aBool: Bool) {
        hostUPnPBool = aBool
        newGameModel.hostUPnP = aBool
        UserDefaults.standard.set(aBool, forKey: GSHostUPnPKey)
    }

    private func setHostPortInternal(_ aNumber: UInt16) {
        hostPortNumber = aNumber
        newGameModel.hostPortString = "\(aNumber)"
        UserDefaults.standard.set(Int(aNumber), forKey: GSHostPortKey)
    }

    private func setHasHostPasswordInternal(_ aBool: Bool) {
        hostPasswordBool = aBool
        newGameModel.hostPasswordEnabled = aBool
        UserDefaults.standard.set(aBool, forKey: GSHostUsePasswordKey)
    }

    private func setHostPasswordInternal(_ aString: String) {
        hostPasswordString = aString
        newGameModel.hostPassword = aString
        UserDefaults.standard.set(aString, forKey: GSHostPasswordKey)
    }

    private func setHasHostTimeLimitInternal(_ aBool: Bool) {
        hostTimeLimitBool = aBool
        newGameModel.hostTimeLimitEnabled = aBool
        UserDefaults.standard.set(aBool, forKey: GSHostUseTimeLimitKey)
    }

    private func setHostTimeLimitInternal(_ aString: String) {
        let (hours, minutes, seconds) = parseTimeString(aString)
        hostTimeLimitString = aString
        newGameModel.hostTimeLimitSliderValue = Double(hours * 3600 + minutes * 60 + seconds)
        newGameModel.hostTimeLimitString = aString
        UserDefaults.standard.set(aString, forKey: GSHostTimeLimitKey)
    }

    private func setHostHiddenMinesInternal(_ aBool: Bool) {
        hostHiddenMinesBool = aBool
        newGameModel.hostHiddenMines = aBool
        UserDefaults.standard.set(aBool, forKey: GSHostHiddenMinesKey)
    }

    private func setHostTrackerInternal(_ aBool: Bool) {
        hostTrackerBool = aBool
        newGameModel.hostTrackerEnabled = aBool
        UserDefaults.standard.set(aBool, forKey: GSHostTrackerKey)
    }

    private func setHostGameTypeInternal(_ aNumber: Int32) {
        hostGameTypeNumber = aNumber
        newGameModel.hostGameType = aNumber
        UserDefaults.standard.set(Int(aNumber), forKey: GSHostGameTypeKey)
    }

    private func setHostDominationTypeInternal(_ aNumber: Int32) {
        hostDominationTypeNumber = aNumber
        newGameModel.hostDominationType = aNumber
        UserDefaults.standard.set(Int(aNumber), forKey: GSHostDominationTypeKey)
    }

    private func setHostDominationBaseControlInternal(_ aString: String) {
        let (hours, minutes, seconds) = parseTimeString(aString)
        hostDominationBaseControlString = aString
        newGameModel.hostDominationBaseControlSliderValue = Double(hours * 3600 + minutes * 60 + seconds)
        newGameModel.hostDominationBaseControlString = aString
        UserDefaults.standard.set(aString, forKey: GSHostDominationBaseControlKey)
    }

    private func setJoinAddressInternal(_ aString: String) {
        joinAddressString = aString
        newGameModel.joinAddress = aString
        UserDefaults.standard.set(aString, forKey: GSJoinAddressKey)
    }

    private func setJoinPortInternal(_ aNumber: UInt16) {
        joinPortNumber = aNumber
        newGameModel.joinPortString = "\(aNumber)"
        UserDefaults.standard.set(Int(aNumber), forKey: GSJoinPortKey)
    }

    private func setJoinPasswordEnabledInternal(_ aBool: Bool) {
        joinPasswordBool = aBool
        newGameModel.joinPasswordEnabled = aBool
        UserDefaults.standard.set(aBool, forKey: GSJoinHasPasswordKey)
    }

    private func setJoinPasswordInternal(_ aString: String) {
        joinPasswordString = aString
        newGameModel.joinPassword = aString
        UserDefaults.standard.set(aString, forKey: GSJoinPasswordKey)
    }

    @objc func setJoinTrackerArray(_ aArray: [NSDictionary]) {
        joinTrackerArray = aArray
        if let tableView = newGameModel.joinTrackerTableView {
            joinTrackerArray.sort { (a, b) -> Bool in
                for descriptor in tableView.sortDescriptors {
                    let key = descriptor.key!
                    let val1 = a[key] as? String ?? ""
                    let val2 = b[key] as? String ?? ""
                    let cmp = val1.compare(val2)
                    if cmp != .orderedSame {
                        return descriptor.ascending ? cmp == .orderedAscending : cmp == .orderedDescending
                    }
                }
                return false
            }
        }
        newGameModel.joinTrackerArray = joinTrackerArray
    }

    private func setTrackerInternal(_ aString: String) {
        trackerString = aString
        newGameModel.trackerString = aString
        UserDefaults.standard.set(aString, forKey: GSTrackerKey)
    }

    private func setPrefPaneIdentifierInternal(_ identifier: NSToolbarItem.Identifier) {
        if identifier == GSToolbarKeyConfigItemIdentifier {
            preferencesModel.selectedPane = .keyConfig
        } else {
            preferencesModel.selectedPane = .playerInfo
        }
        UserDefaults.standard.set(identifier.rawValue, forKey: GSPrefPaneIdentifierKey)
    }

    private func setPlayerNameInternal(_ aString: String) {
        playerNameString = aString
        preferencesModel.playerName = aString
        UserDefaults.standard.set(aString, forKey: GSPlayerNameStringKey)
    }

    @objc func setKeyConfigDict(_ aDict: NSDictionary?) {
        guard let aDict = aDict else { return }
        keyConfigDict = aDict.copy() as! NSDictionary
        UserDefaults.standard.set(aDict, forKey: GSKeyConfigDictKey)
    }

    private func setAutoSlowdownInternal(_ aBool: Bool) {
        autoSlowdownBool = aBool
        preferencesModel.autoSlowdown = aBool
        UserDefaults.standard.set(aBool, forKey: GSAutoSlowdownKey)
        if keyevent(BRAKEMASK, aBool ? 1 : 0) == -1 {
            // Error handling - in ObjC this used LOGFAIL/exit
        }
    }

    private func setBuilderToolInternal(_ anInt: Int32) {
        builderToolInt = anInt
        mainViewModel.builderTool = BuilderTool(rawValue: Int(anInt)) ?? .tree
        UserDefaults.standard.set(Int(anInt), forKey: GSBuilderToolKey)
    }

    private func setMessageTargetInternal(_ anInt: Int32) {
        messageTargetInt = anInt
        messageTargetMatrix.selectCell(withTag: Int(anInt))
        mainViewModel.messageTarget = MessageTarget(rawValue: anInt) ?? .all
        UserDefaults.standard.set(Int(anInt), forKey: GSMessageTargetKey)
    }

    // MARK: - Helper Methods

    private func parseTimeString(_ string: String) -> (Int, Int, Int) {
        let scanner = Scanner(string: string)
        scanner.charactersToBeSkipped = CharacterSet(charactersIn: ":")
        var hours: Int32 = 0, minutes: Int32 = 0, seconds: Int32 = 0
        scanner.scanInt32(&hours)
        scanner.scanInt32(&minutes)
        scanner.scanInt32(&seconds)
        return (Int(hours), Int(minutes), Int(seconds))
    }

    private func formatTimeString(_ time: Int) -> String {
        let hours = time / 3600
        let minutes = (time % 3600) / 60
        let seconds = (time % 3600) % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }

    private var trackerHostName: String {
        let string = trackerString.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = string.range(of: ":") {
            return String(string[..<r.lowerBound])
        }
        if let r = string.range(of: " ") {
            return String(string[..<r.lowerBound])
        }
        return string
    }

    private var trackerPort: in_port_t {
        let string = trackerString.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = string.range(of: ":") {
            return in_port_t(Int(String(string[string.index(after: r.lowerBound)...])) ?? 0)
        }
        if let r = string.range(of: " ") {
            return in_port_t(Int(String(string[string.index(after: r.lowerBound)...])) ?? 0)
        }
        return 0
    }

    private func showJoinError(title: String, message: String, stopClient: Bool = true, stopServerIfSetup: Bool = true) {
        joinProgressWindow.orderOut(self)

        newGameWindow.endSheet(joinProgressWindow)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.beginSheetModal(for: newGameWindow) { _ in }
        if stopClient {
            boloGuard(stopclient(), "stopclient")
        }
        if stopServerIfSetup && server.setup != 0 {
            boloGuard(stopserver(), "stopserver")
        }
        broadcaster.startListening()
    }

    private func showTrackerError(title: String, message: String) {
        boloGuard(stopserver(), "stopserver")
        joinProgressWindow.orderOut(self)

        newGameWindow.endSheet(joinProgressWindow)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.beginSheetModal(for: newGameWindow) { _ in }
        broadcaster.startListening()
    }

    private func showGetListTrackerError(title: String, message: String) {
        stoptracker()
        joinProgressWindow.orderOut(self)

        newGameWindow.endSheet(joinProgressWindow)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.beginSheetModal(for: newGameWindow) { _ in }
    }

    // MARK: - Actions - Host Game

    @objc func hostUPnPSwitch(_ sender: Any?) {
        self.hostUPnP = newGameModel.hostUPnP
    }

    @objc func hostPort(_ sender: Any?) {
        self.hostPort = UInt16(Int(newGameModel.hostPortString) ?? 0)
    }

    @objc func hostPasswordSwitch(_ sender: Any?) {
        self.hasHostPassword = newGameModel.hostPasswordEnabled
    }

    @objc func hostPassword(_ sender: Any?) {
        self.hostPassword = newGameModel.hostPassword
    }

    @objc func hostTimeLimitSwitch(_ sender: Any?) {
        self.hasHostTimeLimit = newGameModel.hostTimeLimitEnabled
    }

    @objc func hostTimeLimit(_ sender: Any?) {
        // Called from slider change
        let time = Int(newGameModel.hostTimeLimitSliderValue)
        let aString = formatTimeString(time)
        self.hostTimeLimit = aString
    }

    @objc func hostTimeLimitField(_ sender: Any?) {
        // Called from text field submit
        self.hostTimeLimit = newGameModel.hostTimeLimitString
    }

    @objc func hostHiddenMinesSwitch(_ sender: Any?) {
        self.hostHiddenMines = newGameModel.hostHiddenMines
    }

    @objc func hostTrackerSwitch(_ sender: Any?) {
        self.hostTracker = newGameModel.hostTrackerEnabled
    }

    @objc func hostToggleBonjourBroadcast(_ sender: Any?) {
        self.broadcastBonjour = !broadcastBonjour
    }

    @objc func hostBonjourBroadcastSwitch(_ sender: Any?) {
        self.broadcastBonjour = newGameModel.broadcastBonjour
    }

    // MARK: - Actions - Domination

    @objc func hostDominationType(_ sender: Any?) {
        self.hostDominationType = newGameModel.hostDominationType
    }

    @objc func hostDominationBaseControl(_ sender: Any?) {
        // Called from slider change
        let time = Int(newGameModel.hostDominationBaseControlSliderValue)
        let aString = formatTimeString(time)
        self.hostDominationBaseControl = aString
    }

    @objc func hostDominationBaseControlField(_ sender: Any?) {
        // Called from text field submit
        self.hostDominationBaseControl = newGameModel.hostDominationBaseControlString
    }

    // MARK: - Actions - Join Game

    @objc func joinPasswordSwitch(_ sender: Any?) {
        self.joinPasswordEnabled = newGameModel.joinPasswordEnabled
    }

    @objc func joinPassword(_ sender: Any?) {
        self.joinPassword = newGameModel.joinPassword
    }

    @objc func joinTrackerRefresh(_ sender: Any?) {
        newGameWindow.makeFirstResponder(nil)

        newGameModel.joinTrackerTableView?.deselectAll(self)
        joinProgressModel.statusText = ""
        joinProgressModel.isIndeterminate = true
        joinProgressModel.progress = 0.0
        newGameWindow.beginSheet(joinProgressWindow) { _ in }

        boloGuard(initlist(&trackerlist), "initlist")
        boloGuard(listtracker(trackerHostName, trackerPort, &trackerlist, getlisttrackerstatus_callback), "listtracker")
        if broadcaster.isListening {
            broadcaster.stopListening()
            broadcaster.startListening()
        }
    }

    @objc func joinToggleBonjourListen(_ sender: Any?) {
        if broadcaster.isListening {
            broadcaster.stopListening()
            newGameModel.bonjourListen = false
        } else {
            broadcaster.startListening()
            newGameModel.bonjourListen = true
        }
    }

    // MARK: - Actions - Shared

    @objc func tracker(_ sender: Any?) {
        self.tracker = newGameModel.trackerString
    }

    // MARK: - Actions - Preferences

    @objc func showPrefs(_ sender: Any?) {
        preferencesModel.saveSnapshot()
        preferencesWindow.makeKeyAndOrderFront(self)
    }

    // prefPane action removed — SwiftUI TabView handles pane selection

    @objc func prefPlayerName(_ sender: Any?) {
        let name = preferencesModel.playerName
        let changed = name != playerNameString
        self.playerName = name
        if changed {
            sendPlayerNameToGame(name)
        }
    }

    /// Asks the server of the running game to give the player the name, which tells the other
    /// players. It does nothing when no game runs. A send that fails does not matter, because
    /// the name still applies to the next game.
    private func sendPlayerNameToGame(_ name: String) {
        guard client_running != 0, !name.isEmpty else { return }
        boloGuard(lockclient(), "lockclient")
        if requestname(name) != 0 {
            NSLog("Could not send the new player name: errno=%d", errno)
        }
        boloGuard(unlockclient(), "unlockclient")
    }

    @objc func revertKeyConfig(_ sender: Any?) {
        guard let dict = UserDefaults.standard.dictionary(forKey: GSKeyConfigDictKey) as NSDictionary? else { return }
        preferencesModel.keyAccelerate = (dict.allKeys(for: GSAccelerate) as? [String])?.first ?? ""
        preferencesModel.keyBrake = (dict.allKeys(for: GSBrake) as? [String])?.first ?? ""
        preferencesModel.keyTurnLeft = (dict.allKeys(for: GSTurnLeft) as? [String])?.first ?? ""
        preferencesModel.keyTurnRight = (dict.allKeys(for: GSTurnRight) as? [String])?.first ?? ""
        preferencesModel.keyLayMine = (dict.allKeys(for: GSLayMine) as? [String])?.first ?? ""
        preferencesModel.keyShoot = (dict.allKeys(for: GSShoot) as? [String])?.first ?? ""
        preferencesModel.keyIncreaseAim = (dict.allKeys(for: GSIncreaseAim) as? [String])?.first ?? ""
        preferencesModel.keyDecreaseAim = (dict.allKeys(for: GSDecreaseAim) as? [String])?.first ?? ""
        preferencesModel.keyUp = (dict.allKeys(for: GSUp) as? [String])?.first ?? ""
        preferencesModel.keyDown = (dict.allKeys(for: GSDown) as? [String])?.first ?? ""
        preferencesModel.keyLeft = (dict.allKeys(for: GSLeft) as? [String])?.first ?? ""
        preferencesModel.keyRight = (dict.allKeys(for: GSRight) as? [String])?.first ?? ""
        preferencesModel.keyTankView = (dict.allKeys(for: GSTankView) as? [String])?.first ?? ""
        preferencesModel.keyPillView = (dict.allKeys(for: GSPillView) as? [String])?.first ?? ""
        preferencesModel.autoSlowdown = UserDefaults.standard.bool(forKey: GSAutoSlowdownKey)
    }

    @objc func applyKeyConfig(_ sender: Any?) {
        let dict = NSMutableDictionary()
        let pm = preferencesModel
        let conflict =
            setKeyFromModel(dict, pm.keyAccelerate, GSAccelerate) ||
            setKeyFromModel(dict, pm.keyBrake, GSBrake) ||
            setKeyFromModel(dict, pm.keyTurnLeft, GSTurnLeft) ||
            setKeyFromModel(dict, pm.keyTurnRight, GSTurnRight) ||
            setKeyFromModel(dict, pm.keyLayMine, GSLayMine) ||
            setKeyFromModel(dict, pm.keyShoot, GSShoot) ||
            setKeyFromModel(dict, pm.keyIncreaseAim, GSIncreaseAim) ||
            setKeyFromModel(dict, pm.keyDecreaseAim, GSDecreaseAim) ||
            setKeyFromModel(dict, pm.keyUp, GSUp) ||
            setKeyFromModel(dict, pm.keyDown, GSDown) ||
            setKeyFromModel(dict, pm.keyLeft, GSLeft) ||
            setKeyFromModel(dict, pm.keyRight, GSRight) ||
            setKeyFromModel(dict, pm.keyTankView, GSTankView) ||
            setKeyFromModel(dict, pm.keyPillView, GSPillView)

        if !conflict {
            setKeyConfigDict(dict)
            self.autoSlowdown = pm.autoSlowdown
        }
    }

    private static let keyDisplayNames: [String: String] = [
        GSAccelerate: "Accelerate", GSBrake: "Brake",
        GSTurnLeft: "Turn Left", GSTurnRight: "Turn Right",
        GSLayMine: "Lay Mine", GSShoot: "Shoot",
        GSIncreaseAim: "Increase Aim", GSDecreaseAim: "Decrease Aim",
        GSUp: "Scroll Up", GSDown: "Scroll Down",
        GSLeft: "Scroll Left", GSRight: "Scroll Right",
        GSTankView: "Tank View", GSPillView: "Pill View",
    ]

    /// Check for key conflicts using model string values instead of GSKeyCodeField
    private func setKeyFromModel(_ dict: NSMutableDictionary, _ keyString: String, _ newObject: String) -> Bool {
        let key = keyString
        if let existing = dict[key] as? String {
            let existingName = Self.keyDisplayNames[existing] ?? existing
            let newName = Self.keyDisplayNames[newObject] ?? newObject
            let alert = NSAlert()
            alert.messageText = NSLocalizedString("There is a key conflict.", comment: "")
            alert.informativeText = String(format: NSLocalizedString("There is a conflict between %@ and %@. Change one of them.", comment: ""), existingName, newName)
            alert.beginSheetModal(for: preferencesWindow) { _ in }
            return true
        } else {
            dict[key] = newObject
            return false
        }
    }

    // MARK: - Actions - Toolbar

    @objc func builderToolMenu(_ sender: Any?) {
        guard let item = sender as? NSMenuItem else { return }
        self.builderTool = Int32(item.tag)
    }

    @objc func tankCenter(_ sender: Any?) {
        boloGuard(lockclient(), "lockclient")
        boloView.tankCenter()
        boloGuard(unlockclient(), "unlockclient")
    }

    @objc func pillCenter(_ sender: Any?) {
        boloGuard(lockclient(), "lockclient")
        boloView.nextPillCenter()
        boloGuard(unlockclient(), "unlockclient")
    }

    @objc func zoomIn(_ sender: Any?) {
        mapZoom.zoomIn()
        mainViewModel.zoomToast.show(zoom: mapZoom.factor)
    }

    @objc func zoomOut(_ sender: Any?) {
        mapZoom.zoomOut()
        mainViewModel.zoomToast.show(zoom: mapZoom.factor)
    }

    // MARK: - Actions - Menu

    @objc func closeGame(_ sender: Any?) {
        robotPlayers.removeAll()
        boloWindow.orderOut(self)
        allegiancePanel.orderOut(self)
        messagesPanel.orderOut(self)

        if hostUPnPBool {
            for portMapping in portMapper.portMappings {
                portMapper.removePortMapping(portMapping)
            }
            portMapper.start()
        }

        boloGuard(stopclient(), "stopclient")

        if server.setup != 0 {
            boloGuard(stopserver(), "stopserver")
            broadcaster.stopPublishing()
        }

        if !broadcaster.isListening {
            broadcaster.startListening()
        }

        newGame(self)
    }

    @objc func newGame(_ sender: Any?) {
        newGameWindow.makeKeyAndOrderFront(self)
    }

    @objc func toggleJoin(_ sender: Any?) {
        togglejoingame()
        broadcaster.updatePublishedInfo()
    }

    @objc func toggleMute(_ sender: Any?) {
        self.mute = !muteBool
    }

    @objc func gamePauseResumeMenu(_ sender: Any?) {
        pauseresumegame()
        broadcaster.updatePublishedInfo()
    }

    @objc func kickPlayer(_ sender: Any?) {
        guard let item = sender as? NSMenuItem else { return }
        boloGuard(kickplayer(Int32(item.tag)), "kickplayer")
        broadcaster.updatePublishedInfo()
    }

    @objc func banPlayer(_ sender: Any?) {
        guard let item = sender as? NSMenuItem else { return }
        boloGuard(banplayer(Int32(item.tag)), "banplayer")
        broadcaster.updatePublishedInfo()
    }

    @objc func unbanPlayer(_ sender: Any?) {
        guard let item = sender as? NSMenuItem else { return }
        boloGuard(unbanplayer(Int32(item.tag)), "unbanplayer")
        broadcaster.updatePublishedInfo()
    }

    // MARK: - Actions - Host

    @objc func hostChoose(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedFileTypes = [String(NSFileTypeForHFSTypeCode(OSType(0x424D4150))), "map", "com.gengasw.xbolo.map"]
        if let url = hostMapURL {
            panel.directoryURL = url.deletingLastPathComponent()
        }
        panel.beginSheetModal(for: newGameWindow) { returnCode in
            if returnCode == .OK, let url = panel.urls.first {
                self.hostMap = url
            }
        }
    }

    @objc func hostResetMap(_ sender: Any?) {
        self.hostMap = defaultHostMapURL
    }

    @objc func hostOK(_ sender: Any?) {
        // Always stop listening for Bonjour methods
        broadcaster.stopListening()

        newGameWindow.makeFirstResponder(nil)

        if hostMapURL == nil {
            let alert = NSAlert()
            alert.messageText = NSLocalizedString("No map chosen.", comment: "No map chosen.")
            alert.informativeText = NSLocalizedString("Please try another map.", comment: "Please try another map.")
            alert.beginSheetModal(for: newGameWindow) { _ in }
            broadcaster.startListening()
            return
        }

        guard let mapData = try? Data(contentsOf: hostMapURL!) else {
            let alert = NSAlert()
            alert.messageText = NSLocalizedString("Error occured when openning map.", comment: "Error occured when openning map.")
            alert.informativeText = NSLocalizedString("Please try another map.", comment: "Please try another map.")
            alert.beginSheetModal(for: newGameWindow) { _ in }
            self.hostMap = nil
            broadcaster.startListening()
            return
        }

        let (hours, minutes, seconds) = parseTimeString(hostTimeLimitString)
        let timelimit = Int32(hours * 3600 + minutes * 60 + seconds)

        var domination = Domination()
        domination.type = hostDominationTypeNumber
        let (dHours, dMinutes, dSeconds) = parseTimeString(hostDominationBaseControlString)
        domination.basecontrol = Int32(dHours * 3600 + dMinutes * 60 + dSeconds)

        let paused: Int32 = UserDefaults.standard.bool(forKey: "GSStartGameImmediately") ? 0 : 1

        joinProgressModel.statusText = NSLocalizedString("Starting...", comment: "Starting...")
        joinProgressModel.isIndeterminate = true
        joinProgressModel.progress = 0.0

        newGameWindow.beginSheet(joinProgressWindow) { _ in }

        let result = withUnsafeMutablePointer(to: &domination) { domPtr -> Int32 in
            mapData.withUnsafeBytes { (ptr: UnsafeRawBufferPointer) -> Int32 in
                setupserver(paused, ptr.baseAddress, mapData.count, hostUPnPBool ? 0 : hostPortNumber, hostPasswordBool ? hostPasswordString : nil, hostTimeLimitBool ? timelimit : 0, hostHiddenMinesBool ? 1 : 0, 0, hostGameTypeNumber, domPtr)
            }
        }

        if result != 0 {
            let err = errno
            joinProgressWindow.orderOut(self)
    
            newGameWindow.endSheet(joinProgressWindow)

            let alert = NSAlert()
            if err == ECORFILE {
                alert.messageText = NSLocalizedString("Unable to Open Map File", comment: "Unable to Open Map File")
                alert.informativeText = NSLocalizedString("Please choose another map.", comment: "Please choose another map.")
            } else if err == EINCMPAT {
                alert.messageText = NSLocalizedString("Incomaptile Map Version", comment: "Incompatible Map Version")
                alert.informativeText = NSLocalizedString("Please choose another map.", comment: "Please choose another map.")
            } else if err == EADDRINUSE {
                alert.messageText = NSLocalizedString("Port Unavailable", comment: "Port Unavailable")
                alert.informativeText = NSLocalizedString("Please choose another port.", comment: "Please choose another port.")
            } else {
                alert.messageText = NSLocalizedString("Unexpected Error", comment: "Unexpected Error")
                alert.informativeText = String(format: "Error #%d: %s", err, strerror(err))
            }
            alert.beginSheetModal(for: newGameWindow) { _ in }
            broadcaster.startListening()
            return
        }

        // If using UPnP
        if hostUPnPBool {
            NotificationCenter.default.addObserver(self, selector: #selector(portMapperDidFinishWork(_:)), name: .TCMPortMapperDidFinishWork, object: portMapper)
            let tcpPort = UInt16(getservertcpport())
            let mapping = TCMPortMapping(localPort: tcpPort, desiredExternalPort: tcpPort, transportProtocol: .both, userInfo: nil)
            portMapper.addPortMapping(mapping)
            portMapper.start()
            joinProgressModel.statusText = "UPnP Mapping Port..."
        } else if hostTrackerBool {
            boloGuard(startserverthreadwithtracker(trackerHostName, trackerPort, UInt16(getservertcpport()), playerNameString, hostMapURL!.lastPathComponent, registercallback_callback), "startserverthreadwithtracker")
        } else {
            boloGuard(startserverthread(), "startserverthread")
            boloGuard(startclient("localhost", UInt16(getservertcpport()), playerNameString, hostPasswordBool ? hostPasswordString : nil), "startclient")
            boloView.reset()
        }

        let bonjourName = "\(Host.current().localizedName ?? "") (\(playerNameString))"
        broadcaster.serviceName = bonjourName
        broadcaster.mapName = (hostMapURL!.lastPathComponent as NSString).deletingPathExtension

        if broadcastBonjour {
            broadcaster.startPublishing()
        }
    }

    // MARK: - Actions - Join

    @objc func joinAddress(_ sender: Any?) {
        self.joinAddress = newGameModel.joinAddress
    }

    @objc func joinPort(_ sender: Any?) {
        self.joinPort = UInt16(Int(newGameModel.joinPortString) ?? 0)
    }

    @objc func joinOK(_ sender: Any?) {
        newGameWindow.makeFirstResponder(nil)

        joinProgressModel.statusText = ""
        joinProgressModel.isIndeterminate = true
        joinProgressModel.progress = 0.0

        newGameWindow.beginSheet(joinProgressWindow) { _ in }
        boloGuard(startclient(joinAddressString, joinPortNumber, playerNameString, joinPasswordBool ? joinPasswordString : nil), "startclient")
        boloView.reset()

        // Always stop listening for Bonjour methods
        broadcaster.stopListening()
    }

    @objc func joinCancel(_ sender: Any?) {
        // Remove notifications from portmapper
        NotificationCenter.default.removeObserver(self, name: .TCMPortMapperDidFinishWork, object: portMapper)

        // Remove all port maps
        for portMapping in portMapper.portMappings {
            portMapper.removePortMapping(portMapping)
        }
        portMapper.start()

        if client_running != 0 {
            boloGuard(stopclient(), "stopclient")
        }

        if server.setup != 0 {
            boloGuard(stopserver(), "stopserver")
        }

        joinProgressWindow.orderOut(self)

        newGameWindow.endSheet(joinProgressWindow)
    }

    // MARK: - Actions - Panels

    @objc func allegiancePanel(_ sender: Any?) {
        if allegiancePanel.isKeyWindow {
            boloWindow.makeKeyAndOrderFront(self)
        } else {
            allegiancePanel.makeKeyAndOrderFront(self)
        }
    }

    @objc func messagesPanel(_ sender: Any?) {
        if messagesPanel.isKeyWindow {
            boloWindow.makeKeyAndOrderFront(self)
        } else {
            messagesPanel.makeKeyAndOrderFront(self)
        }
    }

    // MARK: - Actions - Scroll

    @objc func scrollUp(_ sender: Any?) {
        boloView.scroll(by: CGPoint(x: 0, y: 16))
    }

    @objc func scrollDown(_ sender: Any?) {
        boloView.scroll(by: CGPoint(x: 0, y: -16))
    }

    @objc func scrollLeft(_ sender: Any?) {
        boloView.scroll(by: CGPoint(x: -16, y: 0))
    }

    @objc func scrollRight(_ sender: Any?) {
        boloView.scroll(by: CGPoint(x: 16, y: 0))
    }

    // MARK: - Actions - Alliance

    @objc func requestAlliance(_ sender: Any?) {
        requestAlliance(withPlayers: selectedAllegianceTablePlayers())
    }

    @objc func leaveAlliance(_ sender: Any?) {
        leaveAlliance(withPlayers: selectedAllegianceTablePlayers())
    }

    /// Asks the players, by player number, for an alliance.
    func requestAlliance(withPlayers players: Set<Int>) {
        guard !players.isEmpty else { return }
        boloGuard(lockclient(), "lockclient")
        boloGuard(requestalliance(playerMask(players)), "requestalliance")
        boloGuard(unlockclient(), "unlockclient")
    }

    /// Leaves the alliance with the players, by player number.
    func leaveAlliance(withPlayers players: Set<Int>) {
        guard !players.isEmpty else { return }
        boloGuard(lockclient(), "lockclient")
        boloGuard(leavealliance(playerMask(players)), "leavealliance")
        boloGuard(unlockclient(), "unlockclient")
    }

    /// Returns the player numbers of the selected rows of the Allegiance panel.
    private func selectedAllegianceTablePlayers() -> Set<Int> {
        guard let tableView = playerInfoTableView else { return [] }
        var players = Set<Int>()
        for row in tableView.selectedRowIndexes where row < playerInfoArray.count {
            if let indexString = playerInfoArray[row]["Index"] as? String, let player = Int(indexString) {
                players.insert(player)
            }
        }
        return players
    }

    /// Returns the bit mask of the game engine for the player numbers.
    private func playerMask(_ players: Set<Int>) -> UInt16 {
        players.reduce(UInt16(0)) { $0 | (1 << UInt16($1)) }
    }

    // MARK: - Actions - Messages

    @objc func sendMessage(_ sender: Any?) {
        sendmessage(messageTextField.stringValue, messageTargetInt)
        messageTextField.selectText(self)
    }

    /// Sends the text to the players of the current message target.
    func sendChatMessage(_ text: String) {
        sendmessage(text, messageTargetInt)
    }

    /// Gives the keyboard to the map, so that the keys control the tank again.
    func focusMap() {
        if let keyView = (boloView as? GSBoloWrapperView)?.keyView ?? boloView {
            boloWindow.makeFirstResponder(keyView)
        }
    }

    @objc func messageTarget(_ sender: Any?) {
        guard let matrix = sender as? NSMatrix, let cell = matrix.selectedCell() else { return }
        self.messageTarget = Int32(cell.tag)
    }

    // MARK: - Key Event

    @objc func keyEvent(_ event: Bool, forKey keyCode: UInt16) {
        // Return starts a message, unless the key configuration uses it.
        if keyCode == returnKeyCode && keyConfigDict[String(keyCode)] == nil {
            if event {
                mainViewModel.isComposingMessage = true
            }
            return
        }

        if robotActive { return }

        if let object = keyConfigDict[String(keyCode)] as? String {
            if object == GSAccelerate {
                if autoSlowdownBool {
                    keyevent(ACCELMASK, event ? 1 : 0)
                    keyevent(BRAKEMASK, event ? 0 : 1)
                } else {
                    keyevent(ACCELMASK, event ? 1 : 0)
                }
            } else if object == GSBrake {
                if !autoSlowdownBool {
                    keyevent(BRAKEMASK, event ? 1 : 0)
                }
            } else if object == GSTurnLeft {
                keyevent(TURNLMASK, event ? 1 : 0)
            } else if object == GSTurnRight {
                keyevent(TURNRMASK, event ? 1 : 0)
            } else if object == GSLayMine {
                keyevent(LMINEMASK, event ? 1 : 0)
            } else if object == GSShoot {
                keyevent(SHOOTMASK, event ? 1 : 0)
            } else if object == GSIncreaseAim {
                keyevent(INCREMASK, event ? 1 : 0)
            } else if object == GSDecreaseAim {
                keyevent(DECREMASK, event ? 1 : 0)
            } else if object == GSUp {
                if event {
                    boloView.scroll(by: CGPoint(x: 0, y: 16))
                } else {
                    boloView.scroll(by: .zero)
                }
            } else if object == GSDown {
                if event {
                    boloView.scroll(by: CGPoint(x: 0, y: -16))
                } else {
                    boloView.scroll(by: .zero)
                }
            } else if object == GSLeft {
                if event {
                    boloView.scroll(by: CGPoint(x: -16, y: 0))
                } else {
                    boloView.scroll(by: .zero)
                }
            } else if object == GSRight {
                if event {
                    boloView.scroll(by: CGPoint(x: 16, y: 0))
                } else {
                    boloView.scroll(by: .zero)
                }
            } else if object == GSTankView {
                if event {
                    tankCenter(self)
                }
            } else if object == GSPillView {
                if event {
                    pillCenter(self)
                }
            }
        } else if event {
            // Number key shortcuts for builder tools
            switch keyCode {
            case 18: self.builderTool = 0
            case 19: self.builderTool = 1
            case 20: self.builderTool = 2
            case 21: self.builderTool = 3
            case 23: self.builderTool = 4
            default: break
            }
        }
    }

    /// Releases every game key and stops any scroll, so that no key stays
    /// down after the map view loses the keyboard and misses its key-up. The
    /// brake stays on when auto slowdown is on. Use this when the map view
    /// stops getting key events. It does nothing outside a game or while the
    /// robot drives.
    @objc func releaseGameKeys() {
        guard client_running != 0, client.player != -1, !robotActive else { return }

        for mask in [ACCELMASK, TURNLMASK, TURNRMASK, LMINEMASK, SHOOTMASK, INCREMASK, DECREMASK] {
            keyevent(mask, 0)
        }
        keyevent(BRAKEMASK, autoSlowdownBool ? 1 : 0)
        boloView?.scroll(by: .zero)
    }

    // MARK: - Mouse Event

    @objc func mouseEvent(_ point: GSPoint) {
        if robotActive { return }

        if GSPointInRect(GSMakeRect(0, 0, UInt32(WIDTH), UInt32(WIDTH)), point) {
            boloGuard(lockclient(), "lockclient")
            buildercommand(builderToolInt, point)
            boloGuard(unlockclient(), "unlockclient")
        }
    }

    // MARK: - Validate Menu Items

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let action = menuItem.action

        if action == #selector(newGame(_:)) {
            return client_running == 0
        } else if action == #selector(closeGame(_:)) {
            return client_running != 0
        } else if action == #selector(boloWindow(_:)) {
            return client_running != 0
        } else if action == #selector(allegiancePanel(_:)) {
            return client_running != 0
        } else if action == #selector(messagesPanel(_:)) {
            return client_running != 0
        } else if action == #selector(hostGameType(_:)) {
            switch menuItem.tag {
            case Int(kDominationGameType): return true
            default: return false
            }
        } else if action == #selector(builderToolMenu(_:)) {
            menuItem.state = menuItem.tag == builderToolInt ? .on : .off
            return true
        } else if action == #selector(gamePauseResumeMenu(_:)) {
            let game = hostedGameState()
            menuItem.state = game?.isPaused == true ? .on : .off
            return game != nil
        } else if action == #selector(toggleJoin(_:)) {
            let game = hostedGameState()
            menuItem.state = game?.allowsJoining == true ? .on : .off
            return game != nil
        } else if action == #selector(toggleMute(_:)) {
            menuItem.state = muteBool ? .on : .off
            return true
        } else if action == #selector(kickPlayer(_:)) || action == #selector(banPlayer(_:)) {
            return validatePlayerMenuItem(menuItem)
        } else if action == #selector(choseRobotMenuItem(_:)) {
            return _validateRobotMenuItem(menuItem)
        } else if action == #selector(addRobotPlayer(_:)) {
            return client_running != 0
        } else if action == #selector(removeRobotPlayer(_:)) {
            return true
        } else if action == #selector(hostToggleBonjourBroadcast(_:)) {
            let isHosting = hostedGameState() != nil
            menuItem.state = isHosting && broadcastBonjour ? .on : .off
            return isHosting
        } else {
            return true
        }
    }

    /// The settings of a hosted game that the player can change during the game.
    private struct HostedGameState {
        /// True when the game is paused, or counts down to resume.
        let isPaused: Bool
        /// True when other players can join the game.
        let allowsJoining: Bool
    }

    /// True when it is safe to wait for the server lock on the main thread.
    ///
    /// The server thread holds that lock for the whole of the registration of a
    /// game with the tracker, which can take a long time. The local client
    /// starts after the registration, so a running client shows that the
    /// registration is over.
    private var canLockServer: Bool {
        client_running != 0
    }

    /// Returns the state of the hosted game, or nil when this app does not host
    /// a game that runs.
    private func hostedGameState() -> HostedGameState? {
        guard canLockServer else { return nil }
        boloGuard(lockserver(), "lockserver")
        defer { boloGuard(unlockserver(), "unlockserver") }
        guard server.setup != 0 else { return nil }
        return HostedGameState(isPaused: server.pause != 0, allowsJoining: server.allowjoin != 0)
    }

    /// Returns true when the tag of the item is the number of another player of
    /// the hosted game. In that case the item shows, with the name and address
    /// of the player as its title. In all other cases the item is hidden.
    private func validatePlayerMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let title = remotePlayerTitle(Int32(menuItem.tag))
        if let title = title {
            menuItem.title = title
        }
        menuItem.isHidden = title == nil
        return title != nil
    }

    /// Returns "name@address" for a player who is connected to the hosted game
    /// from another client. Returns nil for the player of this app and for a
    /// player number that is not in use.
    private func remotePlayerTitle(_ player: Int32) -> String? {
        guard canLockServer else { return nil }
        boloGuard(lockserver(), "lockserver")
        defer { boloGuard(unlockserver(), "unlockserver") }
        guard server.setup != 0, server_player_cntlsock(player) != -1 else { return nil }

        boloGuard(lockclient(), "lockclient")
        let isLocalPlayer = Int(player) == Int(client.player)
        boloGuard(unlockclient(), "unlockclient")
        guard !isLocalPlayer else { return nil }

        let name = String(cString: server_player_name(player))
        let address = String(cString: inet_ntoa(server_player_addr(player).sin_addr))
        return "\(name)@\(address)"
    }

    // MARK: - Action for boloWindow menu item
    @objc func boloWindow(_ sender: Any?) {
        boloWindow.makeKeyAndOrderFront(self)
    }

    @objc func hostGameType(_ sender: Any?) {
        if let popup = sender as? NSPopUpButton {
            self.hostGameType = Int32(popup.indexOfSelectedItem)
        } else if let menuItem = sender as? NSMenuItem {
            self.hostGameType = Int32(menuItem.tag)
        } else {
            self.hostGameType = newGameModel.hostGameType
        }
    }

    // MARK: - NSApplication Delegate

    func applicationDidFinishLaunching(_ aNotification: Notification) {
        #if DEBUG
        DebugSnapshotter.shared.start()
        // Debug builds can open the New Game window on a given tab, or host a
        // game with the saved settings, so that a snapshot can show that window.
        newGameModel.selectedTab = UserDefaults.standard.integer(forKey: "XBoloDebugNewGameTab")
        if UserDefaults.standard.bool(forKey: "XBoloDebugHostGame") {
            hostOK(nil)
        }
        #endif

        if client_running == 0 {
            newGameWindow.orderFrontRegardless()
        }
    }

    func applicationDidBecomeActive(_ aNotification: Notification) {
        allegiancePanel.isFloatingPanel = true
        messagesPanel.isFloatingPanel = true
    }

    func applicationWillResignActive(_ aNotification: Notification) {
        allegiancePanel.isFloatingPanel = false
        messagesPanel.isFloatingPanel = false
    }

    func applicationOpenUntitledFile(_ theApplication: NSApplication) -> Bool {
        if client_running == 0 {
            newGameWindow.orderFront(self)
            if UserDefaults.standard.bool(forKey: "GSStartGameImmediately") {
                hostOK(nil)
            } else if let tojoin = UserDefaults.standard.string(forKey: "GSJoinGameImmediately") {
                let components = tojoin.components(separatedBy: ":")
                self.joinAddress = components[0]
                self.joinPort = UInt16(Int(components[1]) ?? 0)
                joinOK(nil)
            }
            return true
        }
        return false
    }

    func application(_ theApplication: NSApplication, openFile filename: String) -> Bool {
        if client_running == 0 {
            self.hostMap = URL(fileURLWithPath: filename)
            newGameModel.selectedTab = 0
            newGameWindow.makeKeyAndOrderFront(self)
            return true
        }
        return false
    }

    // MARK: - NSMenu Delegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        while menu.numberOfItems > 0 {
            menu.removeItem(at: menu.numberOfItems - 1)
        }

        // AppKit may also call this method while it looks for a key equivalent,
        // so it must not wait for the server lock during a tracker registration.
        guard canLockServer else { return }

        boloGuard(lockserver(), "lockserver")

        if server.setup != 0 {
            var node = nextlist(&server.bannedplayers)
            var i = 0

            while let currentNode = node {
                let bannedplayer = ptrlist(currentNode).assumingMemoryBound(to: BannedPlayer.self).pointee
                let name = withUnsafePointer(to: bannedplayer.name) { ptr in
                    String(cString: UnsafeRawPointer(ptr).assumingMemoryBound(to: CChar.self))
                }
                let addr = String(cString: inet_ntoa(bannedplayer.sin_addr))
                let menuItem = NSMenuItem(title: "\(name)@\(addr)", action: #selector(unbanPlayer(_:)), keyEquivalent: "")
                menuItem.target = self
                menuItem.tag = i
                menu.addItem(menuItem)
                i += 1
                node = nextlist(currentNode)
            }
        }

        boloGuard(unlockserver(), "unlockserver")
    }

    // MARK: - NSWindow Delegate

    func windowDidBecomeKey(_ aNotification: Notification) {
        if aNotification.object as AnyObject === allegiancePanel {
            self.showAllegiance = true
        } else if aNotification.object as AnyObject === messagesPanel {
            self.showMessages = true
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        // The key-up of a key that is down now goes to another window.
        if notification.object as AnyObject === boloWindow {
            releaseGameKeys()
        }
    }

    func windowDidResize(_ notification: Notification) {
        guard notification.object as AnyObject === boloWindow else { return }
        updateWindowScale()
    }

    /// Gives the map the scale of the game window layout for the current
    /// window size.
    private func updateWindowScale() {
        let contentSize = boloWindow.contentRect(forFrameRect: boloWindow.frame).size
        mapZoom.windowScale = GameWindowLayout(contentSize: contentSize).mapScale
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard sender === boloWindow else { return frameSize }
        return GameWindowLayout.limitedFrameSize(frameSize, of: sender)
    }

    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
        guard window === boloWindow else { return newFrame }
        // Keep the top edge, as a zoom from the title bar does.
        var frame = newFrame
        frame.size = GameWindowLayout.limitedFrameSize(newFrame.size, of: window)
        frame.origin.y = newFrame.maxY - frame.height
        return frame
    }

    func windowWillClose(_ aNotification: Notification) {
        if aNotification.object as AnyObject === allegiancePanel {
            self.showAllegiance = false
        } else if aNotification.object as AnyObject === messagesPanel {
            self.showMessages = false
        } else if aNotification.object as AnyObject === boloWindow {
            if client_running != 0 {
                closeGame(self)
            }
        }
    }

    // MARK: - Status Updates (called from callbacks)

    @objc func setPlayerStatus(_ aString: String) {
        let player = Int(aString) ?? 0
        guard player >= 0 && player < 16 else { return }

        boloGuard(lockclient(), "lockclient")

        let indexString = String(player)
        let me = Int(client.player)

        if client_player_connected(Int32(player)) != 0 {
            var playerRecord = playerInfoArray.first(where: { ($0["Index"] as? String) == indexString })

            if playerRecord == nil {
                playerRecord = NSMutableDictionary()
                playerInfoArray.append(playerRecord!)
            }

            playerRecord!["Index"] = indexString

            var backgroundColor: NSColor? = nil
            var alliance: String? = nil
            var connection = BoloGameState.Player.Connection.good
            let allianceState: BoloGameState.Player.Alliance

            let playerName = String(cString: client_player_name(Int32(player)))

            let name: NSAttributedString
            if me == player {
                let boldFont: NSFont
                if let tableFont = playerInfoTableView?.font {
                    boldFont = NSFontManager.shared.convert(tableFont, toHaveTrait: .boldFontMask)
                } else {
                    boldFont = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
                }
                name = NSAttributedString(string: playerName, attributes: [.font: boldFont])
            } else if updateLag(of: player, me: me) >= 3 * UInt32(TICKSPERSEC) {
                name = NSAttributedString(string: playerName, attributes: [.foregroundColor: NSColor.white])
                backgroundColor = .red
                connection = .lost
            } else if updateLag(of: player, me: me) >= UInt32(TICKSPERSEC) {
                name = NSAttributedString(string: playerName, attributes: [:])
                backgroundColor = .yellow
                connection = .slow
            } else {
                name = NSAttributedString(string: playerName, attributes: [:])
            }

            if me == player {
                alliance = "You"
                allianceState = .you
            } else if testalliance(Int32(me), Int32(player)) != 0 {
                alliance = "Ally"
                allianceState = .allied
            } else if requestedalliance(Int32(me), Int32(player)) != 0 {
                alliance = "Requested"
                allianceState = .requested
            } else if requestedalliance(Int32(player), Int32(me)) != 0 {
                alliance = "Received"
                allianceState = .received
            } else {
                allianceState = .none
            }

            playerRecord!["Player"] = name
            playerRecord!["BackgroundColor"] = backgroundColor
            playerRecord!["Alliance"] = alliance

            BoloGameState.shared.updatePlayer(BoloGameState.Player(
                id: player,
                name: playerName,
                alliance: allianceState,
                connection: connection
            ))

            let imageName: String
            if me == player {
                imageName = "PlayerStatFriendly"
            } else if (client_player_alliance(Int32(me)) & (1 << player)) != 0 &&
                      (client_player_alliance(Int32(player)) & (1 << me)) != 0 {
                imageName = "PlayerStatAlliedFriendly"
            } else {
                imageName = "PlayerStatHostile"
            }
            BoloGameState.shared.playerIcons[player] = imageName
        } else {
            if let idx = playerInfoArray.firstIndex(where: { ($0["Index"] as? String) == indexString }) {
                playerInfoArray.remove(at: idx)
            }
            BoloGameState.shared.playerIcons[player] = nil
            BoloGameState.shared.removePlayer(number: player)
        }

        allegianceModel.playerInfoArray = playerInfoArray
        if let tableView = playerInfoTableView {
            updateTableButtons(tableView)
        }

        boloGuard(unlockclient(), "unlockclient")
    }

    /// Returns the number of ticks since the last update from a player, as the
    /// game engine counts it. The engine subtracts unsigned sequence numbers,
    /// so the count wraps around when the update is newer than the local
    /// sequence number. Call this with the client locked.
    private func updateLag(of player: Int, me: Int) -> UInt32 {
        guard me >= 0 && me < Int(MAX_PLAYERS) else { return 0 }
        return client_player_seq(Int32(me)) &- client_player_lastupdate(Int32(player))
    }

    @objc func setPillStatus(_ aString: String) {
        let pill = Int(aString) ?? 0
        guard pill >= 0 && pill < 16 else { return }

        boloGuard(lockclient(), "lockclient")

        let me = Int(client.player)
        let p = Int32(pill)

        if pill < client.npills {
            let armour = client_pill_armour(p)
            let owner = Int(client_pill_owner(p))

            let imageName: String
            switch armour {
            case 0:
                imageName = "PillStatDead"

            case Int32(ONBOARD):
                if owner == me {
                    imageName = "PillStatIntFriendly"
                } else if owner != Int(NEUTRAL) &&
                          (client_player_alliance(Int32(owner)) & (1 << me)) != 0 &&
                          (client_player_alliance(Int32(me)) & (1 << owner)) != 0 {
                    imageName = "PillStatIntAllied"
                } else {
                    imageName = "PillStatIntHostile"
                }

            default:
                if owner == me {
                    imageName = "PillStatFriendly"
                } else if owner == Int(NEUTRAL) {
                    imageName = "PillStatNeutral"
                } else if (client_player_alliance(Int32(owner)) & (1 << me)) != 0 &&
                          (client_player_alliance(Int32(me)) & (1 << owner)) != 0 {
                    imageName = "PillStatFriendly"
                } else {
                    imageName = "PillStatHostile"
                }
            }
            BoloGameState.shared.pillIcons[pill] = imageName
        } else {
            BoloGameState.shared.pillIcons[pill] = nil
        }

        boloGuard(unlockclient(), "unlockclient")
    }

    @objc func setBaseStatus(_ aString: String) {
        let base = Int(aString) ?? 0
        guard base >= 0 && base < 16 else { return }

        boloGuard(lockclient(), "lockclient")

        let me = Int(client.player)
        let b = Int32(base)

        if base < client.nbases {
            let owner = Int(client_base_owner(b))
            let armour = client_base_armour(b)

            let imageName: String
            if owner == Int(NEUTRAL) {
                imageName = "BaseStatNeutral"
            } else if armour < MINBASEARMOUR {
                imageName = "BaseStatDead"
            } else if owner == me {
                imageName = "BaseStatFriendly"
            } else if owner != Int(NEUTRAL) &&
                      (client_player_alliance(Int32(owner)) & (1 << me)) != 0 &&
                      (client_player_alliance(Int32(me)) & (1 << owner)) != 0 {
                imageName = "BaseStatFriendly"
            } else {
                imageName = "BaseStatHostile"
            }
            BoloGameState.shared.baseIcons[base] = imageName
        } else {
            BoloGameState.shared.baseIcons[base] = nil
        }

        boloGuard(unlockclient(), "unlockclient")
    }

    @objc func setTankStatusBars() {
        let shells = CGFloat(client.shells) / CGFloat(MAXSHELLS)
        let mines = CGFloat(client.mines) / CGFloat(MAXMINES)
        let armour = CGFloat(client.armour) / CGFloat(MAXARMOUR)
        let trees = CGFloat(client.trees) / CGFloat(MAXTREES)

        let gs = BoloGameState.shared
        gs.tankShells = shells
        gs.tankMines = mines
        gs.tankArmour = armour
        gs.tankTrees = trees
        gs.tankKills = Int(client.kills)
        gs.tankDeaths = Int(client.deaths)
    }

    // MARK: - Refresh Timer

    private var refreshCounter = 0

    @objc private func refresh(_ aTimer: Timer) {
        guard client_running != 0 else { return }

        refreshCounter += 1

        boloGuard(lockclient(), "lockclient")
        var gotlock = true

        if client.player != -1 {
            let me = Int32(client.player)

            // Make sure tank is visible if just spawned
            var centerTank = false
            if client.spawned != 0 {
                if client.deaths == 0 {
                    centerTank = true
                } else {
                    boloView.scroll(toGamePoint: client_player_tank(me))
                }
                boloGuard(unlockclient(), "unlockclient")
                gotlock = false

                client.spawned = 0
            }
            if centerTank {
                tankCenter(nil)
            }

            GSBoloViews.refresh()

            if refreshCounter % 2 != 0 {
                let gs = BoloGameState.shared
                switch Int(client_player_builderstatus(me)) {
                case Int(kBuilderGoto), Int(kBuilderWork), Int(kBuilderWait), Int(kBuilderReturn):
                    let diff = swift_sub2f(client_player_builder(me), client_player_tank(me))
                    let newdir = vec2dir(diff)
                    gs.builderState = .direction
                    gs.builderDirection = CGFloat(newdir)

                case Int(kBuilderParachute):
                    gs.builderState = .dead

                case Int(kBuilderReady):
                    gs.builderState = .ready

                default:
                    break
                }

                // Update base status bars
                var nearestBase: Int32 = -1
                var dist: Float = 8.0

                for i: Int32 in 0..<Int32(client.nbases) {
                    let baseOwner = client_base_owner(i)
                    if baseOwner != NEUTRAL &&
                       (client_player_alliance(Int32(baseOwner)) & (1 << Int(client.player))) != 0 &&
                       (client_player_alliance(me) & (1 << Int(baseOwner))) != 0 {
                        let dist2 = swift_mag2f(swift_sub2f(client_player_tank(me), swift_make2f(Float(client_base_x(i)) + 0.5, Float(client_base_y(i)) + 0.5)))
                        if dist2 < dist {
                            nearestBase = i
                            dist = dist2
                        }
                    }
                }

                if nearestBase != -1 {
                    let bShells = CGFloat(client_base_shells(nearestBase)) / CGFloat(MAX_BASE_SHELLS)
                    let bMines = CGFloat(client_base_mines(nearestBase)) / CGFloat(MAX_BASE_MINES)
                    let bArmour = CGFloat(client_base_armour(nearestBase)) / CGFloat(MAX_BASE_ARMOUR)
                    gs.baseShells = bShells
                    gs.baseMines = bMines
                    gs.baseArmour = bArmour
                } else {
                    gs.baseShells = 0
                    gs.baseMines = 0
                    gs.baseArmour = 0
                }
            }
        }

        if gotlock {
            boloGuard(unlockclient(), "unlockclient")
        }
    }

    // MARK: - Print Message

    @objc func printMessage(_ aString: NSAttributedString) {
        let newline = NSAttributedString(string: "\n")
        messagesTextView.textStorage?.append(newline)
        messagesTextView.textStorage?.append(aString)
        messagesTextView.didChangeText()
        messagesTextView.scroll(NSMakePoint(0.0, messagesTextView.frame.height - messagesTextView.visibleRect.height))
    }

    // MARK: - Table View Buttons

    private func updateTableButtons(_ table: NSTableView) {
        if table === playerInfoTableView {
            if table.numberOfSelectedRows == 0 {
                allegianceModel.requestAllianceEnabled = false
                allegianceModel.leaveAllianceEnabled = false
            } else {
                var enemySelected = false
                var allySelected = false
                var allyRequestedSelected = false

                let set = table.selectedRowIndexes
                for i in set {
                    let player = Int(playerInfoArray[i]["Index"] as? String ?? "0") ?? 0
                    if player == Int(client.player) {
                        // current player selected
                    } else if testalliance(Int32(client.player), Int32(player)) != 0 {
                        allySelected = true
                    } else if requestedalliance(Int32(client.player), Int32(player)) != 0 {
                        allyRequestedSelected = true
                    } else {
                        enemySelected = true
                    }
                }

                allegianceModel.requestAllianceEnabled = enemySelected
                allegianceModel.leaveAllianceEnabled = allySelected || allyRequestedSelected
            }
        }
    }

    // Table view delegate/datasource methods are now handled by SwiftUI view coordinators.
    // The controller no longer directly manages table views.

    // MARK: - Join Progress Updates (called from callbacks)

    @objc func updateJoinProgressStatus(_ aString: String) {
        joinProgressModel.statusText = aString
    }

    @objc func updateJoinProgressIndicator(_ aNumber: NSNumber) {
        joinProgressModel.isIndeterminate = false
        joinProgressModel.progress = aNumber.doubleValue
    }

    @objc func joinSuccess() {
        boloView.setNeedsDisplay(boloView.bounds)
        joinProgressWindow.orderOut(self)

        newGameWindow.endSheet(joinProgressWindow)
        newGameWindow.orderOut(self)
        boloWindow.makeKeyAndOrderFront(self)
        // The message field must not take the keys that control the tank.
        focusMap()

        if showAllegianceBool {
            allegiancePanel.orderFront(self)
        }

        messagesTextView.textStorage?.deleteCharacters(in: NSMakeRange(0, messagesTextView.textStorage?.length ?? 0))

        if showMessagesBool {
            messagesPanel.orderFront(self)
        }
    }

    // MARK: - Join Error Callbacks

    @objc func joinDNSError(_ eString: String) {
        showJoinError(title: NSLocalizedString("Error Resolving Hostname", comment: "Error Resolving Hostname"), message: eString)
    }

    @objc func joinTimeOut() {
        showJoinError(title: NSLocalizedString("Network Error", comment: "Network Error"),
                      message: NSLocalizedString("Connection establishment timed out without establishing a connection.", comment: ""))
    }

    @objc func joinConnectionRefused() {
        showJoinError(title: NSLocalizedString("Network Error", comment: "Network Error"),
                      message: NSLocalizedString("The attempt to connect was forcefully rejected.", comment: ""))
    }

    @objc func joinNetUnreachable() {
        showJoinError(title: NSLocalizedString("Network Error", comment: "Network Error"),
                      message: NSLocalizedString("The network is not reachable from this host.", comment: ""))
    }

    @objc func joinHostUnreachable() {
        showJoinError(title: NSLocalizedString("Network Error", comment: "Network Error"),
                      message: NSLocalizedString("The remote host is not reachable from this host.", comment: ""))
    }

    @objc func joinBadVersion() {
        showJoinError(title: NSLocalizedString("Server Error", comment: "Server Error"),
                      message: NSLocalizedString("Server version doesn't match.", comment: ""))
    }

    @objc func joinDisallow() {
        showJoinError(title: NSLocalizedString("Server Error", comment: "Server Error"),
                      message: NSLocalizedString("Host is not allowing new players in the game.", comment: ""))
    }

    @objc func joinBadPassword() {
        showJoinError(title: NSLocalizedString("Server Error", comment: "Server Error"),
                      message: NSLocalizedString("Password rejected.", comment: ""))
    }

    @objc func joinServerFull() {
        showJoinError(title: NSLocalizedString("Server Error", comment: "Server Error"),
                      message: NSLocalizedString("Server is full.", comment: ""))
    }

    @objc func joinTimeLimit() {
        showJoinError(title: NSLocalizedString("Server Error", comment: "Server Error"),
                      message: NSLocalizedString("Time limit reached on server.", comment: ""))
    }

    @objc func joinBannedPlayer() {
        showJoinError(title: NSLocalizedString("Server Error", comment: "Server Error"),
                      message: NSLocalizedString("Host has banned you from the game.", comment: ""))
    }

    @objc func joinServerError() {
        showJoinError(title: NSLocalizedString("Server Error", comment: "Server Error"),
                      message: NSLocalizedString("Protocol error.", comment: ""))
    }

    @objc func joinConnectionReset() {
        showJoinError(title: NSLocalizedString("Server Error", comment: "Server Error"),
                      message: NSLocalizedString("Connection Reset by Peer.", comment: ""))
    }

    // MARK: - Register Callbacks

    @objc func registerSuccess() {
        boloGuard(startclient("localhost", UInt16(getservertcpport()), playerNameString, hostPasswordBool ? hostPasswordString : nil), "startclient")
        boloView.reset()
    }

    @objc func trackerDNSError(_ eString: String) {
        showTrackerError(title: NSLocalizedString("Error Resolving Tracker", comment: "Error Resolving Tracker"), message: eString)
    }

    @objc func registerTrackerTimeOut() {
        showTrackerError(title: NSLocalizedString("Tracker Timed Out", comment: "Tracker Timed Out"),
                         message: NSLocalizedString("Could not connect to the tracker.", comment: ""))
    }

    @objc func registerTrackerConnectionRefused() {
        showTrackerError(title: NSLocalizedString("Tracker Connection Refused", comment: "Tracker Connection Refused"),
                         message: NSLocalizedString("Connection was refused by the tracker.", comment: ""))
    }

    @objc func registerTrackerHostDown() {
        showTrackerError(title: NSLocalizedString("Tracker Host Down", comment: "Tracker Host Down"),
                         message: NSLocalizedString("Tracker is not responding.", comment: ""))
    }

    @objc func registerTrackerHostUnreachable() {
        showTrackerError(title: NSLocalizedString("Tracker Host Unreachable", comment: "Tracker Host Unreachable"),
                         message: NSLocalizedString("Check your network connectivity.", comment: ""))
    }

    @objc func registerTrackerBadVersion() {
        showTrackerError(title: NSLocalizedString("Incompatible Version", comment: "Incompatible Version"),
                         message: NSLocalizedString("Check your network connectivity.", comment: ""))
    }

    @objc func registerTrackerTCPPortBlocked() {
        showTrackerError(title: NSLocalizedString("Failed to Verify TCP Port Forwarded", comment: "Failed to Verify TCP Port Forwarded"),
                         message: NSLocalizedString("Try setting up port forwarding in your router.  If you have port forwarding setup in your router, uncheck UPnP and try again.", comment: ""))
    }

    @objc func registerTrackerUDPPortBlocked() {
        showTrackerError(title: NSLocalizedString("Failed to Verify UDP Port Forwarded", comment: "Failed to Verify UDP Port Forwarded"),
                         message: NSLocalizedString("Try setting up port forwarding in your router.  If you have port forwarding setup in your router, uncheck UPnP and try again.", comment: ""))
    }

    @objc func registerTrackerConnectionReset() {
        showTrackerError(title: NSLocalizedString("Connection Error", comment: "Connection Error"),
                         message: NSLocalizedString("Connection Reset by Peer.", comment: ""))
    }

    // MARK: - Get List Tracker Callbacks

    @objc func getListTrackerTimeOut() {
        showGetListTrackerError(title: NSLocalizedString("Tracker Timed Out", comment: "Tracker Timed Out"),
                                message: NSLocalizedString("Could not connect to the tracker.", comment: ""))
    }

    @objc func getListTrackerConnectionRefused() {
        showGetListTrackerError(title: NSLocalizedString("Tracker Connection Refused", comment: "Tracker Connection Refused"),
                                message: NSLocalizedString("Connection was refused by the tracker.", comment: ""))
    }

    @objc func getListTrackerHostDown() {
        showGetListTrackerError(title: NSLocalizedString("Tracker Host Down", comment: "Tracker Host Down"),
                                message: NSLocalizedString("Tracker is not responding.", comment: ""))
    }

    @objc func getListTrackerHostUnreachable() {
        showGetListTrackerError(title: NSLocalizedString("Tracker Host Unreachable", comment: "Tracker Host Unreachable"),
                                message: NSLocalizedString("Check your network connectivity.", comment: ""))
    }

    @objc func getListTrackerBadVersion() {
        showGetListTrackerError(title: NSLocalizedString("Incompatible Version", comment: "Incompatible Version"),
                                message: NSLocalizedString("Tracker version doesn't match.", comment: ""))
    }

    @objc func getListTrackerSuccess() {
        stoptracker()

        joinProgressWindow.orderOut(self)

        newGameWindow.endSheet(joinProgressWindow)

        // Convert list to array for displaying
        var table: [NSDictionary] = []
        let sourceTracker = NSNumber(value: GSServerSource.tracker.rawValue)

        var node = nextlist(&trackerlist)
        while let currentNode = node {
            let hostlist = ptrlist(currentNode).assumingMemoryBound(to: TrackerHostList.self).pointee
            let playerName = withUnsafePointer(to: hostlist.game.playername) { ptr in
                String(cString: UnsafeRawPointer(ptr).assumingMemoryBound(to: CChar.self))
            }
            let mapName = withUnsafePointer(to: hostlist.game.mapname) { ptr in
                String(cString: UnsafeRawPointer(ptr).assumingMemoryBound(to: CChar.self))
            }

            let dict: NSDictionary = [
                GSHostPlayerColumn.rawValue: playerName,
                GSMapNameColumn.rawValue: mapName,
                GSPlayersColumn.rawValue: String(format: "%d", hostlist.game.nplayers),
                GSPasswordColumn.rawValue: hostlist.game.passreq != 0 ? "Yes" : "No",
                GSAllowJoinColumn.rawValue: hostlist.game.allowjoin != 0 ? "Yes" : "No",
                GSPausedColumn.rawValue: hostlist.game.pause != 0 ? "Yes" : "No",
                GSHostnameColumn.rawValue: String(cString: inet_ntoa(hostlist.addr)),
                GSPortColumn.rawValue: String(format: "%d", hostlist.game.port),
                GSSourceColumn.rawValue: sourceTracker
            ]
            table.append(dict)
            node = nextlist(currentNode)
        }

        // Free list
        clearlist(&trackerlist, free)

        // Update table
        setJoinTrackerArray(table)
    }

    // MARK: - Port Mapper

    @objc private func portMapperDidFinishWork(_ aNotification: Notification) {
        for portMapping in portMapper.portMappings {
            if portMapping.localPort == UInt16(getservertcpport()) {
                if portMapping.mappingStatus == .mapped && portMapping.transportProtocol == .both {
                    NotificationCenter.default.removeObserver(self, name: .TCMPortMapperDidFinishWork, object: portMapper)

                    if hostTrackerBool {
                        boloGuard(startserverthreadwithtracker(trackerHostName, trackerPort, portMapping.externalPort, playerNameString, hostMapURL!.lastPathComponent, registercallback_callback), "startserverthreadwithtracker")
                    } else {
                        if hostTrackerBool {
                            boloGuard(startserverthreadwithtracker(trackerHostName, trackerPort, UInt16(getservertcpport()), playerNameString, hostMapURL!.lastPathComponent, registercallback_callback), "startserverthreadwithtracker")
                        } else {
                            boloGuard(startserverthread(), "startserverthread")
                            boloGuard(startclient("localhost", UInt16(getservertcpport()), playerNameString, hostPasswordBool ? hostPasswordString : nil), "startclient")
                            boloView.reset()
                        }
                    }
                } else {
                    joinProgressWindow.orderOut(self)
            
                    newGameWindow.endSheet(joinProgressWindow)

                    NotificationCenter.default.removeObserver(self, name: .TCMPortMapperDidFinishWork, object: portMapper)

                    let mappings = portMapper.portMappings
                    for m in mappings {
                        portMapper.removePortMapping(m)
                    }
                    portMapper.start()

                    let alert = NSAlert()
                    alert.messageText = NSLocalizedString("UPnP Failed", comment: "UPnP Failed")
                    alert.informativeText = NSLocalizedString("UPnP was unable to map to a port.  Please check your router settings.", comment: "UPnP Failed reason")
                    alert.beginSheetModal(for: newGameWindow) { _ in }

                    boloGuard(stopserver(), "stopserver")
                }
                break
            }
        }
    }

    // MARK: - Robots

    private func _validateRobotMenuItem(_ item: NSMenuItem) -> Bool {
        robotLock?.lock()
        // The item for manual control has no represented object, and matches
        // when there is no robot. Do not cast with `as AnyObject`, because
        // that changes nil into NSNull.
        item.state = (item.representedObject as? GSRobot) === robot ? .on : .off
        robotLock?.unlock()
        return true
    }

    @objc func choseRobotMenuItem(_ sender: Any?) {
        guard let menuItem = sender as? NSMenuItem else { return }
        let newRobot = menuItem.representedObject as? GSRobot
        if newRobot !== robot {
            do {
                // Load first. When the load fails, the old robot stays in control.
                try newRobot?.load()
                replaceRobot(with: newRobot)
            } catch {
                NSApp.presentError(error)
            }
        }
        // The map view does not exist yet when GSAutomaticallyLoadRobot selects
        // a robot during setup.
        if let boloView = boloView {
            boloView.window?.invalidateCursorRects(for: boloView)
        }
    }

    /// Gives control of the tank to a loaded robot, or to the player when
    /// `newRobot` is nil, and unloads the robot that had control. Call this on
    /// the main thread, without `robotLock` and without the client lock.
    private func replaceRobot(with newRobot: GSRobot?) {
        let oldRobot = robot
        // Take the old robot out of use first, so that no thread steps it during
        // the unload.
        setRobot(nil)
        // Do not have `robotLock` here. The unload waits for the client lock, and
        // the thread that has the client lock can wait for `robotLock`.
        oldRobot?.unload()
        setRobot(newRobot)
    }

    private func setRobot(_ newRobot: GSRobot?) {
        robotLock?.lock()
        robot = newRobot
        robotLock?.unlock()
    }

    private func setupRobotsMenu() {
        let robots = GSRobot.availableRobots
        let failures = GSRobot.loadFailures
        var autoMenu: NSMenuItem? = nil
        let autoName = UserDefaults.standard.string(forKey: "GSAutomaticallyLoadRobot")

        if !robots.isEmpty || !failures.isEmpty {
            let menu = NSMenu(title: "Robots")
            let manualItem = NSMenuItem(title: "Manual Control", action: #selector(choseRobotMenuItem(_:)), keyEquivalent: "")
            menu.addItem(manualItem)
            menu.addItem(.separator())

            for r in robots {
                let item = NSMenuItem(title: r.name, action: #selector(choseRobotMenuItem(_:)), keyEquivalent: "")
                item.representedObject = r
                menu.addItem(item)
                if let autoName = autoName, r.name.hasPrefix(autoName) {
                    autoMenu = item
                }
            }

            addRobotLoadFailures(failures, to: menu)

            // A robot player joins the current game in its own process, as
            // another tank.
            menu.addItem(.separator())
            let addMenu = NSMenu(title: "Add Robot Player")
            for r in robots {
                let item = NSMenuItem(title: r.name, action: #selector(addRobotPlayer(_:)), keyEquivalent: "")
                item.representedObject = r
                addMenu.addItem(item)
            }
            let addItem = NSMenuItem(title: "Add Robot Player", action: nil, keyEquivalent: "")
            addItem.submenu = addMenu
            menu.addItem(addItem)

            let robotItem = NSMenuItem(title: "Robots", action: nil, keyEquivalent: "")
            robotItem.submenu = menu
            NSApp.mainMenu?.addItem(robotItem)
            robotsMenu = menu
            robotPlayers.playersChanged = { [weak self] in self?.updateRobotPlayerItems() }
        }

        if let autoMenu = autoMenu {
            choseRobotMenuItem(autoMenu)
        }
    }

    /// Adds an item that cannot be chosen for each robot that did not load, with the reason.
    private func addRobotLoadFailures(_ failures: [GSRobotLoadFailure], to menu: NSMenu) {
        guard !failures.isEmpty else { return }
        if menu.items.last?.isSeparatorItem == false {
            menu.addItem(.separator())
        }
        let format = NSLocalizedString("%@ — %@", comment: "The name of a robot, then why it did not load")
        for failure in failures {
            // AppKit disables a menu item that has no action.
            let item = NSMenuItem(title: String(format: format, failure.name, failure.reason), action: nil, keyEquivalent: "")
            item.toolTip = failure.explanation
            menu.addItem(item)
        }
    }

    /// Adds a player with the robot of the sender's menu item to the current
    /// game.
    @objc func addRobotPlayer(_ sender: Any?) {
        guard let robot = (sender as? NSMenuItem)?.representedObject as? GSRobot,
              let game = currentGameAddress() else {
            NSSound.beep()
            return
        }
        do {
            try robotPlayers.add(robotURL: robot.bundleURL, robotName: robot.name, to: game)
        } catch {
            NSApp.presentError(error)
        }
    }

    /// Takes the robot player of the sender's menu item out of the game.
    @objc func removeRobotPlayer(_ sender: Any?) {
        guard let player = (sender as? NSMenuItem)?.representedObject as? RobotPlayers.Player else { return }
        robotPlayers.remove(player)
    }

    /// Lists the running robot players at the end of the Robots menu, each
    /// with a check mark. Choosing one takes it out of the game.
    private func updateRobotPlayerItems() {
        guard let menu = robotsMenu else { return }
        for item in menu.items where item.tag == Self.robotPlayerItemTag {
            menu.removeItem(item)
        }
        guard !robotPlayers.players.isEmpty else { return }
        let separator = NSMenuItem.separator()
        separator.tag = Self.robotPlayerItemTag
        menu.addItem(separator)
        for player in robotPlayers.players {
            let item = NSMenuItem(title: player.name, action: #selector(removeRobotPlayer(_:)), keyEquivalent: "")
            item.representedObject = player
            item.state = .on
            item.tag = Self.robotPlayerItemTag
            item.toolTip = NSLocalizedString("Choose to take this robot player out of the game.", comment: "Robot player menu item tool tip")
            menu.addItem(item)
        }
    }

    /// Returns the network address and the password of the game that this
    /// app plays, or nil when it does not play a game.
    private func currentGameAddress() -> RobotPlayers.GameAddress? {
        guard client_running != 0 else { return nil }
        boloGuard(lockclient(), "lockclient")
        defer { boloGuard(unlockclient(), "unlockclient") }
        guard client.player >= 0, let hostname = client.hostname else { return nil }
        let password: String? = client.passreq != 0
            ? withUnsafePointer(to: client.pass) { String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self)) }
            : nil
        return RobotPlayers.GameAddress(host: String(cString: hostname), port: UInt16(bigEndian: client.srvaddr.sin_port),
                                        password: password)
    }

    @objc func clientLoopUpdate() {
        autoreleasepool {
            robotLock?.lock()
            robot?.step()
            robotLock?.unlock()
        }
    }

    @objc func sendMessageToRobot(_ string: String) {
        robotLock?.lock()
        let myName = withUnsafePointer(to: client.name) { ptr in
            String(cString: UnsafeRawPointer(ptr).assumingMemoryBound(to: CChar.self))
        }
        let myPrefix = "\(myName):"
        if !string.hasPrefix(myPrefix) {
            robot?.receivedMessage(string)
        }
        robotLock?.unlock()
    }

    // requestConnection is defined above near the property accessors

    // MARK: - Bonjour

    @objc func clearBonjourEntries() {
        joinTrackerArray.removeAll(where: { ($0[GSSourceColumn.rawValue] as? NSNumber)?.intValue == GSServerSource.bonjour.rawValue })
        setJoinTrackerArray(joinTrackerArray)
    }
}

// MARK: - C Callback Trampolines (called from BoloCallbacks.m)

// These are Swift functions that the C callbacks in BoloCallbacks.m will dispatch to.
// They use DispatchQueue.main.async instead of performSelectorOnMainThread.

func registercallback_callback(_ status: Int32) {
    autoreleasepool {
        guard let controller = BoloGlobals.controller else { return }
        switch Int(status) {
        case kRegisterRESOLVING:
            DispatchQueue.main.async { controller.updateJoinProgressStatus(NSLocalizedString("Resolving Tracker...", comment: "")) }
        case kRegisterCONNECTING:
            DispatchQueue.main.async { controller.updateJoinProgressStatus(NSLocalizedString("Connecting to Tracker...", comment: "")) }
        case kRegisterSENDINGDATA:
            DispatchQueue.main.async { controller.updateJoinProgressStatus(NSLocalizedString("Sending Data...", comment: "")) }
        case kRegisterTESTINGTCP:
            DispatchQueue.main.async { controller.updateJoinProgressStatus(NSLocalizedString("Testing TCP Port...", comment: "")) }
        case kRegisterTESTINGUDP:
            DispatchQueue.main.async { controller.updateJoinProgressStatus(NSLocalizedString("Testing UDP Port...", comment: "")) }
        case kRegisterSUCCESS:
            DispatchQueue.main.async { controller.registerSuccess() }
        case kRegisterEHOSTNORECOVERY:
            DispatchQueue.main.async { controller.trackerDNSError(String(cString: hstrerror(NO_RECOVERY))) }
        case kRegisterEHOSTNOTFOUND:
            DispatchQueue.main.async { controller.trackerDNSError(String(cString: hstrerror(HOST_NOT_FOUND))) }
        case kRegisterEHOSTNODATA:
            DispatchQueue.main.async { controller.trackerDNSError(String(cString: hstrerror(NO_DATA))) }
        case kRegisterETIMEOUT:
            DispatchQueue.main.async { controller.registerTrackerTimeOut() }
        case kRegisterECONNREFUSED:
            DispatchQueue.main.async { controller.registerTrackerConnectionRefused() }
        case kRegisterEHOSTDOWN:
            DispatchQueue.main.async { controller.registerTrackerHostDown() }
        case kRegisterEHOSTUNREACH:
            DispatchQueue.main.async { controller.registerTrackerHostUnreachable() }
        case kRegisterEBADVERSION:
            DispatchQueue.main.async { controller.registerTrackerBadVersion() }
        case kRegisterETCPCLOSED:
            DispatchQueue.main.async { controller.registerTrackerTCPPortBlocked() }
        case kRegisterEUDPCLOSED:
            DispatchQueue.main.async { controller.registerTrackerUDPPortBlocked() }
        case kRegisterECONNRESET:
            DispatchQueue.main.async { controller.registerTrackerConnectionReset() }
        default:
            assertionFailure("Unknown register callback status: \(status)")
        }
    }
}

func getlisttrackerstatus_callback(_ status: Int32) {
    autoreleasepool {
        guard let controller = BoloGlobals.controller else { return }
        switch Int(status) {
        case kGetListTrackerRESOLVING:
            DispatchQueue.main.async { controller.updateJoinProgressStatus(NSLocalizedString("Resolving Tracker...", comment: "")) }
        case kGetListTrackerCONNECTING:
            DispatchQueue.main.async { controller.updateJoinProgressStatus(NSLocalizedString("Connecting to Tracker...", comment: "")) }
        case kGetListTrackerGETTINGLIST:
            DispatchQueue.main.async { controller.updateJoinProgressStatus(NSLocalizedString("Receving Game List...", comment: "")) }
        case kGetListTrackerSUCCESS:
            DispatchQueue.main.async { controller.getListTrackerSuccess() }
        case kGetListTrackerECONNABORTED:
            break // error caused by user cancel
        case kGetListTrackerEPIPE:
            break
        case kGetListTrackerEHOSTNOTFOUND:
            DispatchQueue.main.async { controller.trackerDNSError(String(cString: hstrerror(HOST_NOT_FOUND))) }
        case kGetListTrackerEHOSTNORECOVERY:
            DispatchQueue.main.async { controller.trackerDNSError(String(cString: hstrerror(NO_RECOVERY))) }
        case kGetListTrackerEHOSTNODATA:
            DispatchQueue.main.async { controller.trackerDNSError(String(cString: hstrerror(NO_DATA))) }
        case kGetListTrackerETIMEOUT:
            DispatchQueue.main.async { controller.getListTrackerTimeOut() }
        case kGetListTrackerECONNREFUSED:
            DispatchQueue.main.async { controller.getListTrackerConnectionRefused() }
        case kGetListTrackerEHOSTDOWN:
            DispatchQueue.main.async { controller.getListTrackerHostDown() }
        case kGetListTrackerEHOSTUNREACH:
            DispatchQueue.main.async { controller.getListTrackerHostUnreachable() }
        case kGetListTrackerEBADVERSION:
            DispatchQueue.main.async { controller.getListTrackerBadVersion() }
        default:
            assertionFailure("Unknown getlisttracker status: \(status)")
        }
    }
}
