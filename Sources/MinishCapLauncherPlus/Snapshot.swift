import AppKit
import AppTestKit
import MinishCapLauncherPlusKit
import LauncherKit
import SwiftUI

/// Screenshot mode for agents.
///   APP_STORE=/tmp/test.store APP_SNAPSHOT=/tmp/shots ~/Applications/MinishCapLauncherPlus.app/Contents/MacOS/MinishCapLauncherPlus
/// writes <page>-light.png and <page>-dark.png for every sidebar page, and
/// settings-<tab>-light.png and settings-<tab>-dark.png for every Settings tab, then quits.
/// Each PNG gets a <page>-<mode>-layout.json with the grid probes (tools/check-layout.swift).
/// APP_SNAPSHOT_PAGES=play,log limits the pages. Add "settings" to include Settings, and
/// "build-progress", "build-tools", "build-failed", "build-ready" for the build page (S-002 to S-004),
/// "play-running", "play-rom-missing" for the Play page (S-005), "play-failed", "log-sheet" (S-007), "saves" (S-033),
/// and "welcome", "welcome-checking", "welcome-error" (yellow), "welcome-wrong" (red), "welcome-ready" (S-001).
/// Add APP_ACCENT=<id> to see the pages in another accent.
/// Add APP_SNAPSHOT_MIN=1 to shrink the main window to its smallest size first.
/// The capture, the light and dark looks, the refusal and the SNAPSHOT lines come from AppTestKit.
enum Snapshot {
    /// The sheet over the main window (the log, Saves).
    static func sheet() -> NSWindow? { NSApp.windows.first { $0.isSheet && $0.isVisible } }

    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        guard let run = SnapshotRun.requested(layoutData: { GridProbes.shared.layoutData(window: $0) }) else { return }
        Task {
            await run.start()
            await run.shootPages(SidebarItem.allCases.map(\.rawValue)) { model.sidebar = SidebarItem(rawValue: $0)! }
            // Welcome page states (S-001).
            let welcomeStates: [(String, WelcomeState)] = [
                ("welcome", .empty),
                ("welcome-checking", .checking("Legend of Zelda, The - The Minish Cap (USA).zip")),
                ("welcome-error", .failed(.patched(.minishCap), "Legend of Zelda, The - The Minish Cap (USA).gba")),
                ("welcome-wrong", .failed(.otherGame("METROID4USA"), "Metroid Fusion.gba")),
                ("welcome-ready", .ready),
            ]
            let savedWelcome = model.welcome
            for (name, state) in welcomeStates {
                await run.shoot(name, settle: .seconds(0.8)) {
                    model.sidebar = .minishCap
                    model.forceWelcome = true
                    model.welcome = state
                }
            }
            model.welcome = savedWelcome
            model.forceWelcome = false
            // Build states (S-002 to S-004).
            var compiling = InstallState()
            compiling.step = .compile
            compiling.compiled = 96
            compiling.compileTotal = 138
            var tools = InstallState()
            tools.missingTools = ["Command Line Tools", "CMake"]
            tools.failure = GameBuilder.Failure.missingTools(tools.missingTools).message
            var failed = InstallState()
            failed.step = .compile
            failed.failure = GameBuilder.Failure.command(.compile, "").message
            var ready = InstallState()
            ready.step = .setUp
            ready.finishedName = "The Minish Cap"
            for (name, state) in [("build-progress", compiling), ("build-tools", tools), ("build-failed", failed), ("build-ready", ready)] {
                await run.shoot(name, settle: .seconds(0.8)) {
                    model.sidebar = .minishCap
                    model.install = state
                }
            }
            model.install = nil
            // S-007: the failure banner, then the log sheet over it.
            if let profile = model.currentProfile, run.wantsAny(["play-failed", "log-sheet"]) {
                let log = SeedData.gameLog()
                model.sidebar = .minishCap
                model.lastGameFailure = GameFailure(profile: profile.uuid, log: log, status: 134, pid: 1, gameFolder: profile.gameFolder, newCrashFiles: [])
                await run.shoot("play-failed", settle: .seconds(0.8))
                if run.wants("log-sheet") {
                    model.showGameLog()
                    await run.forEachAppearance { look in
                        await run.pause(.seconds(1.2))
                        await run.capture("log-sheet", look, window: sheet())
                    }
                    model.logSheet = nil
                    await run.pause(.seconds(0.5))
                }
                model.lastGameFailure = nil
            }
            // S-033: the Saves sheet with two backups.
            if run.wants("saves"), let profile = model.currentProfile {
                let saves = SaveLayout.gba.saves(game: profile.gameFolder)
                try? FileManager.default.createDirectory(at: saves, withIntermediateDirectories: true)
                try? Data(repeating: 1, count: 32768).write(to: saves.appending(path: "metroid_fusion_usa.sav"))
                let folder = DataFolder.backups(for: profile.uuid)
                if SaveBackup(.gba).list(in: folder).isEmpty {
                    let date = Date.now.addingTimeInterval(-86400)
                    _ = try? await SaveBackup(.gba).backup(saves: saves, into: folder, profileName: profile.name, label: String(localized: "before restore"), date: date)
                    _ = try? await SaveBackup(.gba).backup(saves: saves, into: folder, profileName: profile.name)
                }
                model.sidebar = .minishCap
                model.backupsFor = profile
                model.backupMessage = String(localized: "Backed up as \(SaveBackup(.gba).list(in: folder).first?.name ?? "").")
                await run.forEachAppearance { look in
                    await run.pause(.seconds(1.2))
                    await run.capture("saves", look, window: sheet())
                }
                model.backupsFor = nil
                await run.pause(.seconds(0.5))
            }
            // S-032: the Profiles page after Delete, Keep Saves.
            await run.shoot("profiles-kept", settle: .seconds(0.8), show: {
                model.sidebar = .profiles
                model.profileMessage = .kept(name: "Practice", folder: DataFolder.keptSaves)
            }, hide: { model.profileMessage = nil })
            // Play states (S-005): the game isn't started, only what the page shows.
            // New upstream commits: the line that points to the setting, then the card with Update when test builds are on.
            let newCommits = BranchUpdateState(
                head: .init(sha: "0123456789abcdef", date: Date(timeIntervalSince1970: 1_797_000_000), message: "Sample"),
                changes: VersionChanges(tag: "0123456", notes: "- Sample change"))
            for (name, tests) in [("upstream-update", false), ("upstream-update-tests", true)] {
                await run.shoot(name, settle: .seconds(0.8), show: {
                    model.sidebar = .minishCap
                    model.offersTestBuilds = tests
                    model.upstreamStates[.minishCap] = newCommits
                }, hide: {
                    model.offersTestBuilds = false
                    model.upstreamStates[.minishCap] = nil
                })
            }

            await run.shoot("play-running", settle: .seconds(0.8), show: {
                model.sidebar = .minishCap
                model.playStartedAt = Date.now.addingTimeInterval(-754)
            }, hide: { model.playStartedAt = nil })
            await run.shoot("play-rom-missing", settle: .seconds(0.8), show: {
                model.sidebar = .minishCap
                model.playFailure = .rom(.missing)
            }, hide: { model.playFailure = nil })
            // S-048: signed in to RetroAchievements, with made-up achievements and placeholder badges.
            if run.wantsAny(["play-achievements", "achievements-sheet", "settings"]) {
                model.achievements.showSample(Achievements.sample)
                await run.shoot("play-achievements", settle: .seconds(0.8), show: { model.sidebar = .minishCap })
                if run.wants("achievements-sheet") {
                    model.sidebar = .minishCap
                    model.achievements.shown = .minishCap
                    await run.forEachAppearance { look in
                        await run.pause(.seconds(1.2))
                        await run.capture("achievements-sheet", look, window: sheet())
                    }
                    model.achievements.shown = nil
                    await run.pause(.seconds(0.5))
                }
            }
            // The app's own What's New.
            await run.shoot("app-whats-new", window: { WindowShot.mainWindow()?.attachedSheet },
                           show: { WhatsNewState.shared.shown = .sample }, hide: { WhatsNewState.shared.shown = nil })
            if run.wants("settings") {
                // Display shows an effect with its preview (S-047); the seed's game folders are in the test data.
                if let game = model.currentProfile?.gameFolder {
                    try? FileManager.default.createDirectory(at: game, withIntermediateDirectories: true)
                    try? EffectSettings(effectID: ProcessInfo.processInfo.environment["APP_SNAPSHOT_EFFECT"] ?? "crt-arcade").write(game: game)
                }
                await run.shootSettings(tabs: SettingsTab.allCases.map(\.rawValue), open: { openSettings() },
                                        select: { model.settingsTab = SettingsTab(rawValue: $0)! })
            }
            run.finish()
        }
    }
}
