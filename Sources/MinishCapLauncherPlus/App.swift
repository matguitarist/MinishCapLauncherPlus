import AppKit
import AppShellUpdates
import AppTestKit
import ControllerKit
import FileKit
import LogKit
import LogKitUI
import ProcessKit
import SwiftData
import SwiftUI
import MinishCapLauncherPlusKit

// MinishCapLauncherPlus
//   MinishCapLauncherPlus                      the app
//   APP_STORE=<file> MinishCapLauncherPlus     use the database <file> (in /tmp) instead of the real one; nothing outside it changes
//   APP_SNAPSHOT=<dir> MinishCapLauncherPlus   save a PNG of every sidebar page and Settings tab in light and dark mode, then quit
//   APP_SEED=1 MinishCapLauncherPlus           with APP_STORE: sample log lines for the snapshots (tools/snap.sh)
//   MinishCapLauncherPlus --selftest           run the self-test on a /tmp store and quit with 0 or 1 (tools/selftest.sh)
//   APP_ACCENT=<id> MinishCapLauncherPlus      run with another accent from Theme.all (UI/Theme.swift)
//   APP_GRID=1 MinishCapLauncherPlus           draw the 8 pt grid and the layout probes over the window

@main
struct MinishCapLauncherPlusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel(container: Store.makeContainer())

    var body: some Scene {
        Window("Minish Cap Launcher Plus", id: "main") {
            ContentView()
                .environment(model)
                .whatsNew(app: "Minish Cap Launcher Plus", repository: "matguitarist/MinishCapLauncherPlus")
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: 820, minHeight: 520)
                .modelContainer(model.container)
        }
        .defaultSize(width: 1000, height: 680)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            ToolbarCommands()
            CommandGroup(replacing: .newItem) {
                Button("Choose ROM…") { model.sidebar = SidebarItem(model.activeGame); model.forceWelcome = true; model.showChooser = true }
                    .keyboardShortcut("o")
                    .disabled(model.isCheckingROM)
            }
            CommandMenu("Game") {
                Button("Play") { model.sidebar = SidebarItem(model.activeGame); Task { await model.play() } }
                    .keyboardShortcut("r")
                    .disabled(model.isPlaying || model.install != nil || model.currentProfile == nil)
                Button("Stop") { model.sidebar = SidebarItem(model.activeGame); model.confirmStop = true }
                    .keyboardShortcut(".")
                    .disabled(!model.isPlaying)
            }
            CommandMenu("Profile") {
                let profile = model.currentProfile
                let off = profile == nil || model.renameTarget != nil || model.deleteTarget != nil
                Button("Rename…") { model.renameTarget = profile }
                    .disabled(off)
                Button("Duplicate") { if let profile { model.startDuplicate(profile) } }
                    .keyboardShortcut("d")
                    .disabled(off || model.duplicating || profile.map(model.isBusy) == true)
                Button("Show in Finder") { if let profile { model.reveal(profile) } }
                    .keyboardShortcut("r", modifiers: [.command, .option])
                    .disabled(off)
                Divider()
                Button("Back Up Saves") { if let profile { model.startBackup(profile) } }
                    .keyboardShortcut("b")
                    .disabled(off || model.backingUp || model.backupsFor != nil)
                Button("Saves…") { model.backupsFor = profile }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
                    .disabled(off || model.backupsFor != nil)
                Divider()
                Button("Delete…") { model.deleteTarget = profile }
                    .keyboardShortcut(.delete)
                    .disabled(off || profile.map(model.isBusy) == true)
            }
            PageCommands(pages: SidebarItem.allCases, title: \.title) { model.sidebar = $0 }
            StandardCommands(app: "Minish Cap Launcher Plus", repository: "matguitarist/MinishCapLauncherPlus",
                             updates: AppUpdates(isAvailable: AppUpdater.shared.isAvailable) { AppUpdater.shared.checkForUpdates() },
                             about: { AboutCredits.show(versions: model.newestVersions) },
                             log: .page { model.sidebar = .log },
                             logShortcut: KeyboardShortcut("l", modifiers: [.command, .option])) {
                Button("MinishCapRecomp on GitHub") {
                    NSWorkspace.shared.open(Credits.project)
                }
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .themed()
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        _ = AppUpdater.shared
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// The app's state: the database, the sidebar, the Settings tab, and the log.
@Observable
final class AppModel {
    var sidebar: SidebarItem? = .minishCap {
        didSet { if let game = sidebar?.game { activeGame = game } }
    }
    /// The game whose page is open, or was last (S-042). Builds, the welcome page and Play follow it.
    var activeGame: Game = .minishCap
    /// S-043: each game's art from the player's media folder, found at launch and when a ROM is chosen.
    var gameArt: [Game: GameArt] = [:]
    /// S-048: the RetroAchievements account and each game's achievements.
    let achievements = Achievements.makeLibrary()
    var showsArt = Store.isOverridden || UserDefaults.standard.object(forKey: AppModel.showsArtKey) as? Bool ?? true {
        didSet {
            if !Store.isOverridden { UserDefaults.standard.set(showsArt, forKey: AppModel.showsArtKey) }
            refreshArt()
        }
    }
    /// A folder the player chose for art, instead of the usual ones.
    var artFolder: URL? = Store.isOverridden ? nil : UserDefaults.standard.string(forKey: AppModel.artFolderKey).map { URL(fileURLWithPath: $0, isDirectory: true) } {
        didSet {
            if !Store.isOverridden { UserDefaults.standard.set(artFolder?.path, forKey: AppModel.artFolderKey) }
            refreshArt()
        }
    }
    var settingsTab: SettingsTab = .general
    /// The connected controllers, for Settings › Controls and for the buttons a game starts with.
    let controllers = ControllerMonitor.forApp()
    /// The button icons the player chose; nil follows the controller.
    var controllerIcons: ControllerFamily? = Store.isOverridden ? nil : UserDefaults.standard.string(forKey: AppModel.controllerIconsKey).flatMap(ControllerFamily.init) {
        didSet {
            controllers.chosenIcons = controllerIcons
            if !Store.isOverridden { UserDefaults.standard.set(controllerIcons?.rawValue, forKey: AppModel.controllerIconsKey) }
        }
    }
    var language = AppLanguage.current {
        didSet { language.apply() }
    }
    var checksForUpdates = AppUpdater.shared.automaticallyChecks {
        didSet { AppUpdater.shared.automaticallyChecks = checksForUpdates }
    }
    var offersTestBuilds = Store.isOverridden ? false : UserDefaults.standard.bool(forKey: AppModel.offersTestBuildsKey) {
        didSet {
            if !Store.isOverridden { UserDefaults.standard.set(offersTestBuilds, forKey: AppModel.offersTestBuildsKey) }
        }
    }
    var upstreamStates: [Game: UpstreamCheckState] = Store.isOverridden ? [:] : (UpdateSchedule.readCache([Game: UpstreamCheckState].self, from: DataFolder.upstreamCache) ?? [:])
    var checkingUpstream = false
    var upstreamCheckError: String?
    var showUpstreamChanges = false

    let container: ModelContainer
    var context: ModelContext { container.mainContext }
    let log = Store.log
    /// Kept for the whole session, so filters survive leaving the Log page.
    let logViewer: LogViewerModel

    /// S-001: each game's welcome page state, and the open panel.
    var welcomeStates: [Game: WelcomeState] = [:]
    /// The welcome page state of the game whose page is open.
    var welcome: WelcomeState {
        get { welcomeStates[activeGame] ?? .empty }
        set { welcomeStates[activeGame] = newValue }
    }
    var showChooser = false
    /// The profile shown on the Play page (S-003); nil picks the newest.
    var selection: UUID?
    /// The welcome page is open over an installed profile, to choose another ROM (⌘O).
    var forceWelcome = false

    /// Every profile, newest first.
    var profiles: [Profile] {
        (try? context.fetch(FetchDescriptor<Profile>(sortBy: [SortDescriptor(\.installedAt, order: .reverse)]))) ?? []
    }

    /// A game's most recently installed profile.
    func newestProfile(of game: Game) -> Profile? { profiles.first { $0.game == game } }

    /// Each built game's newest recipe, for About.
    var newestVersions: [Game: String] {
        Dictionary(uniqueKeysWithValues: Game.allCases.compactMap { game in newestProfile(of: game).map { (game, $0.gameVersion) } })
    }

    /// The open game's selected profile, or its most recently installed one.
    var currentProfile: Profile? {
        let mine = profiles.filter { $0.game == activeGame }
        return mine.first { $0.uuid == selection } ?? mine.first
    }

    /// S-002: the install in progress, shown in place of the welcome page.
    /// S-004: the game while it runs.
    var game: GameRunner? { didSet { playStartedAt = game?.startedAt } }
    /// When the running game started; the Play page shows Playing… and the timer while it's set.
    var playStartedAt: Date?
    /// Play was pressed and the game is being prepared (its ROM read out of a .zip or .7z).
    var startingGame = false
    /// Why Play didn't start, shown under the button.
    var playFailure: GameRunner.StartError?
    var confirmStop = false
    /// S-005: the last run failed; the Play page shows a banner until the next Play.
    var lastGameFailure: GameFailure?
    var logSheet: LogSheetItem?
    var reportError: String?

    var install: InstallState?
    var installTask: Task<Void, Never>?
    /// Stops the build tool that's running when the player cancels.
    var buildCancel: Shell.CancelFlag?

    /// S-013: the data folder move in progress (bytes copied of total), and why the last one failed.
    var dataMove: (done: Int64, total: Int64)?
    var dataMoveError: String?
    /// Counts finished moves, so pages that hold a path into the data folder are rebuilt.
    var dataFolderMoves = 0

    /// S-032: the profile being renamed or deleted (the dialogs ask), a duplicate in progress, and what the last action did.
    var renameTarget: Profile?
    var deleteTarget: Profile?
    var duplicating = false
    var profileMessage: ProfileMessage?
    /// S-033: the profile whose Saves sheet is open, a backup or restore in progress, and what it did.
    var backupsFor: Profile?
    var backingUp = false
    var backupMessage: String?
    var backupError: String?

    var isCheckingROM: Bool {
        if case .checking = welcome { return true }
        return false
    }

    init(container: ModelContainer) {
        self.container = container
        logViewer = LogViewerModel(store: Store.log)
        for game in Game.allCases where rom(for: game) != nil { welcomeStates[game] = .ready }
        controllers.chosenIcons = controllerIcons
        if !Store.isOverridden {
            Task { await checkForUpstreamUpdate() }
        }
    }

    /// The open game's accepted ROM, kept where it is.
    var rom: RomSource? { rom(for: activeGame) }

    /// A game's accepted ROM (S-040).
    func rom(for game: Game) -> RomSource? {
        ((try? context.fetch(FetchDescriptor<RomSource>())) ?? []).first { $0.game == game }
    }

    /// Checks a .gba, .zip or .7z and, when it's the supported ROM, keeps it (S-001).
    /// Only a bookmark to the file is saved; the ROM itself is never copied.
    func choose(_ url: URL) async {
        welcome = .checking(url.lastPathComponent)
        let result = await Task.detached(priority: .userInitiated) { () async -> Result<ROMCheck.ROM, ROMCheck.Problem> in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do throws(ROMCheck.Problem) { return .success(try await ROMCheck.check(url, games: Game.allCases)) } catch { return .failure(error) }
        }.value
        switch result {
        case .success(let found):
            log.post(.info, "ROM accepted: \(found.url.path)\(found.member.isEmpty ? "" : " (\(found.member))")", source: "ROM")
            for old in (try? context.fetch(FetchDescriptor<RomSource>())) ?? [] where old.game == found.game { context.delete(old) }
            context.insert(RomSource(rom: found))
            try? context.save()
            // The other game's ROM, dropped on this game's page, opens that game's page (S-040).
            if found.game != activeGame {
                welcomeStates[activeGame] = rom == nil ? .empty : .ready
                sidebar = SidebarItem(found.game)
            }
            welcomeStates[found.game] = .ready
            refreshArt()
        case .failure(let problem):
            log.post(.warning, "ROM refused: \(url.path): \(problem)", source: "ROM")
            welcome = .failed(problem, url.lastPathComponent)
        }
    }

    /// Moves the data folder into `parent` (S-013). Not while the game runs or an install is going.
    /// The database stays where it is; profiles, builds and logs move.
    func moveDataFolder(into parent: URL) async {
        guard game == nil, install == nil, dataMove == nil else { return }
        dataMoveError = nil
        dataMove = (0, 0)
        let source = DataFolder.url
        let keeping = DataFolder.keeping(for: source)
        let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, FolderMove.Failure> in
            let scoped = parent.startAccessingSecurityScopedResource()
            defer { if scoped { parent.stopAccessingSecurityScopedResource() } }
            return Result { () throws(FolderMove.Failure) in
                try FolderMove.move(source, into: parent, keeping: keeping) { done, total in
                    Task { @MainActor in self.dataMove = (done, total) }
                }
            }
        }.value
        switch result {
        case .success(let moved):
            log.post(.info, "Moved the data folder from \(source.path) to \(moved.path)", source: "Data")
            DataFolder.setLocation(moved)
            dataFolderMoves += 1
        case .failure(let failure):
            log.post(.error, "Unable to move the data folder to \(parent.path): \(failure)", source: "Data")
            dataMoveError = failure.message
        }
        dataMove = nil
    }

    /// Called once at launch.
    func load() {
        let profiles = (try? context.fetchCount(FetchDescriptor<Profile>())) ?? 0
        log.post(.info, "Opened the database (\(profiles) profiles)", source: "App")
        // A temporary ROM copy left by a crash or a forced quit.
        GameLaunch.removeLeftoverROMs(in: DataFolder.runROM)
        DataFolder.removeOldBuildFolders()
        refreshArt()
        if DataFolder.isMissing { log.post(.warning, "The data folder's disk isn't connected: \(DataFolder.url.path)", source: "Data") }
    }
}

