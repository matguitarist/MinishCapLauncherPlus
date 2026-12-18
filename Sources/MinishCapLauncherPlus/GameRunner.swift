import AppKit
import ProcessKit
import MinishCapLauncherPlusKit
import SwiftData

/// Starts and watches the game for one profile (S-005). Ported from SM Launcher Plus's GameRunner:
/// MinishCapRecomp is a plain arm64 executable built on this Mac.
@MainActor
final class GameRunner {
    let profileID: UUID
    let startedAt = Date.now
    /// The game's own output for this run, in `Logs/<profile>/`.
    let log: URL
    private let process: Shell.RunningCommand
    private let rom: GameLaunch.ROMFile
    private(set) var stoppedByUser = false
    /// The game's folder, and the crash files in it before this run (S-005).
    let gameFolder: URL
    let crashFilesBefore: Set<String>
    /// The game's process id, for the report.
    private(set) var pid: Int32 = 0

    static func logFolder(for profile: Profile) -> URL {
        DataFolder.url.appending(path: "Logs/\(profile.uuid.uuidString)", directoryHint: .isDirectory)
    }

    enum StartError: Error, Equatable {
        case gameMissing, rom(GameLaunch.ROMProblem), couldNotStart(String)

        /// The ROM is gone or changed: the page offers Choose….
        var needsROM: Bool { if case .rom(let problem) = self { problem != .unwritable } else { false } }

        var message: String {
            switch self {
            case .gameMissing: String(localized: "The game files of this profile are missing. Build the game again.")
            case .rom(.missing): String(localized: "Your ROM can't be found. The game needs it every time it starts; if it was moved or deleted, choose it again.")
            case .rom(.changed): String(localized: "Your ROM has changed since it was checked. Choose it again.")
            case .rom(.unwritable): String(localized: "Unable to prepare your ROM for the game. There may not be enough space on the disk.")
            case .couldNotStart(let reason): String(localized: "Unable to start the game: \(reason)")
            }
        }
    }

    /// Launches the game. `extraArguments` and `environment` let the self-test run it headless.
    init(profile: Profile, rom source: ROMCheck.ROM, extraArguments: [String] = [], environment extra: [String: String] = [:],
         onExit: @escaping @MainActor (Int32) -> Void) async throws(StartError) {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: profile.executable.path) else { throw .gameMissing }
        do { rom = try await GameLaunch.prepareROM(source, root: DataFolder.runROM) } catch { throw .rom(error) }

        let logs = Self.logFolder(for: profile)
        try? fm.createDirectory(at: logs, withIntermediateDirectories: true)
        Self.pruneLogs(in: logs, keep: 4)
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)).replacingOccurrences(of: ":", with: "-")
        log = logs.appending(path: "\(stamp).log")
        fm.createFile(atPath: log.path, contents: nil)
        profileID = profile.uuid
        gameFolder = profile.gameFolder
        crashFilesBefore = GameReport.crashFiles(in: profile.gameFolder)

        // The game keeps its settings and diagnostics beside itself, the save in saves/; its output and errors go to the log.
        let environment = GameLaunch.effectEnvironment(game: profile.gameFolder)
            .merging(GameLaunch.soundEnvironment(game: profile.gameFolder, switches: profile.game.soundSwitches)) { _, sound in sound }
            .merging(extra) { _, given in given }
        let options = Shell.Options(directory: profile.gameFolder, environment: environment, stdout: .file(log), stderr: .merged)
        let rom = rom
        try? fm.createDirectory(at: profile.saveFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            process = try Shell.start(profile.executable.path,
                                      GameLaunch.arguments(rom: rom.url, save: profile.saveFile,
                                                           extra: GameLaunch.settingsArguments(game: profile.gameFolder) + extraArguments),
                                      options: options) { output in
                // A signal is reported by its number, as before (15 when stopped), not as 128 + the signal.
                let status = output.signal ?? output.status
                // The temporary ROM copy goes the moment the game quits.
                rom.discard()
                Task { @MainActor in onExit(status) }
            }
        } catch {
            rom.discard()
            throw .couldNotStart(error.localizedDescription)
        }
        pid = process.pid
    }

    var isRunning: Bool { process.isRunning }

    /// Stops the game and anything it started: SIGTERM, then SIGKILL if it hasn't quit after a few seconds.
    func stop() {
        stoppedByUser = true
        process.stop()
    }

    /// Keeps the newest `keep` logs, so with the new one there are at most keep + 1.
    static func pruneLogs(in folder: URL, keep: Int) {
        let fm = FileManager.default
        let logs = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "log" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in logs.dropFirst(keep) { try? fm.removeItem(at: old) }
    }
}

extension AppModel {
    /// True from Play until the game has quit, including while the ROM is read out of its archive.
    var isPlaying: Bool { playStartedAt != nil || startingGame }

