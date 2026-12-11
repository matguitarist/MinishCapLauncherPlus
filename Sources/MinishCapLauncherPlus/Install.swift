import FileKit
import ProcessKit
import Foundation
import MinishCapLauncherPlusKit

/// Where builds, profiles, saves and logs live: ~/Library/Application Support/MinishCapLauncherPlus,
/// or `<test store>-data` next to APP_STORE. The player can move it (S-013); the database stays behind.
nonisolated enum DataFolder {
    static let defaultsKey = "dataFolder"
    /// Test and snapshot runs keep their moved location in memory, never in the real defaults.
    nonisolated(unsafe) static var testLocation: URL?

    static var defaultURL: URL {
        Store.isOverridden
            ? Store.url.deletingLastPathComponent().appending(path: Store.url.deletingPathExtension().lastPathComponent + "-data", directoryHint: .isDirectory)
            : URL.applicationSupportDirectory.appending(path: "MinishCapLauncherPlus", directoryHint: .isDirectory)
    }

    /// The location the player chose, if any.
    private static var chosen: URL? {
        Store.isOverridden ? testLocation : UserDefaults.standard.string(forKey: defaultsKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// The chosen location, or the default.
    static var url: URL {
        let base = chosen ?? defaultURL
        // Never recreate a folder on a disk that's unplugged: that would make a fake /Volumes/<disk>.
        if chosen == nil || FileManager.default.fileExists(atPath: base.deletingLastPathComponent().path) {
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: chosen == nil)
        }
        return base
    }

    /// Remembers a new location; the default location is stored as no choice.
    static func setLocation(_ url: URL) {
        let isDefault = url.standardizedFileURL.resolvingSymlinksInPath().path == defaultURL.standardizedFileURL.resolvingSymlinksInPath().path
        if Store.isOverridden {
            testLocation = isDefault ? nil : url
        } else if isDefault {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
        } else {
            UserDefaults.standard.set(url.path, forKey: defaultsKey)
        }
    }

    /// The data was moved to a disk that isn't connected now.
    static var isMissing: Bool {
        guard let chosen else { return false }
        return !FileManager.default.fileExists(atPath: chosen.deletingLastPathComponent().path)
    }

    /// What stays behind when the data folder moves: the database, when it sits in the folder (the default).
    static func keeping(for folder: URL) -> Set<String> {
        FolderMove.databaseFiles(store: Store.url, in: folder)
    }

    /// Profiles, builds and logs, without the database.
    static func size() -> Int64 {
        let folder = url
        return FolderMove.size(of: folder, excluding: keeping(for: folder))
    }

    /// Where building happens (S-002, S-003). Everything in it can be made again, so it lives in Caches, not
    /// with the profiles, and never in a path with a space (`BuildTools.root`). Test runs keep it beside their data.
    static var buildRoot: URL {
        if Store.isOverridden {
            return url.deletingLastPathComponent().appending(path: url.lastPathComponent + "-build", directoryHint: .isDirectory)
        }
        return BuildTools.root(caches: URL.cachesDirectory.appending(path: "MinishCapLauncherPlus", directoryHint: .isDirectory),
                               temporary: FileManager.default.temporaryDirectory.appending(path: "MinishCapLauncherPlus", directoryHint: .isDirectory))
    }

    /// The game's sources and build files, one folder per recipe (S-003).
    static var builds: URL { buildRoot.appending(path: "Builds", directoryHint: .isDirectory) }

    /// CMake, Ninja, and SDL2 and FreeType built from source (S-002), shared by every build.
    static var tools: URL { buildRoot.appending(path: "Tools", directoryHint: .isDirectory) }

    /// Builds and tools from before they moved to Caches (2026-12-02), removed at launch.
    static func removeOldBuildFolders() {
        for name in ["Builds", "Tools"] { try? FileManager.default.removeItem(at: url.appending(path: name, directoryHint: .isDirectory)) }
    }

    /// One folder per profile: `<id>/game/` and `<id>/profile.json`.
    static var profiles: URL { url.appending(path: "Profiles", directoryHint: .isDirectory) }
    static var upstreamCache: URL { url.appending(path: "Caches/upstream-update.json") }
    static var changelogCache: URL { url.appending(path: "Caches/changelog-cache.json") }

    /// Where a zipped ROM is unpacked for one run or build (S-005), private to this user (mode 700).
    /// In ~/Library/Caches, never next to the profiles or the player's ROM; emptied at launch.
    static var runROM: URL {
        let folder = Store.isOverridden
            ? url.appending(path: "RunROM", directoryHint: .isDirectory)
            : URL.cachesDirectory.appending(path: "MinishCapLauncherPlus/RunROM", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return folder
    }
}

/// Progress of building the game (S-002, S-003), then setting up a profile (S-004).
struct InstallState: Equatable {
    enum Step: Int, CaseIterable, Comparable {
        case tools, sources, generate, compile, check, setUp

        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }

        init(_ step: GameBuilder.Step) {
            switch step {
            case .sources: self = .sources
            case .generate: self = .generate
            case .compile: self = .compile
            case .check: self = .check
            }
        }
    }

    /// The game being built (S-042); its page shows the progress.
    var game: Game = .minishCap
    var step: Step = .tools
    /// The recipe being built, "2026.12.02".
    var version = BuildRecipe.minishCap.version
    /// Compiled files of total, while compiling.
    var compiled = 0
    var compileTotal = 0
    var failure: String?
    /// The tools the build needs that aren't on this Mac (S-002).
    var missingTools: [String] = []
    /// Set when the profile is ready; the page shows it for a moment, then Play.
    var finishedName: String?

    func title(of step: Step) -> String {
        switch step {
        case .tools: String(localized: "Checking the build tools")
        case .sources: String(localized: "Getting the sources")
        case .generate: String(localized: "Generating the game from your ROM")
        case .compile: String(localized: "Compiling (about a minute)")
        case .check: String(localized: "Checking the game")
        case .setUp: String(localized: "Setting up the game")
        }
    }

    var title: String {
        if let finishedName { return String(localized: "\(finishedName) Is Ready") }
        return String(localized: "Building \(game.name)")
    }
}

extension GameBuilder.Failure {
    /// What the build page says under the step that failed.
    var message: String {
        switch self {
        case .missingTools:
            String(localized: "Minish Cap Launcher Plus needs Apple's Command Line Tools to build the game.")
        case .timedOut:
            String(localized: "GitHub didn't answer. Check your connection. If a firewall such as LuLu or Little Snitch asks, allow Minish Cap Launcher Plus, then try again.")
        case .damagedTool(let name): String(localized: "The download of \(name) was damaged. Try again.")
        case .library(let name, _): String(localized: "Building \(name) failed. Show Log has the details.")
        case .linksOutside: String(localized: "The game was built against libraries from outside macOS. Show Log has the details.")
        case .pathWithSpace: String(localized: "The build folder's path has a space in it, which the build tools can't use.")
        case .fetch: String(localized: "Unable to get the sources from GitHub. Check your connection, then try again.")
        case .wrongCommit(let name): String(localized: "GitHub sent a different version of \(name) than expected. Try again later.")
        case .patch(let name): String(localized: "Minish Cap Launcher Plus couldn't apply its change “\(name)” to the sources.")
        case .command(let step, _):
            switch step {
            case .generate: String(localized: "Generating the game from your ROM failed. Show Log has the details.")
            default: String(localized: "Compiling the game failed. Show Log has the details.")
            }
        case .smokeTest: String(localized: "The game was built but didn't start. Show Log has the details.")
        }
    }
}

extension ProfileBuilder.Failure {
    /// Why setting up failed, after "Minish Cap Launcher Plus couldn't set up the game."
    var reason: String {
        switch self {
        case .missingExecutable: String(localized: "The build has no game in it.")
        case .copyFailed: String(localized: "The files couldn't be put in place. There may not be enough space on the disk.")
        }
    }
}

extension AppModel {
    /// Builds the game from the player's ROM (S-002, S-003), then sets it up as a new profile (S-004).
    /// `target`: rebuild that profile in place (S-031), keeping its saves and settings; nil makes a new profile.
    func startInstall(rebuilding target: Profile? = nil, upstreamCommit: String? = nil) {
        guard installTask == nil, !isPlaying, let source = target.map({ rom(for: $0.game) }) ?? rom else { return }
        let baseRecipe = source.game.recipe
        let recipe = upstreamCommit.map { baseRecipe.withTitleCommit($0) } ?? baseRecipe
        install = InstallState(game: recipe.game, version: recipe.version)
        log.post(.info, "Building \(recipe.executable), recipe \(recipe.version)", source: "Build")
        let cancel = Shell.CancelFlag()
        buildCancel = cancel
        installTask = Task {
            defer { installTask = nil; buildCancel = nil }
            var romFile: GameLaunch.ROMFile?
            defer { romFile?.discard() }
            do {
                let tools: GameBuilder.Toolchain
                let buildLog = self.log
                do {
                    tools = try await BuildTools.prepare(recipe: recipe, folder: DataFolder.tools, cancel: cancel, log: { line in
                        Task { @MainActor in buildLog.post(.debug, line, source: "Build") }
                    })
                } catch let failure as GameBuilder.Failure {
                    if case .missingTools(let names) = failure { install?.missingTools = names }
                    throw failure
                }
                if let target, ProfileFiles(.gba).hasSaves(game: target.gameFolder),
                   await backUpSaves(target, label: String(localized: "before rebuild")) == nil {
                    install?.failure = String(localized: "The saves couldn't be backed up, so nothing was rebuilt. \(backupError ?? "")")
                    return
                }
                log.post(.info, "Tools: CMake \(recipe.cmake.version), Ninja \(recipe.ninja.version), libraries in \(tools.prefix.path)", source: "Build")
                let prepared = try await GameLaunch.prepareROM(source.rom, root: DataFolder.runROM)
                romFile = prepared
                let work = DataFolder.builds.appending(path: recipe.folderName, directoryHint: .isDirectory)
                let builder = GameBuilder(recipe: recipe, work: work, tools: tools)
                let log = self.log
                let built = try await builder.build(rom: prepared.url, cancel: cancel, progress: GameBuilder.Progress(
                    step: { step in Task { @MainActor in self.install?.step = InstallState.Step(step) } },
                    compiled: { done, total in Task { @MainActor in self.install?.compiled = done; self.install?.compileTotal = total } },
                    line: { line in Task { @MainActor in log.post(.debug, line, source: "Build") } }))
                try Task.checkCancellation()
                install?.step = .setUp
                if let target {
                    let info = ProfileBuilder.Info(game: recipe.game, version: recipe.version, romSHA1: source.sha1)
                    let folder = target.folder
                    _ = try await Task.detached(priority: .userInitiated) {
                        try ProfileBuilder.update(build: built, executable: recipe.executable, profile: folder, info: info)
                    }.value
                    builder.cleanUp()
                    target.gameVersion = recipe.version
                    try? context.save()
                    self.log.post(.info, "Rebuilt \(target.name) with recipe \(recipe.version); saves and settings kept", source: "Build")
                    selection = target.uuid
                    forceWelcome = false
                    install?.finishedName = target.name
                    try? await Task.sleep(for: .seconds(1))
                    install = nil
                    sidebar = SidebarItem(recipe.game)
                    return
                }
                let uuid = UUID()
                let folder = DataFolder.profiles.appending(path: uuid.uuidString, directoryHint: .isDirectory)
                let info = ProfileBuilder.Info(game: recipe.game, version: recipe.version, romSHA1: source.sha1)
                let game = try await Task.detached(priority: .userInitiated) {
                    try ProfileBuilder.install(build: built, executable: recipe.executable, profile: folder, info: info)
                }.value
                builder.cleanUp()
                let profile = Profile(name: recipe.game.name, gameVersion: recipe.version, game: recipe.game)
                profile.uuid = uuid
                profile.installedAt = info.installedAt
                context.insert(profile)
                try? context.save()
                self.log.post(.info, "\(profile.name) \(recipe.version) is ready in \(game.path)", source: "Build")
                selection = uuid
                forceWelcome = false
                install?.finishedName = profile.name
                try? await Task.sleep(for: .seconds(1))
                install = nil
                sidebar = SidebarItem(recipe.game)
            } catch where error is CancellationError || Task.isCancelled {
                log.post(.info, "Build cancelled", source: "Build")
                install = nil
            } catch let failure as GameBuilder.Failure {
                log.post(.error, "\(failure.message) (\(failure))", source: "Build")
                install?.failure = failure.message
            } catch let problem as GameLaunch.ROMProblem {
                log.post(.error, "The ROM couldn't be prepared: \(problem)", source: "Build")
                install?.failure = GameRunner.StartError.rom(problem).message
            } catch let failure as ProfileBuilder.Failure {
                log.post(.error, "Setting up failed: \(failure)", source: "Build")
                install?.failure = String(localized: "Minish Cap Launcher Plus couldn't set up the game. \(failure.reason)")
            } catch {
                log.post(.error, "Build failed: \(error)", source: "Build")
                install?.failure = String(localized: "Unable to build the game: \(error.localizedDescription)")
            }
        }
    }

    /// S-002: macOS's own installer for Apple's Command Line Tools; Try Again checks once it's done.
    func installCommandLineTools() {
        log.post(.info, "Asking macOS to install the Command Line Tools", source: "Build")
        Task.detached { _ = try? await Shell.run("/usr/bin/xcode-select", ["--install"], options: Shell.Options(timeout: .seconds(30))) }
    }

    /// Stops the build and the tool it's running, or closes a failed one.
    func cancelInstall() {
        if let installTask {
            buildCancel?.cancel()
            installTask.cancel()
        } else {
            install = nil
        }
    }
}

extension Locale {
    /// The language the app's text is in, so numbers match the words around them.
    static var app: Locale { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en") }
}
