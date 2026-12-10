import AchievementsKitUI
import FileKit
import MinishCapLauncherPlusKit
import SwiftUI

/// S-048: the RetroAchievements account and each game's achievements with the player's softcore unlocks,
/// through AchievementsKit (shared with Attic and the other launchers). Reading only: the games don't award
/// achievements yet.
enum Achievements {
    nonisolated static let storage = AchievementsAccountStore.Storage(keychainService: "com.mathieu.minishcaplauncherplus.retroachievements")

    /// Test runs keep the account in memory and never reach the real Keychain, the site or its badges.
    static func makeLibrary() -> AchievementsLibrary<Game> {
        let storage = Store.isOverridden
            ? AchievementsAccountStore.Storage(keychain: .inMemory(service: "MinishCapLauncherPlus.achievements.test"),
                                               defaultsSuite: "MinishCapLauncherPlus.achievements.test")
            : Self.storage
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        let agent = RetroAchievementsClient.userAgent(app: "MinishCapLauncherPlus", version: version)
        let store = AchievementsAccountStore(storage: storage, client: RetroAchievementsClient(userAgent: agent))
        // At launch: a token the site no longer accepts signs out, with the reason in Settings.
        if !Store.isOverridden { Task { await store.checkSignIn() } }
        return AchievementsLibrary(store: store, fetches: !Store.isOverridden) { $0.retroAchievementsHash }
    }

    /// Made-up achievements for snapshots and the self-test; no RetroAchievements text or badges.
    static var sample: [Game: AchievementProgress] {
        Dictionary(uniqueKeysWithValues: Game.allCases.map { game in
            (game, AchievementProgress.sample(title: game.name, achievements: [
                ("First Steps", "Leave the landing site", 5), ("Charged Up", "Find a beam upgrade", 10),
                ("Deep Dive", "Reach the lowest area", 10), ("Untouchable", "Beat a boss without taking damage", 25),
                ("Completionist", "Collect every item", 50),
            ], unlocked: [1, 2]))
        })
    }

    static func words(_ game: Game) -> AchievementsWords {
        AchievementsWords(gameName: game.name,
                          note: String(localized: "Unlocks in softcore, from any emulator. Earning them in this game comes in a later version."))
    }

    /// Our Space and Radius tokens; placeholder badges in test runs.
    static var appearance: AchievementsAppearance {
        var look = AchievementsAppearance()
        look.spacing.xs = Space.xs
        look.spacing.sm = Space.sm
        look.spacing.md = Space.md
        look.spacing.lg = Space.lg
        look.badgeCornerRadius = Radius.control
        look.loadsBadges = !Store.isOverridden
        return look
    }
}

/// Under Play: "2 of 5 achievements · 15 of 100 points", opening the list. Nothing while signed out.
struct AchievementsRow: View {
    @Environment(AppModel.self) private var model
    let game: Game

    var body: some View {
        AchievementsSummaryRow(library: model.achievements, key: game, words: Achievements.words(game),
                               appearance: Achievements.appearance)
    }
}

/// Settings › General: sign in once for every game's achievements.
struct AchievementsSettingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        AchievementsSignInSection(store: model.achievements.store) {
            Text("Shows each game's achievements and what you've unlocked on its page. Your password is only sent to retroachievements.org to sign in; the token it gives back is kept in the Keychain.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