    /// Play (Return, ⌘R): starts the current profile with the player's ROM.
    func play(extraArguments: [String] = [], environment: [String: String] = [:]) async {
        guard game == nil, !startingGame, install == nil, let profile = currentProfile else { return }
        startingGame = true
        defer { startingGame = false }
        playFailure = nil
        lastGameFailure = nil
        guard let source = rom(for: profile.game) else {
            playFailure = .rom(.missing)
            return
        }
        log.post(.info, "Starting \(profile.name) (\(profile.gameVersion)) from \(profile.gameFolder.path)", source: "Play")
        // The buttons of the controller in use. Failing that, the game starts with the last ones.
        do {
            if BuildRecipe.hasControllerMapping(version: profile.gameVersion) {
                try PadMappings.prepareLaunch(game: profile.gameFolder, controller: controllers.current)
            }
        } catch {
            log.post(.error, "Unable to set the controller's buttons: \(error.localizedDescription)", source: "Play")
        }
        do {
            // The game plays with SDL's first controller: it sees only the one in use, so that's the one.
            let environment = GameLaunch.controllerEnvironment(controllers.current).merging(environment) { _, given in given }
            game = try await GameRunner(profile: profile, rom: source.rom, extraArguments: extraArguments, environment: environment) { [weak self] status in
                self?.gameEnded(status: status)
            }
        } catch {
            log.post(.error, "\(error.message) (\(error))", source: "Play")
            playFailure = error
        }
    }

    func stopGame() {
        if game != nil { log.post(.info, "Stop", source: "Play") }
        game?.stop()
    }

    private func gameEnded(status: Int32) {
        guard let game else { return }
        let profiles = (try? context.fetch(FetchDescriptor<Profile>())) ?? []
        if let profile = profiles.first(where: { $0.uuid == game.profileID }) {
            profile.playTime += Date.now.timeIntervalSince(game.startedAt)
            profile.lastPlayedAt = .now
            try? context.save()
        }
        let crashFiles = GameReport.crashFiles(in: game.gameFolder)
        if GameReport.isFailure(status: status, stoppedByUser: game.stoppedByUser, crashFilesBefore: game.crashFilesBefore, after: crashFiles) {
            lastGameFailure = GameFailure(profile: game.profileID, log: game.log, status: status, pid: game.pid, gameFolder: game.gameFolder,
                                          newCrashFiles: crashFiles.subtracting(game.crashFilesBefore).sorted())
        }
        let seconds = Int(Date.now.timeIntervalSince(game.startedAt))
        log.post(status == 0 || game.stoppedByUser ? .info : .error,
                 "The game ended after \(seconds) s with status \(status)\(game.stoppedByUser ? " (stopped)" : ""). Log: \(game.log.path)",
                 source: "Play")
        self.game = nil
    }
}

/// A run that ended with an error code or a crash file (S-005).
struct GameFailure: Equatable {
    var profile: UUID
    var log: URL
    var status: Int32
    var pid: Int32
    var gameFolder: URL
    var newCrashFiles: [String]
}

/// The game log shown in a sheet.
struct LogSheetItem: Identifiable, Equatable {
    var log: URL
    var profileName: String
    var id: URL { log }
}

extension AppModel {
    /// Show Log on the failure banner: the failed run's log in a sheet.
    func showGameLog() {
        guard let failure = lastGameFailure else { return }
        let name = currentProfile?.name ?? activeGame.name
        logSheet = LogSheetItem(log: failure.log, profileName: name)
    }

    /// Where Report a Problem saves its zip: the Desktop, or the test data folder.
    static var reportFolder: URL {
        Store.isOverridden ? DataFolder.url.appending(path: "Reports", directoryHint: .isDirectory) : URL.desktopDirectory
    }

    /// Report a Problem: the game's log, diagnostics and coverage report, zipped, then shown in Finder.
    @discardableResult
    func reportProblem(reveal: Bool = true) async -> URL? {
        guard let failure = lastGameFailure else { return nil }
        let profile = currentProfile
        let files = GameReport.files(game: failure.gameFolder, sessionLog: failure.log, pid: failure.pid)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let about = """
        Minish Cap Launcher Plus \(version)
        \(profile?.game.port ?? activeGame.port), recipe \(profile?.gameVersion ?? "?")
        macOS \(ProcessInfo.processInfo.operatingSystemVersionString), arm64
        Exit code: \(failure.status)
        New crash files: \(failure.newCrashFiles.isEmpty ? "none" : failure.newCrashFiles.joined(separator: ", "))
        Date: \(Date.now.formatted(.iso8601))

        What happened, and roughly when:

        """
        let folder = Self.reportFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            // Off the main actor, so the window stays live while zip runs.
            let zip = try await GameReport.zipReport(files: files, about: about, in: folder, port: profile?.game.port ?? activeGame.port)
            log.post(.info, "Saved a problem report with \(files.count) files: \(zip.path)", source: "Report")
            if reveal { NSWorkspace.shared.activateFileViewerSelecting([zip]) }
            reportError = nil
            return zip
        } catch {
            log.post(.error, "Report a Problem failed: \(error)", source: "Report")
            reportError = error == .nothingToReport
                ? String(localized: "The game left nothing to report.")
                : String(localized: "Unable to save the report. There may not be enough space on the disk.")
            return nil
        }
    }
}
