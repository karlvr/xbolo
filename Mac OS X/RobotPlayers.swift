//
//  RobotPlayers.swift
//  XBolo
//
//  Starts and stops robot players that join the current game.
//

import Foundation

/// Starts and stops robot players: `xbolo-brain` processes that join a game
/// over the network, one process for each player.
///
/// Use `add(robotURL:robotName:to:)` to add a player to a game and `remove(_:)` to take it
/// out of the game. A player also leaves when its process ends, for example
/// when the game ends. Each player records its game in its own folder under
/// `recordingsURL`. Use an instance on the main thread only.
final class RobotPlayers {

    /// A robot player that runs in its own process.
    final class Player {
        /// The player name in the game, for example “Autopilot 2”.
        let name: String
        /// The folder of the recording of the player's game.
        let recordingURL: URL
        fileprivate let process: Process

        fileprivate init(name: String, recordingURL: URL, process: Process) {
            self.name = name
            self.recordingURL = recordingURL
            self.process = process
        }
    }

    /// The network address and the password of a game.
    struct GameAddress {
        let host: String
        let port: UInt16
        /// The password of the game, or nil when the game does not need one.
        let password: String?
    }

    /// The players that run now, in the order in which they joined.
    private(set) var players: [Player] = []

    /// Called on the main thread after a player starts or ends.
    var playersChanged: (() -> Void)?

    /// The folder that holds a folder with the recording of each robot
    /// player's game.
    static var recordingsURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("XBolo/Robot Games", isDirectory: true)
    }

    /// Starts a player with the robot in the bundle at `robotURL`, named
    /// after `robotName`, that joins the game at `game`. Throws when the
    /// process cannot start.
    @discardableResult
    func add(robotURL: URL, robotName: String, to game: GameAddress) throws -> Player {
        guard let executable = Bundle.main.url(forAuxiliaryExecutable: "xbolo-brain") else {
            throw CocoaError(.executableNotLoadable)
        }
        let name = nextName(for: robotName)
        let stamp = Self.folderDateFormatter.string(from: Date())
        let recordingURL = Self.recordingsURL.appendingPathComponent("\(stamp) \(name)", isDirectory: true)
        try FileManager.default.createDirectory(at: recordingURL, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = executable
        var arguments = ["--host", game.host, "--port", String(game.port), "--robot", robotURL.path,
                         "--name", name, "--out", recordingURL.path]
        if let password = game.password {
            arguments += ["--password", password]
        }
        process.arguments = arguments
        let output = recordingURL.appendingPathComponent("output.log")
        FileManager.default.createFile(atPath: output.path, contents: nil)
        process.standardOutput = try FileHandle(forWritingTo: output)
        process.standardError = process.standardOutput

        let player = Player(name: name, recordingURL: recordingURL, process: process)
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.ended(player)
            }
        }
        try process.run()
        players.append(player)
        playersChanged?()
        return player
    }

    /// Takes `player` out of its game. The player leaves the game, and the
    /// list loses it when its process ends.
    func remove(_ player: Player) {
        if player.process.isRunning {
            player.process.terminate()
        }
    }

    /// Takes every player out of its game.
    func removeAll() {
        players.forEach(remove)
    }

    // MARK: - Private

    private static let folderDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return formatter
    }()

    /// The longest player name that the game keeps, in UTF-8 bytes.
    private static let maxNameLength = 15

    /// Returns a player name from the robot name and the lowest number that
    /// no running player has, for example “Autopilot 1” for the robot
    /// “Standard Autopilot”. The game keeps only `maxNameLength` bytes of a
    /// name, so a long robot name gives its last word, or “Robot”.
    private func nextName(for robotName: String) -> String {
        let taken = Set(players.map(\.name))
        var number = 1
        while taken.contains(Self.name(robotName, number)) {
            number += 1
        }
        return Self.name(robotName, number)
    }

    /// Returns the name of the player `number` of the robot `robotName`,
    /// short enough for the game.
    private static func name(_ robotName: String, _ number: Int) -> String {
        let lastWord = robotName.split(separator: " ").last.map(String.init) ?? robotName
        for base in [robotName, lastWord, "Robot"] where "\(base) \(number)".utf8.count <= maxNameLength {
            return "\(base) \(number)"
        }
        return "Robot"
    }

    private func ended(_ player: Player) {
        players.removeAll { $0 === player }
        playersChanged?()
    }
}
