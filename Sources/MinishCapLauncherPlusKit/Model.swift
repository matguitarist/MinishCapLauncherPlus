@_exported import GBALauncherKit
import Foundation

/// The game Minish Cap Launcher Plus builds and plays: MinishCapRecomp, the native port of
/// The Legend of Zelda: The Minish Cap, played from one ROM, the USA release (its baserom.md;
/// docs/research/minish-cap.md).
extension Game {
    public static let minishCap = Game(
        rawValue: "minishCap", name: "The Minish Cap", romName: "The Legend of Zelda: The Minish Cap (USA)",
        gameCode: "BZME", size: 16_777_216,
        sha1: "b4bd50e4131b027c334547b4524e2dbbd4227130",
        // retroachievements.org's game 559.
        retroAchievementsHash: "a104896da0047abe8bee2a6e3f4c7290",
        fileName: "Legend of Zelda, The - The Minish Cap (USA).gba", saveFileName: "minishcap_usa.sav", port: "MinishCapRecomp",
        releaseNames: ["Legend of Zelda, The - The Minish Cap (USA)"], saveSize: 8_192)

    /// Every game this launcher plays.
    public static let allCases: [Game] = [.minishCap]

    /// The game with this `rawValue`, as profiles keep it.
    public init?(rawValue: String) {
        guard let game = Self.allCases.first(where: { $0.rawValue == rawValue }) else { return nil }
        self = game
    }

    /// The recipe this version of the launcher builds the game from.
    public var recipe: BuildRecipe { .minishCap }
}
