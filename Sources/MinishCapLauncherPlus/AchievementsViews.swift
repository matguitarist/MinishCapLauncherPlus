import AchievementsKitUI
import FileKit
import MinishCapLauncherPlusKit
import SwiftUI

/// S-048: the RetroAchievements account (through AchievementsKit, shared with Attic) and each game's
/// achievements with the player's softcore unlocks. Reading only: the games don't award achievements yet.
@Observable
final class AchievementsModel {
    private(set) var store: AchievementsAccountStore
    private(set) var progress: [Game: AchievementProgress] = [:]
    private(set) var loading: Set<Game> = []
    private(set) var failure: [Game: AchievementsError] = [:]
    /// The game whose list is open.
    var shown: Game?
    private var loadedAt: [Game: Date] = [:]

    init() {
        store = Self.makeStore(storage: Store.isOverridden ? Self.testStorage() : Self.storage)
    }

    nonisolated static let storage = AchievementsAccountStore.Storage(keychainService: "com.mathieu.minishcaplauncherplus.retroachievements")

    /// Test runs keep the account in memory and never reach the real Keychain or the site.
    private static func testStorage() -> AchievementsAccountStore.Storage {
        AchievementsAccountStore.Storage(keychain: .inMemory(service: "MinishCapLauncherPlus.achievements.test"),
                                         defaultsSuite: "MinishCapLauncherPlus.achievements.test")
    }

    private static func makeStore(storage: AchievementsAccountStore.Storage) -> AchievementsAccountStore {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        let agent = RetroAchievementsClient.userAgent(app: "MinishCapLauncherPlus", version: version)
        return AchievementsAccountStore(storage: storage, client: RetroAchievementsClient(userAgent: agent))
    }

    /// Reads the game's achievements and unlocks, at most every ten minutes unless `force`.
    func refresh(_ game: Game, force: Bool = false) async {
        guard let account = store.account else {
            progress[game] = nil
            failure[game] = nil
            return
        }
        guard !Store.isOverridden, !loading.contains(game) else { return }
        if !force, progress[game] != nil, let at = loadedAt[game], Date.now.timeIntervalSince(at) < 600 { return }
        loading.insert(game)
        defer { loading.remove(game) }
        do {
            progress[game] = try await store.client.progress(hash: game.retroAchievementsHash, account: account)
            loadedAt[game] = .now
            failure[game] = nil
        } catch let error as AchievementsError {
            failure[game] = error
        } catch {
            failure[game] = .unreadable
        }
    }

    /// Snapshots: signed in, with a made-up set for each game.
    func showSample() {
        let storage = Self.testStorage()
        try? storage.keychain.set("sample-token", for: "Player")
        UserDefaults(suiteName: storage.defaultsSuite ?? "")?.set("Player", forKey: storage.usernameKey)
        store = Self.makeStore(storage: storage)
        for game in Game.allCases { progress[game] = SeedAchievements.progress(for: game) }
    }

    /// The self-test and snapshots: signed out again, nothing kept.
    func forgetSample() {
        store.signOut()
        progress = [:]
        failure = [:]
        shown = nil
    }
}

/// Made-up achievements for snapshots; no RetroAchievements text or badges.
enum SeedAchievements {
    static func progress(for game: Game) -> AchievementProgress {
        let titles = [("First Steps", "Leave the landing site", 5), ("Charged Up", "Find a beam upgrade", 10),
                      ("Deep Dive", "Reach the lowest area", 10), ("Untouchable", "Beat a boss without taking damage", 25),
                      ("Completionist", "Collect every item", 50)]
        let achievements = titles.enumerated().map { index, item in
            Achievement(id: index + 1, title: item.0, description: item.1, points: item.2, badgeName: "00000")
        }
        return AchievementProgress(game: AchievementSet(gameID: 0, title: game.name, iconURL: nil, achievements: achievements),
                                   unlocked: [1, 2])
    }
}

/// Under Play: "2 of 5 achievements · 15 of 100 points", opening the list. Nothing while signed out.
struct AchievementsRow: View {
    @Environment(AppModel.self) private var model
    let game: Game

    var body: some View {
        let achievements = model.achievements
        Group {
            if let progress = achievements.progress[game] {
                Button {
                    achievements.shown = game
                } label: {
                    Label(String(localized: "\(progress.unlockedCount) of \(progress.published.count) achievements · \(progress.unlockedPoints) of \(progress.points) points"),
                          systemImage: "trophy.fill")
                }
                .buttonStyle(.borderless)
                .help("Show \(game.name)'s achievements on RetroAchievements")
            } else if achievements.loading.contains(game) {
                HStack(spacing: Space.sm) {
                    ProgressView().controlSize(.small)
                    Text("Loading achievements…").foregroundStyle(.secondary)
                }
            } else if let failure = achievements.failure[game] {
                Label(String(localized: "Achievements unavailable"), systemImage: "trophy")
                    .foregroundStyle(.secondary)
                    .help(AchievementsSignInSection<AchievementsPasswordNote>.message(for: failure))
            }
        }
        .font(.callout)
        .task(id: "\(game.rawValue)-\(achievements.store.username ?? "")") { await achievements.refresh(game) }
    }
}

/// The game's achievements, unlocked first, with their badges.
struct AchievementsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let game: Game

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let progress = model.achievements.progress[game] {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("\(game.name) Achievements").font(.title2.bold())
                    Text("\(progress.unlockedCount) of \(progress.published.count) unlocked · \(progress.unlockedPoints) of \(progress.points) points")
                        .foregroundStyle(.secondary)
                }
                .padding(Space.lg)
                Divider()
                List(ordered(progress)) { achievement in
                    AchievementLine(achievement: achievement, unlocked: progress.isUnlocked(achievement))
                }
                .listStyle(.inset)
            }
            Divider()
            HStack {
                Text("Unlocks in softcore, from any emulator. Earning them in this game comes in a later version.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.lg)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(Space.lg)
        }
        .frame(width: 520, height: 560)
    }

    private func ordered(_ progress: AchievementProgress) -> [Achievement] {
        progress.published.filter(progress.isUnlocked) + progress.published.filter { !progress.isUnlocked($0) }
    }
}

struct AchievementLine: View {
    let achievement: Achievement
    let unlocked: Bool

    var body: some View {
        HStack(spacing: Space.md) {
            badge
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(achievement.title).font(.headline)
                Text(achievement.description)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.md)
            Text("\(achievement.points) pts")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, Space.xs)
        .opacity(unlocked ? 1 : 0.7)
        .accessibilityElement(children: .combine)
        .accessibilityValue(unlocked ? Text("Unlocked") : Text("Locked"))
    }

    /// The badge from media.retroachievements.org; test runs draw a placeholder and never fetch it.
    @ViewBuilder private var badge: some View {
        if Store.isOverridden {
            placeholder
        } else {
            AsyncImage(url: achievement.badgeURL(locked: !unlocked)) { image in
                image.resizable().interpolation(.none)
            } placeholder: {
                placeholder
            }
        }
    }

    private var placeholder: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            Image(systemName: unlocked ? "trophy.fill" : "lock.fill").foregroundStyle(.secondary)
        }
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
