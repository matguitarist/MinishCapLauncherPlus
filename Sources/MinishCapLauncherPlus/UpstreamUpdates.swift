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
            if let result = try await UpstreamCheck.fetch(for: game.recipe, cache: &cache) {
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

/// Shows upstream `MinishCapRecomp` updates on the Play page:
/// - With test builds enabled: full `UpdateCard` with changelog and Update button.
/// - With test builds off (default safe mode): compact notice with What's New sheet.
struct UpstreamUpdateView: View {
    @Environment(AppModel.self) private var model
    let profile: Profile
    let upstream: UpstreamCheckState

    var body: some View {
        @Bindable var model = model
        let versions = upstream.changes.map { [$0] } ?? []
        let repo = profile.game.recipe.upstream
        if model.offersTestBuilds {
            UpdateCard(
                tag: upstream.head.shortSHA,
                published: upstream.head.date,
                isTest: true,
                versions: versions,
                repo: repo,
                buttonTitle: String(localized: "Update"),
                buttonDisabled: model.rom(for: profile.game) == nil || model.isPlaying || model.install != nil,
                buttonHelp: model.rom(for: profile.game) == nil
                    ? String(localized: "Choose the ROM first")
                    : String(localized: "Build the latest upstream commit into this profile. Your saves and settings stay."),
                accent: Palette.accent,
                accentText: Palette.accentText,
                onAccent: Palette.onAccent
            ) {
                model.startInstall(rebuilding: profile, upstreamCommit: upstream.head.sha)
            }
            .frame(maxWidth: 560)
        } else {
            HStack(spacing: Space.md) {
                Image(systemName: "sparkles")
                    .font(.title2)
                    .foregroundStyle(Palette.accentText)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Upstream commits available (\(upstream.head.shortSHA))")
                        .font(.headline)
                    Text("Enable test builds in Settings › Updates to try the latest upstream commit.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Space.lg)
                Button("What's New") { model.showUpstreamChanges = true }
            }
            .padding(Space.lg)
            .frame(maxWidth: 560)
            .cardBackground(Radius.banner)
            .sheet(isPresented: $model.showUpstreamChanges) {
                WhatsNewSheet(
                    title: String(localized: "What's New in \(profile.game.recipe.title.name)"),
                    installedVersion: profile.gameVersion,
                    versions: versions,
                    repo: repo,
                    accentText: Palette.accentText
                )
            }
        }
    }
}
