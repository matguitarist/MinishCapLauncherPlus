import DownloadKit
import Foundation
import LauncherKit
import LauncherKitUI
import MinishCapLauncherPlusKit
import SwiftUI

extension AppModel {
    static let offersTestBuildsKey = "offersTestBuilds"

    func checkForUpstreamUpdate(force: Bool = false) async {
        guard !Store.isOverridden, !checkingUpstream else { return }
        let game = activeGame
        guard force || UpdateSchedule.isDue(lastCheck: upstreamStates[game]?.checkedAt) else { return }
        checkingUpstream = true
        defer { checkingUpstream = false }
        upstreamCheckError = nil
        do {
            var cache = UpdateSchedule.readCache([String: [ChangeEntry]].self, from: DataFolder.changelogCache) ?? [:]
            if let repo = game.recipe.upstream {
                let result = try await BranchUpdateCheck.fetch(repo: repo, pinnedCommit: game.recipe.pinnedCommit, cache: &cache)
                upstreamStates[game] = result
                try? UpdateSchedule.writeCache(upstreamStates, to: DataFolder.upstreamCache)
                try? UpdateSchedule.writeCache(cache, to: DataFolder.changelogCache)
                log.post(.info, "Latest \(game.recipe.title.name) commit: \(result.head.shortSHA)", source: "Updates")
            }
        } catch {
            let message = (error as? DownloadError)?.localizedDescription ?? error.localizedDescription
            upstreamCheckError = message
            log.post(.warning, "Couldn't check \(game.recipe.title.name) for updates: \(message)", source: "Updates")
        }
    }

    func hasUpstreamUpdate(for profile: Profile) -> Bool {
        upstreamStates[profile.game]?.hasUpdate(for: profile.gameVersion, pinnedCommit: profile.game.recipe.pinnedCommit) ?? false
    }
}

/// Upstream commits newer than the tested recipe, on the Play page: Update when test builds are on, What's New otherwise.
struct UpstreamUpdateView: View {
    @Environment(AppModel.self) private var model
    let profile: Profile
    let upstream: BranchUpdateState

    var body: some View {
        BranchUpdateBanner(
            engine: profile.game.recipe.title.name,
            state: upstream,
            installedVersion: profile.gameVersion,
            offersTestBuilds: model.offersTestBuilds,
            repo: profile.game.recipe.upstream,
            disabledReason: disabledReason,
            accent: Palette.accent,
            accentText: Palette.accentText,
            onAccent: Palette.onAccent
        ) {
            model.startInstall(rebuilding: profile, upstreamCommit: upstream.head.sha)
        }
    }

    private var disabledReason: String? {
        if model.rom(for: profile.game) == nil { return String(localized: "Choose the ROM first") }
        if model.isPlaying { return String(localized: "Quit the game to update") }
        return model.install == nil ? nil : String(localized: "Wait for the build to finish")
    }
}
