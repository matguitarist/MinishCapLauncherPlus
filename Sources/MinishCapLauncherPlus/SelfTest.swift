import AppKit
import AppTestKit
import ArchiveKit
import ControllerKit
import LogKit
import ProcessKit
import SwiftData
import MinishCapLauncherPlusKit

/// Self-test for agents: drives the app model on a /tmp store, prints PASS or
/// FAIL per check, and quits with exit code 0 or 1.
///   APP_STORE=/tmp/MinishCapLauncherPlus-self.store ~/Applications/MinishCapLauncherPlus.app/Contents/MacOS/MinishCapLauncherPlus --selftest
/// (tools/selftest.sh does this.) Add a check for every story with logic.
/// MINISH_CAP_ROM_PATH=<your .gba, .zip or .7z> checks the real ROM; with APP_SELFTEST_BUILD=1 as well, the
/// game is built from it (a minute or two, needs the internet the first time) and played headless.
/// The PASS, FAIL and SKIP lines, the summary, the refusal and the exit code come from AppTestKit.
extension SelfTest {
    static func runIfRequested(model: AppModel) {
        run {
            let before = (try? model.context.fetchCount(FetchDescriptor<Profile>())) ?? -1
            check("the database opens empty", before == 0, "\(before) profiles")
            model.context.insert(Profile(name: "Self-test", gameVersion: "2026.12.02"))
            try? model.context.save()
            check("a profile is saved and read back",
                  (try? model.context.fetch(FetchDescriptor<Profile>()))?.map(\.name) == ["Self-test"])
            check("the database file is in the test folder",
                  FileManager.default.fileExists(atPath: Store.url.path) && Store.url.path.hasPrefix("/tmp/"))
            try? model.context.delete(model: Profile.self)
            try? model.context.save()

            // S-001: choosing the ROM
            let folder = URL(fileURLWithPath: "/tmp/MinishCapLauncherPlus-self-roms", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let fake = folder.appending(path: "The Minish Cap.gba")
            try? Data(repeating: 0, count: Game.minishCap.size).write(to: fake)
            check("the welcome page starts empty", model.welcome == .empty, "\(model.welcome)")
            await model.choose(fake)
            check("a file that isn't a ROM is refused with its reason", model.welcome == .failed(.notROM, fake.lastPathComponent), "\(model.welcome)")
            check("a refused file isn't kept", model.rom == nil)
            try? await Task.sleep(for: .milliseconds(300))  // the log hands lines to the viewer in batches
            check("the refusal is in the log", model.log.entries.contains { $0.source == "ROM" && $0.level == .warning })
            try? FileManager.default.removeItem(at: folder)

            // S-002: the build tools.
            if GameBuilder.Toolchain.hasCommandLineTools() {
                check("the Command Line Tools are found", true)
            } else {
                skip("this Mac has no Command Line Tools")
            }
            for game in Game.allCases {
                check("\(game.name)'s recipe pins every source to a full commit",
                      game.recipe.sources.allSatisfy { $0.commit.count == 40 } && game.recipe.title.name == game.port && game.recipe.game == game)
            }

            // S-001, S-040, S-003, S-004 for each game whose ROM is given.
            for game in Game.allCases {
                await checkGame(game, model: model)
            }
            model.sidebar = .minishCap

            // S-008: About credits the game, the framework, and their licenses.
            let about = AboutCredits.make(versions: [.minishCap: "2026.12.02"])
            var links = Set<URL>()
            about.enumerateAttribute(.link, in: NSRange(location: 0, length: about.length)) { value, _, _ in
                if let url = value as? URL { links.insert(url) }
            }
            check("About shows each game's recipe or that it isn't built",
                  about.string.contains(String(localized: "\(Game.minishCap.port) built from recipe \("2026.12.02")")), about.string)
            check("About links to both games, gbarecomp, ShaderKit, the controller icons and their licenses",
                  links == Set(Game.allCases.flatMap { [Credits.project($0), Credits.license($0)] } + [Credits.framework, Credits.frameworkLicense, Credits.shaderKit, ControllerIcons.creditURL]), "\(links)")
            check("About lists every pinned source with its commit",
                  !BuildRecipe.allSources.isEmpty && BuildRecipe.allSources.allSatisfy { $0.commitURL.absoluteString.hasSuffix("/commit/" + $0.commit) && $0.commit.count == 40 },
                  "\(BuildRecipe.allSources.count) sources")
            let issue = RepositoryLinks(repository: "matguitarist/MinishCapLauncherPlus").newIssue(app: "Minish Cap Launcher Plus").absoluteString
            check("Help › Report a Problem opens a new GitHub issue with the version and macOS filled in",
                  issue.hasPrefix("https://github.com/matguitarist/MinishCapLauncherPlus/issues/new?body=") && issue.contains("macOS"), issue)

            await checkArtAndImport(model: model)
            await checkGameSettings(model: model)
            await checkManageProfiles(model: model)
            await checkSaveBackups(model: model)
            await checkDataFolderMove(model: model)
            await checkSidebar(model: model)
        }
    }

    /// The environment variable naming the owner's ROM of a game.
    static func romVariable(_ game: Game) -> String {
        "MINISH_CAP_ROM_PATH"
    }

    /// One game's real ROM (S-001, S-040) and, with APP_SELFTEST_BUILD=1, its build (S-003, S-004, S-041) and play.
    private static func checkGame(_ game: Game, model: AppModel) async {
        let variable = romVariable(game)
        guard let real = ProcessInfo.processInfo.environment[variable] else {
            skip("\(game.name)'s ROM: set \(variable) to check it")
            return
        }
        // Dropped on another page, the ROM opens its own game's page.
        model.sidebar = Game.allCases.first { $0 != game }.map(SidebarItem.init) ?? .profiles
        let before = Self.dataFiles()
        await model.choose(URL(fileURLWithPath: real))
        check("\(game.name)'s ROM is accepted and opens its page", model.activeGame == game && model.welcome == .ready, "\(model.activeGame) \(model.welcome)")
        let kept = model.rom(for: game)
        check("\(game.name)'s ROM is kept with its bookmark",
              kept?.bookmark != nil && kept?.url.resolvingSymlinksInPath().path == URL(fileURLWithPath: real).resolvingSymlinksInPath().path,
              "\(kept?.bookmark == nil ? "no bookmark" : "bookmark") \(kept?.url.path ?? "none") vs \(real)")
        let again = AppModel(container: model.container)
        check("\(game.name)'s ROM is still chosen after a restart", again.welcomeStates[game] == .ready && again.rom(for: game)?.path == real)
        check("\(game.name)'s ROM is never copied", Self.dataFiles() == before)

        guard ProcessInfo.processInfo.environment["APP_SELFTEST_BUILD"] == "1" else {
            skip("building \(game.name): set \(variable) and APP_SELFTEST_BUILD=1")
            return
        }
        let recipe = game.recipe
        model.startInstall()
        await Self.waitForInstall(model)
        let profiles = ((try? model.context.fetch(FetchDescriptor<Profile>())) ?? []).filter { $0.game == game }
        check("the build adds one \(game.name) profile", profiles.count == 1 && profiles.first?.name == game.name,
              model.install?.failure ?? "\(profiles.map(\.name))")
        if let profile = profiles.first {
            let info = ProfileBuilder.Info.read(from: profile.folder)
            check("profile.json records the game, the recipe and the ROM",
                  info?.game == game.rawValue && info?.version == recipe.version && info?.romSHA1 == game.sha1)
            check("the game is in the profile, with no quarantine flag",
                  FileManager.default.isExecutableFile(atPath: profile.executable.path) && !ProfileBuilder.isQuarantined(profile.executable))
            let links = (try? Shell.runSync("/usr/bin/otool", ["-L", profile.executable.path]).text) ?? ""
            check("the game loads only macOS's libraries and its own SDL2, never Homebrew's",
                  GameBuilder.outsideLibraries(otool: links).isEmpty && links.contains("@rpath/\(GameBuilder.sdl2Runtime)")
                  && FileManager.default.fileExists(atPath: profile.gameFolder.appending(path: GameBuilder.sdl2Runtime).path), links)
            check("CMake, Ninja and the libraries are kept in Tools for the next build",
                  BuildTools.toolState(BuildRecipe.cmake, in: DataFolder.tools) == .ready && BuildTools.toolState(BuildRecipe.ninja, in: DataFolder.tools) == .ready
                  && FileManager.default.fileExists(atPath: DataFolder.tools.appending(path: "libs-\(recipe.librariesKey)/.complete").path))
            let work = DataFolder.builds.appending(path: recipe.folderName, directoryHint: .isDirectory)
            check("the code generated from the ROM is removed after the build",
                  !FileManager.default.fileExists(atPath: work.appending(path: "source/generated").path)
                  && !FileManager.default.fileExists(atPath: work.appending(path: "game").path))
            check("the ROM's temporary copy and link are gone", Self.files(in: DataFolder.runROM).isEmpty
                  && !FileManager.default.fileExists(atPath: work.appending(path: "source/\(game.fileName)").path), "\(Self.files(in: DataFolder.runROM))")
            await checkPlay(model)
            await checkEffect(model)
            await checkRebuild(profile, model: model)
        }
        model.cancelInstall()  // a failed build keeps its page open until Cancel
        check("closing the build page clears it", model.install == nil)
    }

    /// S-031: a profile from an older recipe is rebuilt in place, keeping its saves and settings,
    /// with a backup of the saves first.
    private static func checkRebuild(_ profile: Profile, model: AppModel) async {
        profile.gameVersion = "2026.12.02"
        try? model.context.save()
        let save = (try? Data(contentsOf: profile.saveFile)) ?? Data()
        var display = DisplaySettings.read(game: profile.gameFolder)
        display.scale = 2
        try? display.write(game: profile.gameFolder)
        let count = ((try? model.context.fetch(FetchDescriptor<Profile>())) ?? []).count
        model.startInstall(rebuilding: profile)
        await Self.waitForInstall(model)
        check("Rebuild updates the profile to the current recipe", profile.gameVersion == profile.game.recipe.version
              && ProfileBuilder.Info.read(from: profile.folder)?.version == profile.game.recipe.version, model.install?.failure ?? profile.gameVersion)
        check("Rebuild keeps the profile's saves and settings, and adds no profile",
              (try? Data(contentsOf: profile.saveFile)) == save && DisplaySettings.read(game: profile.gameFolder).scale == 2
              && ((try? model.context.fetch(FetchDescriptor<Profile>())) ?? []).count == count)
        check("Rebuild backs up the saves first",
              SaveBackup(.gba).list(in: DataFolder.backups(for: profile.uuid)).contains { $0.name.contains(String(localized: "before rebuild")) })
    }

    /// S-005 and S-007: Play runs the built game headless, Stop records the time; a failing run shows the banner and a report.
    private static func checkPlay(_ model: AppModel) async {
        guard let profile = model.currentProfile else { check("Play has a profile", false, ""); return }
        let before = profile.playTime
        await model.play(extraArguments: ["--no-window", "--frames", "300"])
        check("Play starts the game", model.isPlaying, model.playFailure?.message ?? "")
        guard let game = model.game else { return }
        let copies = Self.files(in: DataFolder.runROM).filter { $0.hasSuffix(".gba") }
        let zipped = model.rom.map { $0.kindRaw != ROMCheck.Kind.file.rawValue } ?? false
        check("a zipped ROM is unpacked privately for the run, a plain one is passed in place",
              zipped ? copies.count == 1 : copies.isEmpty, "\(copies)")
        let deadline = Date.now.addingTimeInterval(60)
        while model.isPlaying, Date.now < deadline { try? await Task.sleep(for: .milliseconds(100)) }
        let output = (try? String(contentsOf: game.log, encoding: .utf8)) ?? ""
        // The Minish Cap runs all native (docs/research/minish-cap.md).
        let native = output.contains("FULLY_STATIC")
        check("\(profile.game.name) runs 300 frames and quits on its own",
              !model.isPlaying && model.lastGameFailure == nil && native,
              output.components(separatedBy: "\n").first { $0.contains("coverage") } ?? String(output.suffix(300)))
        check("it runs without a BIOS", output.contains("bios=HLE (no firmware image)"))
        check("play time and last played are saved", profile.playTime > before && profile.lastPlayedAt != nil, "\(profile.playTime)")
        check("the temporary ROM copy is deleted when the game quits",
              Self.files(in: DataFolder.runROM).isEmpty, "\(Self.files(in: DataFolder.runROM))")
        check("the game writes its save in the profile", FileManager.default.fileExists(atPath: profile.saveFile.path))

        await model.play(extraArguments: ["--no-such-option"])
        let failDeadline = Date.now.addingTimeInterval(15)
        while model.isPlaying, Date.now < failDeadline { try? await Task.sleep(for: .milliseconds(100)) }
        check("a game that quits with an error shows the banner", model.lastGameFailure != nil && model.lastGameFailure?.status != 0,
              "\(String(describing: model.lastGameFailure))")
        model.showGameLog()
        check("Show Log opens the run's log", model.logSheet?.log == model.lastGameFailure?.log && model.logSheet != nil)
        model.logSheet = nil
        if let zip = await model.reportProblem(reveal: false) {
            let names = Self.zipNames(zip)
            check("Report a Problem saves a zip with the log and about.txt, never the ROM",
                  names.contains("about.txt") && names.contains { $0.hasSuffix(".log") }
                    && !names.contains { ["gba", "zip", "7z", "cpp"].contains(($0 as NSString).pathExtension.lowercased()) }, "\(names)")
        } else {
            check("Report a Problem saves a zip", false, model.reportError ?? "")
        }
    }


    /// S-047: the game compiles a ShaderKit effect and draws through it. Two captured frames of the
    /// same moment, without and with the effect, must differ.
    private static func checkEffect(_ model: AppModel) async {
        guard let profile = model.currentProfile else { return }
        let fm = FileManager.default
        func capture(_ name: String) async -> (log: String, frame: Data?) {
            let folder = fm.temporaryDirectory.appending(path: "effect-\(name)-\(UUID().uuidString)")
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: folder) }
            await model.play(extraArguments: ["--capture-out", folder.path, "--capture-size", "960x640",
                                              "--capture-from", "600", "--capture-to", "600", "--exit-at-frame", "601"])
            let deadline = Date.now.addingTimeInterval(90)
            while model.isPlaying, Date.now < deadline { try? await Task.sleep(for: .milliseconds(100)) }
            let logs = (try? fm.contentsOfDirectory(at: GameRunner.logFolder(for: profile), includingPropertiesForKeys: nil)) ?? []
            let newest = logs.filter { $0.pathExtension == "log" }.max { $0.lastPathComponent < $1.lastPathComponent }
            let log = newest.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            let frame = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?.first.flatMap { try? Data(contentsOf: $0) }
            return (log, frame)
        }
        try? EffectSettings().write(game: profile.gameFolder)
        let plain = await capture("none")
        try? EffectSettings(effectID: "crt-arcade").write(game: profile.gameFolder)
        let effect = await capture("crt")
        try? EffectSettings().write(game: profile.gameFolder)
        let line = effect.log.components(separatedBy: "\n").first { $0.contains("metal_effect") } ?? String(effect.log.suffix(300))
        check("\(profile.game.name) compiles the effect and draws through it",
              effect.log.contains("metal_effect: on") && !plain.log.contains("metal_effect"), line)
        check("the captured picture changes with the effect",
              plain.frame != nil && effect.frame != nil && plain.frame != effect.frame,
              "\(plain.frame?.count ?? 0) and \(effect.frame?.count ?? 0) bytes")
    }

    private static func zipNames(_ zip: URL) -> [String] {
        (try? Zip.names(zip)) ?? []
    }


    private static func waitForInstall(_ model: AppModel) async {
        for _ in 0..<6000 where model.installTask != nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }


    /// S-013: profiles follow the data folder to another place and back; a refused move changes nothing.
    private static func checkDataFolderMove(model: AppModel) async {
        let fm = FileManager.default
        let profile = Profile(name: "Moving", gameVersion: "0.4.6")
        model.context.insert(profile)
        try? model.context.save()
        try? fm.createDirectory(at: profile.gameFolder, withIntermediateDirectories: true)
        try? Data("save".utf8).write(to: profile.gameFolder.appending(path: "saves.srm"))
        let original = DataFolder.url
        let before = files(in: original)

        await model.moveDataFolder(into: original.appending(path: "Profiles"))
        check("a move into the data folder itself is refused, nothing changes",
              model.dataMoveError != nil && DataFolder.url == original && files(in: original) == before, model.dataMoveError ?? "no error")

        let target = URL(fileURLWithPath: "/tmp/MinishCapLauncherPlus-self-move-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: target, withIntermediateDirectories: true)
        await model.moveDataFolder(into: target)
        check("the data folder moves", model.dataMoveError == nil
              && DataFolder.url.deletingLastPathComponent().path == target.resolvingSymlinksInPath().path, model.dataMoveError ?? DataFolder.url.path)
        check("profiles follow the data folder", files(in: DataFolder.url) == before
              && fm.fileExists(atPath: profile.gameFolder.appending(path: "saves.srm").path), "\(files(in: DataFolder.url))")
        check("the old data folder is gone", !fm.fileExists(atPath: original.path))
        check("the database stays where it was", fm.fileExists(atPath: Store.url.path)
              && (try? model.context.fetchCount(FetchDescriptor<Profile>())) ?? 0 > 0)
        check("pages are rebuilt after a move", model.dataFolderMoves == 1)

        await model.moveDataFolder(into: original.deletingLastPathComponent())
        check("the data folder moves back", DataFolder.testLocation == nil && files(in: original) == before, DataFolder.url.path)
        try? fm.removeItem(at: target)
        try? fm.removeItem(at: profile.folder)
        model.context.delete(profile)
        try? model.context.save()
        model.dataMoveError = nil
    }


    /// S-010 to S-012: what the Settings tabs save reaches the game's command line and files.
    private static func checkGameSettings(model: AppModel) async {
        let profile = Profile(name: "Settings", gameVersion: "2026.12.02", game: .minishCap)
        model.context.insert(profile)
        try? model.context.save()
        defer {
            try? FileManager.default.removeItem(at: profile.folder)
            model.context.delete(profile)
            try? model.context.save()
        }
        // Every controller button the settings offer has its name and look on each kind of controller.
        let unknown = PadMapping.choices.filter { source in
            source != "none" && !ControllerFamily.allCases.allSatisfy { ControllerButton(sdlSource: source, on: $0) != nil }
        }
        check("every controller button offered is one ControllerKit knows", unknown.isEmpty, "\(unknown)")
        try? FileManager.default.createDirectory(at: profile.gameFolder, withIntermediateDirectories: true)
        var display = DisplaySettings()
        display.scale = 2
        display.screen = .frontlit
        display.window = .fullscreen
        var sound = SoundSettings()
        sound.volume = 40
        var controls = ControlSettings()
        controls.keys[.a] = "Space"
        controls.hotkeys[.turbo] = "Ctrl+T"
        do {
            try display.write(game: profile.gameFolder)
            try sound.write(game: profile.gameFolder)
            try controls.write(game: profile.gameFolder)
        } catch {
            check("the settings are saved in the profile", false, error.localizedDescription)
            return
        }
        let arguments = GameLaunch.settingsArguments(game: profile.gameFolder)
        check("display and sound settings reach the game's command line",
              arguments.contains("--fullscreen=1") && arguments.contains("frontlit") && arguments.contains("40")
              && arguments[arguments.firstIndex(of: "--scale")! + 1] == "2", arguments.joined(separator: " "))
        let keybinds = (try? String(contentsOf: GameSettingsFiles.keybinds(game: profile.gameFolder), encoding: .utf8)) ?? ""
        check("keys and shortcuts are written where the game reads them",
              keybinds.contains("a      = Space") && ControlSettings.read(game: profile.gameFolder) == controls, keybinds)
        // Each controller keeps its own buttons, and the game gets those of the one in use.
        let stadia = ConnectedController(name: "Stadia Controller"), pro = ConnectedController(name: "Pro Controller")
        var mappings = PadMappings.read(game: profile.gameFolder)
        mappings[stadia].sources.trade("b", to: .a, unassigned: "none")
        do {
            try mappings.write(game: profile.gameFolder, controller: stadia)
            let swapped = PadMapping.read(game: profile.gameFolder).sources
            check("swapping A and B on one controller reaches the game", swapped[.a] == "b" && swapped[.b] == "a", "\(swapped)")
            try PadMappings.prepareLaunch(game: profile.gameFolder, controller: pro)
            check("another controller starts with its own buttons", PadMapping.read(game: profile.gameFolder) == PadMapping())
        } catch {
            check("each controller's buttons are saved", false, error.localizedDescription)
        }
    }

    /// S-043: art is found in the media folder and read in place; S-044: an emulator save is offered and imported.
    private static func checkArtAndImport(model: AppModel) async {
        let fm = FileManager.default
        SeedData.addPlaceholderArt()
        let before = Self.dataFiles()
        model.gameArt = [:]
        model.refreshArt()
        for _ in 0..<50 where model.gameArt.count < Game.allCases.count { try? await Task.sleep(for: .milliseconds(100)) }
        check("each game's backdrop, logo and box art are found", Game.allCases.allSatisfy { game in
            let art = model.gameArt[game]
            return art?.backdrop != nil && art?.logo != nil && art?.box != nil
        }, "\(model.gameArt)")
        check("the art is read where it is, nothing is copied", Self.dataFiles() == before)
        model.showsArt = false
        check("Show my game art off hides it", model.gameArt.isEmpty)
        model.showsArt = true

        // S-048: signed out by default; a test run never reaches retroachievements.org.
        let achievements = model.achievements
        check("RetroAchievements starts signed out, with no achievements shown",
              achievements.store.account == nil && achievements.progress.isEmpty)
        await achievements.refresh(.minishCap, force: true)
        check("signed out, nothing is asked of retroachievements.org", achievements.progress.isEmpty && achievements.failure.isEmpty)
        achievements.showSample(Achievements.sample)
        check("signed in, each game shows its achievements", achievements.store.username == "Player"
              && Game.allCases.allSatisfy { achievements.progress[$0]?.unlockedCount == 2 })
        achievements.reset()
        check("Sign Out forgets the account and the achievements", achievements.store.account == nil && achievements.progress.isEmpty)

        let profile = Profile(name: "Imported", gameVersion: "2026.12.02", game: .minishCap)
        model.context.insert(profile)
        try? model.context.save()
        try? fm.createDirectory(at: profile.saveFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(repeating: 9, count: Game.minishCap.saveSize).write(to: profile.saveFile)
        let found = model.emulatorSaves(for: profile)
        check("the emulator save is offered by its release name", found.map(\.lastPathComponent) == ["Legend of Zelda, The - The Minish Cap (USA).srm"], "\(found)")
        if let save = found.first {
            let ok = await model.importSave(profile, from: save)
            check("importing backs up the old save, then replaces it", ok
                  && (try? Data(contentsOf: profile.saveFile)) == Data(repeating: 3, count: Game.minishCap.saveSize)
                  && SaveBackup(.gba).list(in: DataFolder.backups(for: profile.uuid)).contains { $0.name.contains(String(localized: "before import")) },
                  model.backupError ?? "")
        }
        let zmCopy = await model.duplicate(profile)
        check("a duplicated profile keeps its game", zmCopy?.game == .minishCap, "\(zmCopy?.game.rawValue ?? "none")")
        if let zmCopy {
            try? fm.removeItem(at: zmCopy.folder)
            model.context.delete(zmCopy)
            try? model.context.save()
        }
        let wrong = DataFolder.url.appending(path: "wrong.srm")
        try? Data(repeating: 1, count: 1000).write(to: wrong)
        check("a save of the wrong size is refused with its reason", await !model.importSave(profile, from: wrong) && model.backupError != nil)
        try? fm.removeItem(at: wrong)
        try? fm.removeItem(at: profile.folder)
        try? fm.removeItem(at: DataFolder.backups(for: profile.uuid))
        model.context.delete(profile)
        try? model.context.save()
        model.backupError = nil
        model.backupMessage = nil
    }

    /// S-032: rename, duplicate, and delete with or without the saves.
    private static func checkManageProfiles(model: AppModel) async {
        let fm = FileManager.default
        let original = Profile(name: "Managed", gameVersion: "0.4.11")
        model.context.insert(original)
        try? model.context.save()
        for path in ["saves/save.srm", "config.ini", Game.minishCap.port] {
            let file = original.gameFolder.appending(path: path)
            try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(path.utf8).write(to: file)
        }
        model.rename(original, to: "  My   Run ")
        check("Rename cleans the name", original.name == "My Run")
        model.rename(original, to: "   ")
        check("an empty name becomes the game's name", original.name == Game.minishCap.name, original.name)
        model.rename(original, to: "My Run")
        let copy = await model.duplicate(original)
        check("Duplicate adds a copy and puts it on the Play page", copy?.name == "My Run \(String(localized: "Copy"))"
              && model.currentProfile?.uuid == copy?.uuid, copy?.name ?? "none")
        if let copy {
            check("the copy has the game, saves and settings", fm.fileExists(atPath: copy.gameFolder.appending(path: "saves/save.srm").path)
                  && fm.fileExists(atPath: copy.gameFolder.appending(path: "config.ini").path) && copy.gameVersion == original.gameVersion)
            model.deleteTarget = copy
            check("Delete asks first", fm.fileExists(atPath: copy.folder.path) && model.profiles.contains { $0.uuid == copy.uuid })
            model.deleteTarget = nil
            let folder = copy.folder
            model.delete(copy, keepSaves: false)
            check("Delete without the saves removes the profile and its files",
                  !fm.fileExists(atPath: folder.path) && !model.profiles.contains { $0.name == "My Run \(String(localized: "Copy"))" })
            check("the Play page goes back to another profile", model.currentProfile != nil)
        }
        let folder = original.folder, id = original.uuid
        // Saves kept earlier the same minute under the same name must survive (LauncherKit 0.4).
        let earlier = DataFolder.keptSaves.appending(path: ProfileName.dated(original.name, date: .now), directoryHint: .isDirectory)
        try? fm.createDirectory(at: earlier, withIntermediateDirectories: true)
        try? Data("earlier".utf8).write(to: earlier.appending(path: "earlier.txt"))
        model.delete(original, keepSaves: true)
        var keptFolder: URL?
        if case .kept(_, let folder) = model.profileMessage { keptFolder = folder }
        check("Keep Saves leaves saves kept earlier under the same name alone",
              fm.fileExists(atPath: earlier.appending(path: "earlier.txt").path) && keptFolder != nil && keptFolder != earlier, keptFolder?.path ?? "none")
        try? fm.removeItem(at: earlier)
        check("Delete, Keep Saves moves the saves and settings to Kept Saves",
              keptFolder.map { fm.fileExists(atPath: $0.appending(path: "saves/save.srm").path) && fm.fileExists(atPath: $0.appending(path: "config.ini").path) } == true
              && keptFolder?.deletingLastPathComponent().lastPathComponent == "Kept Saves", keptFolder?.path ?? "none")
        check("the deleted profile and its files are gone", !fm.fileExists(atPath: folder.path) && !model.profiles.contains { $0.uuid == id })
        if let keptFolder { try? fm.removeItem(at: keptFolder) }
        model.profileMessage = nil
    }


    /// S-033: Back Up Saves, then Restore, which backs up the current saves first.
    private static func checkSaveBackups(model: AppModel) async {
        let fm = FileManager.default
        let profile = Profile(name: "Backed", gameVersion: "0.4.11")
        model.context.insert(profile)
        try? model.context.save()
        let saves = SaveLayout.gba.saves(game: profile.gameFolder)
        try? fm.createDirectory(at: saves, withIntermediateDirectories: true)
        let backups = DataFolder.backups(for: profile.uuid)
        let none = await model.backUpSaves(profile)
        check("a profile with no saves says so", none == nil && model.backupError == SaveBackup.Failure.noSaves.message, model.backupError ?? "")
        try? Data("samus".utf8).write(to: saves.appending(path: "save.srm"))
        let zip = await model.backUpSaves(profile)
        check("Back Up Saves zips the saves into Backups/<id>/", zip.map { fm.fileExists(atPath: $0.path) && $0.deletingLastPathComponent() == backups } == true,
              model.backupError ?? "")
        try? Data("samus later".utf8).write(to: saves.appending(path: "save.srm"))
        if let zip { await model.restoreSaves(profile, from: zip) }
        check("Restore puts the backup back", (try? String(contentsOf: saves.appending(path: "save.srm"), encoding: .utf8)) == "samus",
              model.backupError ?? "")
        check("Restore backs up the saves it replaces", SaveBackup(.gba).list(in: backups).count == 2
              && SaveBackup(.gba).list(in: backups).contains { $0.name.hasSuffix("(\(String(localized: "before restore")))") })
        model.delete(profile, keepSaves: false)
        check("deleting a profile deletes its backups", !fm.fileExists(atPath: backups.path))
        model.backupMessage = nil
        model.backupError = nil
    }


    /// Every file under a folder, as paths relative to it.
    private static func files(in folder: URL) -> [String] {
        (FileManager.default.subpaths(atPath: folder.path) ?? []).filter { !$0.hasSuffix("/") }.sorted()
    }

    /// Every file next to the test database, to show the ROM wasn't copied there.
    private static func dataFiles() -> [String] {
        let folder = Store.url.deletingLastPathComponent()
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix("MinishCapLauncherPlus") && !$0.hasSuffix(".log") && !$0.hasPrefix("MinishCapLauncherPlus-shots") }.sorted()
    }
}
