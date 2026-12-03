import Testing
@testable import MinishCapLauncherPlusKit

@Suite struct ModelTests {
    @Test func theGameIsTheUSARelease() {
        let game = Game.minishCap
        #expect(game.gameCode == "BZME" && game.sha1 == "b4bd50e4131b027c334547b4524e2dbbd4227130")
        #expect(game.size == 16_777_216 && game.saveSize == 8_192)
        #expect(game.port == "MinishCapRecomp" && game.recipe.game == game)
        #expect(Game(rawValue: "minishCap") == game && Game(rawValue: "fusion") == nil)
    }
}