/// Where the data lives: ~/Library/Application Support/MinishCapLauncherPlus/MinishCapLauncherPlus.store.
/// With APP_STORE set (tests, snapshots, self-test), the database is that file instead,
/// which must be in /tmp (AppTestKit quits with 1 otherwise), and the log sits next to it.
nonisolated enum Store {
    /// True when APP_STORE points somewhere else (tests, snapshots, self-test). The shared UI files read it.
    static var isOverridden: Bool { TestRun.isTestRun() }

    static var url: URL {
        // Test runs never touch the real database.
        if let test = TestRun.store() { return test }
        let dir = URL.applicationSupportDirectory.appending(path: "MinishCapLauncherPlus", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "MinishCapLauncherPlus.store")
    }

    static func makeContainer() -> ModelContainer {
        do {
            return try ModelContainer(for: Profile.self, RomSource.self, configurations: ModelConfiguration(url: url))
        } catch {
            fatalError("Could not open the database at \(url.path): \(error)")
        }
    }

    /// ~/Library/Logs/MinishCapLauncherPlus/MinishCapLauncherPlus.log, or next to APP_STORE.
    static var logURL: URL {
        isOverridden ? url.deletingPathExtension().appendingPathExtension("log") : LogStore.defaultFileURL(app: "MinishCapLauncherPlus")
    }

    @MainActor static let log = LogStore(fileURL: logURL)
}
